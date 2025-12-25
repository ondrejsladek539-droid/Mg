extends Node2D

class_name ConstructionManager

# References
var map_manager: MapManager
var camera: Camera2D

# State
enum Mode { NONE, BUILD, DEMOLISH, CANCEL }
var current_mode: Mode = Mode.NONE
var current_build_item: String = "" # Empty string means nothing selected
var ghost_preview: Node2D = null

# Dragging
var is_dragging: bool = false
var drag_start_grid: Vector2i
var selection_box: ColorRect

func _ready() -> void:
	# Expect MapManager to be a sibling or passed in
	await get_tree().process_frame # Wait for scene init
	_setup_ghost_preview()
	_setup_selection_box()

func _setup_selection_box() -> void:
	selection_box = ColorRect.new()
	selection_box.color = Color(0.2, 0.8, 0.2, 0.3) # Green transparent
	selection_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	selection_box.visible = false
	add_child(selection_box)
	selection_box.z_index = 101 # Above ghost

func _setup_ghost_preview() -> void:
	ghost_preview = Node2D.new()
	
	var sprite = Sprite2D.new()
	var img = Image.create(32, 32, false, Image.FORMAT_RGBA8)
	img.fill(Color(1, 1, 1, 0.3)) # Semi-transparent white
	sprite.texture = ImageTexture.create_from_image(img)
	sprite.centered = false
	ghost_preview.add_child(sprite)
	
	add_child(ghost_preview)
	ghost_preview.visible = false
	ghost_preview.z_index = 100 # On top of everything

func _process(_delta: float) -> void:
	if current_mode == Mode.NONE: 
		if ghost_preview: ghost_preview.visible = false
		if selection_box: selection_box.visible = false
		return
		
	var mouse_pos = get_global_mouse_position()
	
	# Update Ghost
	if ghost_preview and not is_dragging:
		ghost_preview.visible = true
		if map_manager:
			var grid_pos = map_manager.world_to_grid(mouse_pos)
			var snap_pos = map_manager.grid_to_world(grid_pos)
			ghost_preview.global_position = snap_pos
			
			# Color based on mode
			var sprite = ghost_preview.get_child(0) as Sprite2D
			
			# Check for Door-over-Wall (Red highlight)
			var is_door_over_wall = false
			if current_mode == Mode.BUILD and current_build_item == "door_wood":
				# Check building state for ID
				if map_manager.building_states.has(grid_pos):
					var state = map_manager.building_states[grid_pos]
					if state.get("id") == "wall_stone":
						is_door_over_wall = true
			
			if current_mode == Mode.DEMOLISH or is_door_over_wall:
				sprite.modulate = Color(1, 0, 0, 0.5) # Red
			elif current_mode == Mode.CANCEL:
				sprite.modulate = Color(1, 0.5, 0, 0.5) # Orange
			else:
				sprite.modulate = Color(1, 1, 1, 0.5)
				
	elif ghost_preview:
		ghost_preview.visible = false
		
	# Update Selection Box
	if is_dragging and map_manager:
		selection_box.visible = true
		var current_grid = map_manager.world_to_grid(mouse_pos)
		
		# Calculate rect
		var start_world = map_manager.grid_to_world(drag_start_grid)
		var end_world = map_manager.grid_to_world(current_grid)
		var size_world = end_world - start_world
		
		# Adjust for negative dragging
		var rect_pos = start_world
		var rect_size = size_world + Vector2(32, 32) # Include the last tile
		
		if current_grid.x < drag_start_grid.x:
			rect_pos.x = end_world.x
			rect_size.x = start_world.x - end_world.x + 32
		if current_grid.y < drag_start_grid.y:
			rect_pos.y = end_world.y
			rect_size.y = start_world.y - end_world.y + 32
			
		selection_box.global_position = rect_pos
		selection_box.size = rect_size
		
		# Color based on mode
		if current_mode == Mode.DEMOLISH:
			selection_box.color = Color(0.8, 0.2, 0.2, 0.3)
		elif current_mode == Mode.CANCEL:
			selection_box.color = Color(0.8, 0.5, 0.2, 0.3)
		else:
			selection_box.color = Color(0.2, 0.8, 0.2, 0.3)
	else:
		selection_box.visible = false

func setup(map_mgr: MapManager, cam: Camera2D) -> void:
	map_manager = map_mgr
	camera = cam

func _unhandled_input(event: InputEvent) -> void:
	if current_mode == Mode.NONE:
		return
		
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				# Start Drag
				is_dragging = true
				var mouse_pos = get_global_mouse_position()
				drag_start_grid = map_manager.world_to_grid(mouse_pos)
			else:
				# End Drag
				if is_dragging:
					is_dragging = false
					var mouse_pos = get_global_mouse_position()
					var end_grid = map_manager.world_to_grid(mouse_pos)
					_process_drag_release(drag_start_grid, end_grid)
					
		elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			# Cancel build
			set_build_mode(false)
			is_dragging = false

func _process_drag_release(start: Vector2i, end: Vector2i) -> void:
	# Normalize coordinates
	var x_min = min(start.x, end.x)
	var x_max = max(start.x, end.x)
	var y_min = min(start.y, end.y)
	var y_max = max(start.y, end.y)
	
	print("Action from ", Vector2i(x_min, y_min), " to ", Vector2i(x_max, y_max))
	
	for x in range(x_min, x_max + 1):
		for y in range(y_min, y_max + 1):
			var grid_pos = Vector2i(x, y)
			
			if current_mode == Mode.BUILD:
				# Single Wall Logic: If dragging (more than 1 tile), use drag logic.
				# If single click (start == end), just place what is selected.
				var is_single_click = (start == end)
				
				# Determine type based on shape
				var type_to_build = current_build_item
				
				if not is_single_click and current_build_item == "wall_stone":
					# "Smart" Room building ONLY if dragging
					# Wait, user said "Drag for longer builds". That usually means a line, not a room.
					# But previous logic was room. Let's keep room for now but allow single wall.
					# Actually, standard RTS wall dragging is usually a line.
					# But let's respect the "Smart Room" logic for large areas, but maybe just use the type for single click.
					
					var is_edge = (x == x_min or x == x_max or y == y_min or y == y_max)
					if is_edge:
						type_to_build = "wall_stone"
					else:
						# If it's a room, fill with floor?
						# User didn't explicitly ask for room building, but "drag for longer builds".
						# If I drag a 1x5 line, x_min=x_max, so everything is an edge. So it builds a wall.
						# If I drag 5x5, it builds a room. This seems fine and actually quite smart.
						type_to_build = "floor_wood"
				
				_place_blueprint_at(grid_pos, type_to_build)
				
			elif current_mode == Mode.DEMOLISH:
				_demolish_at(grid_pos)
			elif current_mode == Mode.CANCEL:
				_cancel_blueprint_at(grid_pos)

func _place_blueprint_at(grid_pos: Vector2i, type_id: String) -> void:
	# Check if we can build here
	
	# 0. Get Def to know Layer
	var game_data = get_node("/root/GameData")
	var def = game_data.get_building_def(type_id)
	var target_layer = MapManager.LAYER_BUILDINGS
	if def.get("layer", "") == "floor":
		target_layer = MapManager.LAYER_FLOOR

	# 1. Check Terrain (No building on Water)
	var terrain = map_manager.tile_map.get_cell_source_id(MapManager.LAYER_TERRAIN, grid_pos)
	if terrain == MapManager.TILE_WATER.x:
		return
		
	# 2. Check Existing Buildings on SAME Layer
	var existing_tile = map_manager.tile_map.get_cell_source_id(target_layer, grid_pos)
	
	if existing_tile != -1:
		# Special case: Door can replace Wall
		var existing_id = ""
		if target_layer == MapManager.LAYER_BUILDINGS and map_manager.building_states.has(grid_pos):
			existing_id = map_manager.building_states[grid_pos].get("id", "")
			
		if type_id == "door_wood" and existing_id == "wall_stone":
			# Mark wall for demolition/replacement
			pass
		# Allow replacing floors
		elif target_layer == MapManager.LAYER_FLOOR:
			pass
		else:
			return
			
	# Clear any existing blueprint/job at this location
	_cancel_blueprint_at(grid_pos)

	# Create Blueprint
	var bp_script = load("res://Scripts/Entities/Blueprint.gd")
	var bp = bp_script.new()
	map_manager.add_child(bp)
	bp.position = map_manager.get_cell_center(grid_pos)
	
	bp.setup(grid_pos, type_id)
	
	# Define resources
	var resources = {}
	if not def.is_empty():
		resources = def.get("construction", {}).get("cost", {}).duplicate()
	else:
		# Fallback if not defined (shouldn't happen if JSON is correct)
		resources = {"wood": 5}
	
	# Create Job
	var job = Job.new(Job.Type.BUILD, bp.position, grid_pos, type_id, bp, resources)
	JobManager.add_job(job)

func _demolish_at(grid_pos: Vector2i) -> void:
	# Prioritize demolishing buildings, then floors
	var existing_building = map_manager.tile_map.get_cell_source_id(MapManager.LAYER_BUILDINGS, grid_pos)
	var existing_floor = map_manager.tile_map.get_cell_source_id(MapManager.LAYER_FLOOR, grid_pos)
	
	if existing_building == -1 and existing_floor == -1:
		return
		
	# Check if already has a job?
	# For simplicity, just add a demolish job.
	var job = Job.new(Job.Type.DEMOLISH, map_manager.get_cell_center(grid_pos), grid_pos, "", null, {})
	JobManager.add_job(job)
	
	# Visual feedback? Red overlay?
	# For now, maybe just a particle or something, but the job will handle the action.

func _cancel_blueprint_at(grid_pos: Vector2i) -> void:
	# 1. Cancel any job at this location (Blueprint or not)
	JobManager.cancel_job_at(grid_pos)
	
	# 2. Find and remove blueprint if it exists
	var blueprints = get_tree().get_nodes_in_group("blueprints")
	for bp in blueprints:
		if bp.grid_pos == grid_pos:
			bp.queue_free()
			print("Blueprint removed at ", grid_pos)

func set_build_mode(active: bool, item_id: String = "") -> void:
	if active:
		current_mode = Mode.BUILD
		current_build_item = item_id
		print("Build Mode Active: Item ", item_id)
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	else:
		current_mode = Mode.NONE
		print("Build Mode Disabled")

func set_demolish_mode() -> void:
	current_mode = Mode.DEMOLISH
	print("Demolish Mode Active")
	
func set_cancel_mode() -> void:
	current_mode = Mode.CANCEL
	print("Cancel Mode Active")
