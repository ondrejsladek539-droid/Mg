extends Node2D

class_name ZoneManager

# Dependencies
var map_manager: MapManager
var construction_manager: ConstructionManager # To check if building mode is active

# State
var current_mode: int = Mode.NONE
var is_dragging: bool = false
var drag_start: Vector2
var drag_end: Vector2
var selected_crop_id: String = "plant_wheat"

# Visuals
var selection_rect_color: Color = Color(0.8, 0.8, 0.2, 0.2) # Yellowish
var stockpile_visuals: Node2D
var growing_visuals: Node2D

enum Mode {
	NONE,
	STOCKPILE,
	HARVEST,
	CHOP,
	MINE,
	GROWING
}

func setup(mm: MapManager, cm: ConstructionManager) -> void:
	map_manager = mm
	construction_manager = cm
	
	stockpile_visuals = Node2D.new()
	add_child(stockpile_visuals)
	
	growing_visuals = Node2D.new()
	add_child(growing_visuals)

func set_mode(mode: int) -> void:
	current_mode = mode
	print("Zone Mode: ", Mode.keys()[mode])
	queue_redraw()
	
	# Update cursor color based on mode
	if mode == Mode.GROWING:
		selection_rect_color = Color(0.2, 0.8, 0.2, 0.2)
	else:
		selection_rect_color = Color(0.8, 0.8, 0.2, 0.2)

func _unhandled_input(event: InputEvent) -> void:
	if current_mode == Mode.NONE: return
	if construction_manager and construction_manager.current_mode != ConstructionManager.Mode.NONE: return
	
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				is_dragging = true
				drag_start = get_global_mouse_position()
				drag_end = drag_start
			else:
				if is_dragging:
					is_dragging = false
					drag_end = get_global_mouse_position()
					_apply_action()
					queue_redraw()
	
	elif event is InputEventMouseMotion:
		if is_dragging:
			drag_end = get_global_mouse_position()
			queue_redraw()
			
func _draw() -> void:
	if is_dragging:
		var rect = Rect2(drag_start, drag_end - drag_start)
		draw_rect(rect, selection_rect_color, true)
		draw_rect(rect, Color.WHITE, false, 2.0)
		
func _apply_action() -> void:
	var rect = Rect2(drag_start, drag_end - drag_start).abs()
	
	var start_grid = map_manager.world_to_grid(rect.position)
	var end_grid = map_manager.world_to_grid(rect.end)
	
	# Clamp to map
	start_grid.x = max(0, start_grid.x)
	start_grid.y = max(0, start_grid.y)
	end_grid.x = min(map_manager.MAP_SIZE_X - 1, end_grid.x)
	end_grid.y = min(map_manager.MAP_SIZE_Y - 1, end_grid.y)
	
	for x in range(start_grid.x, end_grid.x + 1):
		for y in range(start_grid.y, end_grid.y + 1):
			var grid_pos = Vector2i(x, y)
			
			if current_mode == Mode.STOCKPILE:
				_create_stockpile(grid_pos)
			elif current_mode == Mode.GROWING:
				_create_growing_zone(grid_pos)
			elif current_mode == Mode.HARVEST or current_mode == Mode.CHOP or current_mode == Mode.MINE:
				mark_harvest(grid_pos)

func _create_stockpile(grid_pos: Vector2i) -> void:
	if map_manager.stockpile_tiles.has(grid_pos): return
	map_manager.add_stockpile_tile(grid_pos)
	_add_stockpile_visual(grid_pos)

func _create_growing_zone(grid_pos: Vector2i) -> void:
	if map_manager.growing_zones.has(grid_pos):
		# Update existing zone if crop is different
		if map_manager.growing_zones[grid_pos].crop_id != selected_crop_id:
			map_manager.growing_zones[grid_pos].crop_id = selected_crop_id
			# Reset progress if we change crop? Maybe not, let JobManager handle it.
			# If we change crop, we might want to reset sowing_progress if it was partial?
			# But simpler is just change the ID.
		return
	
	# Only allow on dirt or grass
	var terrain = map_manager.tile_map.get_cell_atlas_coords(MapManager.LAYER_TERRAIN, grid_pos)
	if terrain == MapManager.TILE_DIRT or terrain == MapManager.TILE_GRASS:
		map_manager.add_growing_zone(grid_pos, selected_crop_id)
		_add_growing_zone_visual(grid_pos)

func _add_growing_zone_visual(grid_pos: Vector2i) -> void:
	var sprite = Sprite2D.new()
	var img = Image.create(32, 32, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.2, 0.8, 0.2, 0.3)) # Green transparent
	sprite.texture = ImageTexture.create_from_image(img)
	sprite.position = map_manager.get_cell_center(grid_pos)
	growing_visuals.add_child(sprite)

func _add_stockpile_visual(grid_pos: Vector2i) -> void:
	var sprite = Sprite2D.new()
	var img = Image.create(32, 32, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.5, 0.5, 0.5, 0.3)) # Grey transparent
	sprite.texture = ImageTexture.create_from_image(img)
	sprite.position = map_manager.get_cell_center(grid_pos)
	stockpile_visuals.add_child(sprite)

func refresh_visuals() -> void:
	# Clear existing
	for child in stockpile_visuals.get_children():
		child.queue_free()
	for child in growing_visuals.get_children():
		child.queue_free()
		
	# Recreate from MapManager data
	for grid_pos in map_manager.stockpile_tiles:
		_add_stockpile_visual(grid_pos)
	for grid_pos in map_manager.growing_zones:
		_add_growing_zone_visual(grid_pos)

func mark_harvest(grid_pos: Vector2i) -> void:
	# Check if there is a resource here
	var center = map_manager.get_cell_center(grid_pos)
	
	# 1. New Logic: Use rect-based selection for robustness (from dragging logic)
	# But here we are called PER TILE from _apply_action loop.
	# So we just check what's on this tile.
	
	for res in map_manager.resources:
		if not is_instance_valid(res): continue
		
		# Fix: Don't harvest dropped items (ResourceItem)
		# We check the is_node property. If it's false, it's a dropped item.
		if "is_node" in res and not res.is_node: continue
		
		# Check distance to tile center
		if res.position.distance_to(center) < 16.0:
			
			# Filter by Mode
			if current_mode == Mode.CHOP:
				if not ("tree" in res.resource_type or "wood" in res.resource_type): continue
			elif current_mode == Mode.MINE:
				if not ("rock" in res.resource_type or "stone" in res.resource_type): continue
			
			# Check if already has job
			if _has_job_linked(res): continue
			
			# Create Harvest Job
			# Yield depends on type
			var yield_type = "wood"
			var yield_amt = 10
			
			var game_data = get_node("/root/GameData")
			var def = game_data.get_def(res.resource_type)
			
			if not def.is_empty() and def.has("stats"):
				yield_type = def["stats"].get("harvest_resource", "wood")
				yield_amt = def["stats"].get("harvest_yield", 10)
			else:
				# Fallback
				match res.resource_type:
					"tree": 
						yield_type = "wood"
						yield_amt = 20
					"bush":
						yield_type = "food"
						yield_amt = 10
					"rock", "small_rock":
						yield_type = "stone"
						yield_amt = 10
					_:
						# Try partial match for safety
						if "tree" in res.resource_type:
							yield_type = "wood"
							yield_amt = 20
						elif "rock" in res.resource_type:
							yield_type = "stone"
							yield_amt = 10
						else:
							continue
					
			var job = Job.new(Job.Type.HARVEST, res.position, grid_pos, "", res)
			job.required_resources = {yield_type: yield_amt}
			
			JobManager.add_job(job)
			
			# Visual marker
			var marker = Label.new()
			marker.text = "X"
			marker.modulate = Color.RED
			marker.position = Vector2(-5, -10)
			res.add_child(marker)
			print("Marked for harvest: ", res.resource_type)

func _has_job_linked(node: Node) -> bool:
	for job in JobManager.available_jobs:
		if job.related_object == node:
			return true
	return false
