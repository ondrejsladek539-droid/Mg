extends Node2D

# --- Map Manager ---
# Handles map generation, tile data, and building placement validation.

class_name MapManager

signal map_generated

# Grid Constants
const MAP_SIZE_X: int = 64
const MAP_SIZE_Y: int = 64
const TILE_SIZE: int = 32

# Layer Indices
const LAYER_TERRAIN: int = 0
const LAYER_FLOOR: int = 1
const LAYER_BUILDINGS: int = 2

# Tile IDs (Mapped to atlas coordinates)
const TILE_GRASS: Vector2i = Vector2i(0, 0)
const TILE_DIRT: Vector2i = Vector2i(1, 0)
const TILE_STONE_WALL: Vector2i = Vector2i(2, 0)
const TILE_WOOD_FLOOR: Vector2i = Vector2i(3, 0)
const TILE_DOOR: Vector2i = Vector2i(4, 0)
const TILE_BED: Vector2i = Vector2i(6, 0)
const TILE_WATER: Vector2i = Vector2i(5, 0)

var tile_map: TileMap
var astar: AStarGrid2D
var resources: Array[Node] = []

var terrain_noise = FastNoiseLite.new()
var vegetation_noise = FastNoiseLite.new()

var stockpile_tiles: Dictionary = {} # Vector2i -> Dictionary { "filter": [], "priority": 0 } or just bool if simple
var building_states: Dictionary = {} # Vector2i -> Dictionary { "current_health": 100, "max_health": 100 }

# Growing Zones: grid_pos -> { "crop_id": "plant_wheat", "sowing_progress": 0.0 }
var growing_zones: Dictionary = {}

# Stockpile Filter System
# Dictionary: grid_pos (Vector2i) -> settings (Dictionary)
# settings: { 
#   "allow_all": bool, 
#   "allowed_items": Dictionary { "wood": true, "stone": false },
#   "priority": int (0=Low, 1=Normal, 2=High)
# }
var stockpile_settings: Dictionary = {}

func _ready() -> void:
	# Initialize noise
	terrain_noise.seed = randi()
	
	# Load Gen Settings
	var game_data = get_node("/root/GameData")
	var gen_settings = game_data.world_gen
	
	var t_freq = 0.02
	var v_freq = 0.1
	
	if gen_settings:
		t_freq = gen_settings.get("terrain", {}).get("noise_frequency", 0.02)
		v_freq = gen_settings.get("vegetation", {}).get("noise_frequency", 0.1)
	
	terrain_noise.frequency = t_freq
	vegetation_noise.seed = randi()
	vegetation_noise.frequency = v_freq

	# Initialize TileMap if not provided
	_setup_tilemap()
	_register_dynamic_buildings()
	_setup_astar()
	generate_world()

func _setup_tilemap() -> void:
	tile_map = TileMap.new()
	tile_map.name = "GameWorldTileMap"
	tile_map.tile_set = _create_runtime_tileset()
	
	# Create layers
	tile_map.add_layer(LAYER_FLOOR) # Layer 1
	tile_map.add_layer(LAYER_BUILDINGS) # Layer 2
	# Layer 0 exists by default
	
	# Set Z-Index for layers if needed (usually automatic by order)
	# Floor should be below Buildings

	
	add_child(tile_map)

func _register_dynamic_buildings() -> void:
	print("MapManager: Registering dynamic buildings...")
	var game_data = get_node("/root/GameData")
	var next_source_id = 100 # Start high to avoid conflicts with base atlas
	
	for id in game_data.buildings:
		var def = game_data.buildings[id]
		if def.has("texture"):
			var path = def["texture"]
			if ResourceLoader.exists(path):
				var tex = load(path)
				if tex is Texture2D:
					var source = TileSetAtlasSource.new()
					source.texture = tex
					source.texture_region_size = Vector2i(32, 32)
					source.create_tile(Vector2i(0, 0)) # Create tile at 0,0
					
					tile_map.tile_set.add_source(source, next_source_id)
					print("MapManager: Registered dynamic building '", id, "' with source ID ", next_source_id)
					
					# Update def with runtime info
					def["runtime_source_id"] = next_source_id
					def["runtime_atlas_coords"] = Vector2i(0, 0)
					
					next_source_id += 1
				else:
					printerr("MapManager: Texture path '", path, "' is not a Texture2D.")
			else:
				printerr("MapManager: Texture not found for building '", id, "' at ", path)

func _create_runtime_tileset() -> TileSet:
	var ts = TileSet.new()
	ts.tile_size = Vector2i(TILE_SIZE, TILE_SIZE)
	
	# Load texture from file if exists, otherwise generate fallback
	var texture_path = "res://Assets/Tiles/terrain_atlas.png"
	var texture: Texture2D
	var image: Image
	
	if ResourceLoader.exists(texture_path):
		var loaded_tex = load(texture_path)
		image = loaded_tex.get_image()
		image.convert(Image.FORMAT_RGBA8)
		print("MapManager: Loaded custom terrain atlas from ", texture_path)
	else:
		print("MapManager: Custom terrain atlas not found, using procedural fallback.")
		# We'll generate it below if image is null, or use the existing fallback logic
		# But let's unify.
		pass

	if image == null:
		# Generate full fallback
		image = Image.create(256, 32, false, Image.FORMAT_RGBA8)
		# 0: Grass (Green)
		_draw_rect_on_image(image, Rect2i(0, 0, 32, 32), Color.FOREST_GREEN)
		# 1: Dirt (Brown)
		_draw_rect_on_image(image, Rect2i(32, 0, 32, 32), Color.SADDLE_BROWN)
		# 2: Stone Wall (White)
		_draw_rect_on_image(image, Rect2i(64, 0, 32, 32), Color.WHITE)
		# 3: Wood Floor (Gray)
		_draw_rect_on_image(image, Rect2i(96, 0, 32, 32), Color.GRAY)
		# 4: Door (Wood with knob)
		_draw_rect_on_image(image, Rect2i(128, 0, 32, 32), Color.SADDLE_BROWN)
		# Draw knob on door
		for x in range(128 + 24, 128 + 28):
			for y in range(14, 18):
				image.set_pixel(x, y, Color.GOLD)
		# 5: Water (Blue)
		_draw_rect_on_image(image, Rect2i(160, 0, 32, 32), Color.DODGER_BLUE)
	
	# Ensure image is large enough for TILE_BED (Index 6)
	var needed_width = (TILE_BED.x + 1) * 32
	if image.get_width() < needed_width:
		print("MapManager: Atlas too small (" + str(image.get_width()) + "px), resizing to " + str(needed_width) + "px")
		var new_img = Image.create(needed_width, max(image.get_height(), 32), false, Image.FORMAT_RGBA8)
		new_img.blit_rect(image, Rect2i(0, 0, image.get_width(), image.get_height()), Vector2i(0, 0))
		image = new_img
		
	# Ensure Bed is drawn if it's transparent (or if we just resized)
	# Check a pixel in the bed area
	var bed_x = TILE_BED.x * 32
	if image.get_pixel(bed_x + 16, 16).a == 0:
		# Draw Bed
		_draw_rect_on_image(image, Rect2i(bed_x, 0, 32, 32), Color.FIREBRICK)
		_draw_rect_on_image(image, Rect2i(bed_x+4, 4, 24, 16), Color.WHITE) # Pillow/Sheet
		
	texture = ImageTexture.create_from_image(image)

	# Create a TileSetAtlasSource
	var source = TileSetAtlasSource.new()
	source.texture = texture
	source.texture_region_size = Vector2i(32, 32)
	
	# Automatically generate tiles for the entire atlas
	# This ensures any new sprites added by the user are available
	var atlas_w = int(texture.get_width() / float(TILE_SIZE))
	var atlas_h = int(texture.get_height() / float(TILE_SIZE))
	
	for y in range(atlas_h):
		for x in range(atlas_w):
			source.create_tile(Vector2i(x, y))
	
	ts.add_source(source)
	return ts

func _create_fallback_atlas() -> Texture2D:
	# Deprecated / Unused now, but keeping for compatibility if referenced elsewhere
	var image = Image.create(256, 32, false, Image.FORMAT_RGBA8)
	return ImageTexture.create_from_image(image)

func _draw_rect_on_image(img: Image, rect: Rect2i, color: Color) -> void:
	for x in range(rect.position.x, rect.end.x):
		for y in range(rect.position.y, rect.end.y):
			# Add some noise/texture
			var noise = randf_range(-0.1, 0.1)
			var c = color.lightened(noise)
			# Border
			if x == rect.position.x or y == rect.position.y or x == rect.end.x-1 or y == rect.end.y-1:
				c = c.darkened(0.2)
			img.set_pixel(x, y, c)

func _setup_astar() -> void:
	astar = AStarGrid2D.new()
	astar.region = Rect2i(0, 0, MAP_SIZE_X, MAP_SIZE_Y)
	astar.cell_size = Vector2(TILE_SIZE, TILE_SIZE)
	astar.default_compute_heuristic = AStarGrid2D.HEURISTIC_MANHATTAN
	astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_NEVER # RimWorld style (usually)
	astar.update()

func generate_world() -> void:
	print("Generating Medieval World with Noise...")
	
	for x in range(MAP_SIZE_X):
		for y in range(MAP_SIZE_Y):
			var grid_pos = Vector2i(x, y)
			var tile_type = TILE_GRASS
			
			# Terrain Noise
			var n = terrain_noise.get_noise_2d(x, y)
			
			if n < -0.2:
				tile_type = TILE_WATER
				astar.set_point_solid(grid_pos, true)
			elif n > 0.4:
				tile_type = TILE_DIRT
			
			tile_map.set_cell(LAYER_TERRAIN, grid_pos, 0, tile_type)
	
	emit_signal("map_generated")
	_generate_vegetation()

func _generate_vegetation() -> void:
	print("Generating Vegetation...")
	
	var game_data = get_node("/root/GameData")
	var veg_defs = []
	for id in game_data.vegetation:
		veg_defs.append(game_data.vegetation[id])
		
	# Sort by priority (descending)
	veg_defs.sort_custom(func(a, b):
		var p_a = a.get("spawn_rules", {}).get("priority", 0)
		var p_b = b.get("spawn_rules", {}).get("priority", 0)
		return p_a > p_b
	)
	
	for x in range(MAP_SIZE_X):
		for y in range(MAP_SIZE_Y):
			var grid_pos = Vector2i(x, y)
			
			# Check water using atlas coords
			var is_water = tile_map.get_cell_atlas_coords(LAYER_TERRAIN, grid_pos) == TILE_WATER
			var is_shore = _is_near_water(grid_pos)
			var veg_n = vegetation_noise.get_noise_2d(x, y)
			
			for def in veg_defs:
				var rules = def.get("spawn_rules", {})
				if rules.is_empty(): continue
				
				# 1. Water Check
				if rules.get("avoid_water", true) and is_water:
					continue
					
				# 2. Shore Check
				if rules.get("on_shore", false) and not is_shore:
					continue
					
				# 3. Noise Range
				var min_n = rules.get("noise_min", -1.0)
				var max_n = rules.get("noise_max", 1.0)
				if veg_n < min_n or veg_n > max_n:
					continue
					
				# 4. Chance
				if randf() > rules.get("chance", 1.0):
					continue
					
				# Spawn!
				spawn_resource(grid_pos, def["id"], def["stats"]["harvest_yield"])
				break # Stop checking other vegetation for this tile

					
	# Add some initial wood/stone piles for starting
	for i in range(5):
		var rx = randi_range(5, MAP_SIZE_X - 5)
		var ry = randi_range(5, MAP_SIZE_Y - 5)
		if tile_map.get_cell_atlas_coords(LAYER_TERRAIN, Vector2i(rx, ry)) != TILE_WATER:
			spawn_resource(Vector2i(rx, ry), "wood", 50)
			
	# Add initial stone (boulders)
	for i in range(4):
		var rx = randi_range(5, MAP_SIZE_X - 5)
		var ry = randi_range(5, MAP_SIZE_Y - 5)
		if tile_map.get_cell_atlas_coords(LAYER_TERRAIN, Vector2i(rx, ry)) != TILE_WATER:
			spawn_resource(Vector2i(rx, ry), "rock_boulder", 1)
			
	# Add starting food
	for i in range(3):
		var rx = randi_range(5, MAP_SIZE_X - 5)
		var ry = randi_range(5, MAP_SIZE_Y - 5)
		if tile_map.get_cell_atlas_coords(LAYER_TERRAIN, Vector2i(rx, ry)) != TILE_WATER:
			spawn_resource(Vector2i(rx, ry), "berries", 20)

func _is_near_water(grid_pos: Vector2i) -> bool:
	var neighbors = [
		Vector2i(0, 1), Vector2i(0, -1), 
		Vector2i(1, 0), Vector2i(-1, 0)
	]
	
	for n in neighbors:
		var check_pos = grid_pos + n
		# Correctly check for water using atlas coords
		if tile_map.get_cell_atlas_coords(LAYER_TERRAIN, check_pos) == TILE_WATER:
			return true
	return false

func spawn_resource(grid_pos: Vector2i, type: String, amount: int) -> Node:
	var game_data = get_node("/root/GameData")
	var def = game_data.get_def(type)
	var res_script
	
	if not def.is_empty() and def.get("type") == "vegetation":
		res_script = load("res://Scripts/Entities/Plant.gd")
	else:
		res_script = load("res://Scripts/Entities/ResourceItem.gd")
		
	var res = res_script.new()
	add_child(res)
	
	if res is Plant:
		res.setup_plant(type)
	else:
		res.setup(type, amount)
		
	res.position = get_cell_center(grid_pos)
	resources.append(res)
	
	if has_node("/root/JobManager"):
		get_node("/root/JobManager").create_haul_job_if_needed(res)
		
	return res
	
func find_closest_resource(world_pos: Vector2, type: String) -> Node:
	var closest: Node = null
	var min_dist = INF
	
	# Cleanup invalid resources first
	resources = resources.filter(func(r): return is_instance_valid(r))
	
	for res in resources:
		if res.resource_type != type: continue
		if res.amount <= 0: continue
		
		var dist = world_pos.distance_squared_to(res.position)
		if dist < min_dist:
			min_dist = dist
			closest = res
			
	return closest

func get_resource_at(grid_pos: Vector2i) -> Node:
	for res in resources:
		if not is_instance_valid(res): continue
		if world_to_grid(res.position) == grid_pos:
			return res
	return null

func place_building(grid_pos: Vector2i, building_id: String) -> bool:
	# Check bounds
	if grid_pos.x < 0 or grid_pos.x >= MAP_SIZE_X or grid_pos.y < 0 or grid_pos.y >= MAP_SIZE_Y:
		return false
		
	var game_data = get_node("/root/GameData")
	var def = game_data.get_building_def(building_id)
	if def.is_empty():
		print("MapManager: Building definition not found for ", building_id)
		return false
	
	# Determine Layer
	var target_layer = LAYER_BUILDINGS
	if def.get("layer", "") == "floor":
		target_layer = LAYER_FLOOR
		
	# Check if occupied
	var existing = tile_map.get_cell_source_id(target_layer, grid_pos)
	if existing != -1:
		# If placing floor over floor, allow replace
		if target_layer == LAYER_FLOOR:
			pass
		# Allow Door to replace Wall
		elif building_id == "door_wood" and existing != -1: 
			pass
		else:
			print("Space occupied on layer ", target_layer)
			return false
	
	# Determine Source ID and Atlas Coords
	var source_id = def.get("runtime_source_id", 0)
	var atlas_coords = Vector2i.ZERO
	
	if def.has("runtime_atlas_coords"):
		atlas_coords = def["runtime_atlas_coords"]
	else:
		var t = def.get("construction", {}).get("tile_id", [0, 0])
		atlas_coords = Vector2i(t[0], t[1])
	
	tile_map.set_cell(target_layer, grid_pos, source_id, atlas_coords)
	
	# Initialize Building State (Durability)
	# Only for Buildings layer? Floors usually don't have health in simple systems, 
	# but let's keep it consistent if they have max_health in JSON.
	var max_health = def.get("max_health", 100)
	
	# We might need to store state separately for floors if we want them destructible
	# For now, building_states will track both layers by grid_pos?
	# PROBLEM: Dictionary key is just grid_pos. Collision of keys!
	# Solution: Use a composite key or separate dict.
	# Or, since floor is usually static, maybe don't track state for floor?
	
	if target_layer == LAYER_BUILDINGS:
		building_states[grid_pos] = {
			"current_health": max_health,
			"max_health": max_health,
			"id": building_id
		}
	
	# Update pathfinding
	if target_layer == LAYER_BUILDINGS:
		var is_solid = true # Default to solid for buildings layer
		
		if not def.is_empty():
			if def.get("passable", false):
				is_solid = false
		elif building_id == "door_wood":
			is_solid = false
			
		# Walls are solid by default if not specified otherwise
		
		astar.set_point_solid(grid_pos, is_solid)
	else:
		# Floors don't block pathing (usually make it faster/cleaner)
		pass
		
	return true

func demolish_building(grid_pos: Vector2i) -> void:
	# Priority: Demolish Building first
	var existing_building = tile_map.get_cell_source_id(LAYER_BUILDINGS, grid_pos)
	
	if existing_building != -1:
		# Remove building
		tile_map.set_cell(LAYER_BUILDINGS, grid_pos, -1)
		building_states.erase(grid_pos)
		
		# Unregister Station
		var pm = get_node_or_null("/root/ProductionManager")
		if pm:
			pm.unregister_station(grid_pos)
	else:
		# If no building, try demolishing floor
		var existing_floor = tile_map.get_cell_source_id(LAYER_FLOOR, grid_pos)
		if existing_floor != -1:
			tile_map.set_cell(LAYER_FLOOR, grid_pos, -1)
	
	# Update pathfinding
	# Re-evaluate solidity based on what is there NOW.
	var is_solid = false
	
	# 1. Terrain Check
	var terrain = tile_map.get_cell_source_id(LAYER_TERRAIN, grid_pos)
	if terrain == TILE_WATER.x:
		is_solid = true
		
	# 2. Building Check (if any remains)
	if building_states.has(grid_pos):
		var id = building_states[grid_pos].get("id", "")
		var def = get_node("/root/GameData").get_building_def(id)
		if not def.is_empty():
			# Default to solid if not specified as passable
			if not def.get("passable", false):
				is_solid = true
		else:
			# Fallback for hardcoded
			if id == "wall_stone" or id == "wall_black":
				is_solid = true
			
	astar.set_point_solid(grid_pos, is_solid)
		
	print("Demolition at ", grid_pos)

func get_path_points(start_grid: Vector2i, end_grid: Vector2i) -> Array[Vector2]:
	if not astar.is_in_boundsv(start_grid) or not astar.is_in_boundsv(end_grid):
		return []
		
	if astar.is_point_solid(end_grid):
		# Try to find a neighbor
		# We need a custom logic here or rely on the caller?
		# Let's try to get as close as possible or return empty?
		# Caller (Pawn) usually handles this with _find_closest_walkable_neighbor
		pass
		
	var id_path = astar.get_id_path(start_grid, end_grid)
	var points: Array[Vector2] = []
	for id in id_path:
		points.append(get_cell_center(id))
	return points


func world_to_grid(world_pos: Vector2) -> Vector2i:
	return tile_map.local_to_map(tile_map.to_local(world_pos))

func grid_to_world(grid_pos: Vector2i) -> Vector2:
	# map_to_local returns the center of the cell.
	# We want the top-left corner for our sprites (which are centered=false).
	return tile_map.map_to_local(grid_pos) - Vector2(TILE_SIZE/2.0, TILE_SIZE/2.0)

func get_cell_center(grid_pos: Vector2i) -> Vector2:
	return grid_to_world(grid_pos) + Vector2(TILE_SIZE/2.0, TILE_SIZE/2.0)

func add_stockpile_tile(grid_pos: Vector2i) -> void:
	if not stockpile_tiles.has(grid_pos):
		stockpile_tiles[grid_pos] = true
		# Initialize default settings (allow all)
		stockpile_settings[grid_pos] = {
			"allow_all": true,
			"filter": []
		}

func add_growing_zone(grid_pos: Vector2i, crop_id: String = "plant_wheat") -> void:
	if not growing_zones.has(grid_pos):
		growing_zones[grid_pos] = {
			"crop_id": crop_id,
			"sowing_progress": 0.0,
			"plant_ref": null # Reference to the actual plant node if it exists
		}

func remove_growing_zone(grid_pos: Vector2i) -> void:
	if growing_zones.has(grid_pos):
		growing_zones.erase(grid_pos)

func remove_stockpile_tile(grid_pos: Vector2i) -> void:
	if stockpile_tiles.has(grid_pos):
		stockpile_tiles.erase(grid_pos)
		stockpile_settings.erase(grid_pos)

func find_closest_stockpile(world_pos: Vector2) -> Vector2:
	var closest_pos = Vector2.ZERO
	var min_dist = INF
	var found = false
	
	for grid_pos in stockpile_tiles:
		var center = get_cell_center(grid_pos)
		var dist = world_pos.distance_squared_to(center)
		if dist < min_dist:
			min_dist = dist
			closest_pos = center
			found = true
			
	if found:
		return closest_pos
	return Vector2.INF

func find_best_stockpile_tile(world_pos: Vector2, item_type: String = "") -> Vector2:
	# Build a map of occupied tiles for faster lookup
	var occupied_map = {}
	for res in resources:
		if is_instance_valid(res):
			occupied_map[world_to_grid(res.position)] = res
	
	var empty_tiles = []
	var best_stackable_pos = Vector2.INF
	var min_stackable_dist = INF
	
	for grid_pos in stockpile_tiles:
		# Check filters
		var settings = stockpile_settings.get(grid_pos)
		if settings:
			if not settings.get("allow_all", true):
				var allowed = settings.get("allowed_items", {})
				if not allowed.get(item_type, false):
					continue # Item not allowed here
		
		var center = get_cell_center(grid_pos)
		var dist = world_pos.distance_squared_to(center)
		
		var res = occupied_map.get(grid_pos)
		
		if res:
			# Tile occupied
			if item_type != "" and res.resource_type == item_type and res.amount < res.max_stack:
				# Can stack!
				if dist < min_stackable_dist:
					min_stackable_dist = dist
					best_stackable_pos = center
		else:
			# Tile empty
			empty_tiles.append({"pos": center, "dist": dist})
			
	# Priority 1: Stackable
	if best_stackable_pos != Vector2.INF:
		return best_stackable_pos
		
	# Priority 2: Closest Empty
	var best_empty_pos = Vector2.INF
	var min_empty_dist = INF
	
	for tile in empty_tiles:
		if tile.dist < min_empty_dist:
			min_empty_dist = tile.dist
			best_empty_pos = tile.pos
			
	return best_empty_pos

func damage_building(grid_pos: Vector2i, amount: int) -> void:
	if building_states.has(grid_pos):
		var state = building_states[grid_pos]
		state["current_health"] -= amount
		print("Building at ", grid_pos, " took damage. Health: ", state["current_health"], "/", state["max_health"])
		
		if state["current_health"] <= 0:
			print("Building destroyed!")
			demolish_building(grid_pos)
			# Optional: Spawn rubble/resources

func repair_building(grid_pos: Vector2i, amount: int) -> void:
	if building_states.has(grid_pos):
		var state = building_states[grid_pos]
		state["current_health"] = min(state["current_health"] + amount, state["max_health"])
		print("Building at ", grid_pos, " repaired. Health: ", state["current_health"], "/", state["max_health"])

func get_building_health_ratio(grid_pos: Vector2i) -> float:
	if building_states.has(grid_pos):
		var state = building_states[grid_pos]
		if state["max_health"] > 0:
			return float(state["current_health"]) / float(state["max_health"])
	return 0.0
