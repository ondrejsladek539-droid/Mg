extends Node

# --- SaveManager (Autoload) ---
# Handles saving and loading of the game state.

class_name SaveManager

const SAVE_DIR = "user://saves/"
const CURRENT_VERSION = "1.0"

var map_manager: MapManager
var time_manager: TimeManager
var pawn_container: Node # Parent of pawns

func _ready() -> void:
	# Ensure save directory exists
	if not DirAccess.dir_exists_absolute(SAVE_DIR):
		DirAccess.make_dir_absolute(SAVE_DIR)

func setup(mm: MapManager, tm: TimeManager, pawns_root: Node) -> void:
	map_manager = mm
	time_manager = tm
	pawn_container = pawns_root

func save_game(slot_name: String = "autosave") -> void:
	print("Saving game to slot: ", slot_name)
	
	var data = {
		"version": CURRENT_VERSION,
		"timestamp": Time.get_datetime_string_from_system(),
		"time": _save_time(),
		"map": _save_map(),
		"pawns": _save_pawns(),
		"jobs": _save_jobs()
	}
	
	var file_path = SAVE_DIR + slot_name + ".json"
	var file = FileAccess.open(file_path, FileAccess.WRITE)
	if file:
		file.store_string(JSON.stringify(data, "\t"))
		print("Game saved successfully.")
	else:
		printerr("Failed to open file for saving: ", file_path)

func load_game(slot_name: String = "autosave") -> bool:
	print("Loading game from slot: ", slot_name)
	var file_path = SAVE_DIR + slot_name + ".json"
	
	if not FileAccess.file_exists(file_path):
		printerr("Save file not found: ", file_path)
		return false
		
	var file = FileAccess.open(file_path, FileAccess.READ)
	if not file:
		printerr("Failed to open file for loading.")
		return false
		
	var content = file.get_as_text()
	var json = JSON.new()
	var error = json.parse(content)
	
	if error != OK:
		printerr("JSON Parse Error: ", json.get_error_message())
		return false
		
	var data = json.data
	
	# Validate version (basic check)
	if data.get("version") != CURRENT_VERSION:
		print("Warning: Save version mismatch. Loaded: ", data.get("version"), " Current: ", CURRENT_VERSION)
	
	# Load subsystems
	_load_time(data.get("time", {}))
	_load_map(data.get("map", {}))
	_load_jobs(data.get("jobs", []))
	_load_pawns(data.get("pawns", []))
	
	print("Game loaded successfully.")
	return true

# --- Subsystem Savers ---

func _save_time() -> Dictionary:
	if not time_manager: return {}
	return {
		"day": time_manager.day,
		"hour": time_manager.hour,
		"minute": time_manager.minute
	}

func _load_time(data: Dictionary) -> void:
	if not time_manager or data.is_empty(): return
	time_manager.day = data.get("day", 1)
	time_manager.hour = data.get("hour", 6)
	time_manager.minute = data.get("minute", 0)
	# Force update label
	time_manager.emit_signal("minute_changed", time_manager.minute)

func _save_map() -> Dictionary:
	if not map_manager: return {}
	
	# 1. Terrain & Buildings
	var terrain_data = []
	var buildings_data = []
	
	for x in range(MapManager.MAP_SIZE_X):
		for y in range(MapManager.MAP_SIZE_Y):
			var grid_pos = Vector2i(x, y)
			
			# Terrain
			var t_id = map_manager.tile_map.get_cell_atlas_coords(MapManager.LAYER_TERRAIN, grid_pos)
			terrain_data.append([t_id.x, t_id.y])
			
			# Building
			var b_source_id = map_manager.tile_map.get_cell_source_id(MapManager.LAYER_BUILDINGS, grid_pos)
			if b_source_id != -1:
				var b_id = map_manager.tile_map.get_cell_atlas_coords(MapManager.LAYER_BUILDINGS, grid_pos)
				var b_data = {
					"x": x, "y": y,
					"id": [b_id.x, b_id.y]
				}
				# Save health state
				if map_manager.building_states.has(grid_pos):
					b_data["state"] = map_manager.building_states[grid_pos]
				
				buildings_data.append(b_data)
	
	# 2. Resources
	var resources_data = []
	# Filter invalid resources first
	map_manager.resources = map_manager.resources.filter(func(r): return is_instance_valid(r))
	
	print("SaveManager: Saving ", map_manager.resources.size(), " resources...")
	
	for res in map_manager.resources:
		if not is_instance_valid(res): continue
		
		resources_data.append({
			"type": res.resource_type,
			"amount": res.amount,
			"health": res.health,
			"pos": [res.position.x, res.position.y]
		})
		
	# 3. Stockpiles
	var stockpiles_data = []
	print("SaveManager: Saving ", map_manager.stockpile_tiles.size(), " stockpile tiles...")
	
	for grid_pos in map_manager.stockpile_tiles:
		var entry = {
			"x": grid_pos.x,
			"y": grid_pos.y,
			"settings": map_manager.stockpile_settings.get(grid_pos, {})
		}
		stockpiles_data.append(entry)
		
	return {
		"terrain": terrain_data,
		"buildings": buildings_data,
		"resources": resources_data,
		"stockpiles": stockpiles_data
	}

func _load_map(data: Dictionary) -> void:
	if not map_manager or data.is_empty(): return
	
	print("Loading Map...")
	
	# Clear existing resources
	for res in map_manager.resources:
		if is_instance_valid(res):
			res.queue_free()
	map_manager.resources.clear()
	
	# Clear existing blueprints/jobs?
	# JobManager.clear_all() # Assuming we implement this later
	
	# 1. Terrain
	var terrain_list = data.get("terrain", [])
	if terrain_list.size() == MapManager.MAP_SIZE_X * MapManager.MAP_SIZE_Y:
		for i in range(terrain_list.size()):
			# Saved: x outer, y inner
			
			var x = int(i / float(MapManager.MAP_SIZE_Y))
			var y = i % MapManager.MAP_SIZE_Y
			
			var t_coords = terrain_list[i]
			map_manager.tile_map.set_cell(MapManager.LAYER_TERRAIN, Vector2i(x, y), 0, Vector2i(t_coords[0], t_coords[1]))
			
			# Update pathfinding for water
			if Vector2i(t_coords[0], t_coords[1]) == MapManager.TILE_WATER:
				map_manager.astar.set_point_solid(Vector2i(x, y), true)
			else:
				map_manager.astar.set_point_solid(Vector2i(x, y), false)
	
	# 2. Buildings
	# Clear old buildings first?
	map_manager.tile_map.clear_layer(MapManager.LAYER_BUILDINGS)
	map_manager.building_states.clear()
	
	# Clear old stations
	var pm = map_manager.get_node_or_null("/root/ProductionManager")
	if pm:
		pm.stations.clear()
	
	for b in data.get("buildings", []):
		var grid_pos = Vector2i(b["x"], b["y"])
		var tile_id = Vector2i(b["id"][0], b["id"][1])
		
		# Restore state (health) and ID
		var building_id_str = ""
		if b.has("state"):
			map_manager.building_states[grid_pos] = b["state"]
			building_id_str = b["state"].get("id", "")
		else:
			# Fallback if loading old save or state missing: init full health
			var game_data = map_manager.get_node("/root/GameData")
			var def = game_data.get_building_def_by_tile(tile_id)
			var max_h = def.get("max_health", 100) if not def.is_empty() else 100
			map_manager.building_states[grid_pos] = { "current_health": max_h, "max_health": max_h }
			building_id_str = def.get("id", "")
		
		# Determine Source ID and Atlas Coords based on String ID if possible
		var source_id = 0
		var final_atlas_coords = tile_id
		
		if building_id_str != "":
			var game_data = map_manager.get_node("/root/GameData")
			var def = game_data.get_building_def(building_id_str)
			if not def.is_empty():
				source_id = def.get("runtime_source_id", 0)
				if def.has("runtime_atlas_coords"):
					final_atlas_coords = def["runtime_atlas_coords"]
				else:
					var t = def.get("construction", {}).get("tile_id", [0, 0])
					final_atlas_coords = Vector2i(t[0], t[1])
		
		map_manager.tile_map.set_cell(MapManager.LAYER_BUILDINGS, grid_pos, source_id, final_atlas_coords)
		
		# Register Station
		if pm and building_id_str != "":
			pm.register_station(grid_pos, building_id_str)
		
		# Update AStar
		if building_id_str == "wall_stone" or building_id_str == "wall_black": # Hardcoded for now, or check def
			map_manager.astar.set_point_solid(grid_pos, true)
		elif tile_id == MapManager.TILE_STONE_WALL and building_id_str == "": # Fallback
			map_manager.astar.set_point_solid(grid_pos, true)
			
	# 3. Resources
	var res_list = data.get("resources", [])
	print("SaveManager: Loading ", res_list.size(), " resources...")
	
	for r in res_list:
		var pos = Vector2(r["pos"][0], r["pos"][1])
		var grid_pos = map_manager.world_to_grid(pos) # Re-snap to be safe or use raw pos
		# spawn_resource usually takes grid_pos and centers it. 
		# But saved pos is exact world pos.
		# Let's use spawn_resource logic but force position
		var res = map_manager.spawn_resource(grid_pos, r["type"], r["amount"])
		if res:
			res.position = pos # Override exact position
			if r.has("health"):
				res.health = r["health"]
		else:
			printerr("SaveManager: Failed to spawn resource ", r["type"])
		
	# 4. Stockpiles
	var stock_list = data.get("stockpiles", [])
	print("SaveManager: Loading ", stock_list.size(), " stockpiles...")
	
	map_manager.stockpile_tiles.clear()
	map_manager.stockpile_settings.clear()
	# Clear visual indicators? ZoneManager handles visuals.
	# We might need to refresh ZoneManager.
	
	for s in stock_list:
		var grid_pos = Vector2i(s["x"], s["y"])
		map_manager.add_stockpile_tile(grid_pos)
		map_manager.stockpile_settings[grid_pos] = s["settings"]
		
	# TODO: Notify ZoneManager to redraw?
	# We can emit a signal or call a method if we have access.
	# Since ZoneManager draws based on tiles, we might need to trigger a redraw.
	var zone_manager = map_manager.get_tree().root.find_child("ZoneManager", true, false)
	if zone_manager:
		zone_manager.refresh_visuals()

func _save_pawns() -> Array:
	var pawns_data = []
	var pawns = map_manager.get_tree().get_nodes_in_group("Pawns")
	
	for pawn in pawns:
		var p_data = {
			"name": pawn.name,
			"pos": [pawn.position.x, pawn.position.y],
			"inventory": pawn.inventory,
			"health": pawn.health,
			"needs": {}
		}
		
		for need_name in pawn.needs:
			p_data["needs"][need_name] = pawn.needs[need_name].current_value
			
		pawns_data.append(p_data)
	return pawns_data

func _load_pawns(data: Array) -> void:
	if not pawn_container: return
	
	# Clear existing pawns
	var existing = map_manager.get_tree().get_nodes_in_group("Pawns")
	for p in existing:
		p.queue_free()
		
	# Recreate pawns
	var pawn_scene = load("res://Scripts/Entities/Pawn.gd") # Assuming it's a script-based spawn or we load scene
	# Wait, how are pawns spawned? Usually Main.gd does it.
	# We'll stick to script instantiation if that's how it was done, or load a PackedScene if available.
	# The user code doesn't show a Pawn.tscn, just Pawn.gd being used.
	
	for p_data in data:
		var pawn = pawn_scene.new()
		pawn.name = p_data.get("name", "Serf")
		pawn_container.add_child(pawn)
		
		var pos = Vector2(p_data["pos"][0], p_data["pos"][1])
		pawn.setup(map_manager, pos)
		
		# Restore inventory
		pawn.inventory = p_data.get("inventory", {})
		
		# Restore health
		if p_data.has("health"):
			pawn.health = p_data["health"]
		
		# Restore needs
		# Needs are created in _ready -> _setup_needs
		# We need to update their values
		var saved_needs = p_data.get("needs", {})
		for need_name in saved_needs:
			if pawn.needs.has(need_name):
				pawn.needs[need_name].current_value = saved_needs[need_name]

func _save_jobs() -> Array:
	var jobs_data = []
	for job in JobManager.available_jobs:
		var j_data = {
			"type": job.type,
			"target_pos": [job.target_position.x, job.target_position.y],
			"target_grid": [job.target_grid_pos.x, job.target_grid_pos.y],
			"build_id": job.build_id,
			"req_res": job.required_resources,
			"del_res": job.delivered_resources,
			"related_obj_pos": null
		}
		
		if is_instance_valid(job.related_object):
			# If it's a resource (Haul/Harvest), save its position to find it later
			if job.related_object is Node2D:
				j_data["related_obj_pos"] = [job.related_object.position.x, job.related_object.position.y]
				
		jobs_data.append(j_data)
	return jobs_data

func _load_jobs(data: Array) -> void:
	JobManager.clear_all()
	
	# Also clear any existing Blueprints that might be lingering (though Map load clears scene usually? No, MapManager clears tiles/resources)
	# Blueprints are children of MapManager usually.
	for child in map_manager.get_children():
		if child.is_in_group("blueprints"):
			child.queue_free()
			
	for j_data in data:
		var type = int(j_data["type"])
		var target_pos = Vector2(j_data["target_pos"][0], j_data["target_pos"][1])
		var target_grid = Vector2i(j_data["target_grid"][0], j_data["target_grid"][1])
		
		# Load build_id as String, fallback for old saves (Array/Vector2i)
		var build_id = ""
		var saved_id = j_data.get("build_id")
		if saved_id is Array: # Old save format
			# We can't easily convert old Tile IDs to String IDs without a lookup table or just ignore.
			# But since we just broke backward compatibility for ID types, let's assume we start fresh or try to map if critical.
			# For now, just default empty or map known IDs if we want to be nice.
			pass 
		elif saved_id is String:
			build_id = saved_id
			
		var req_res = j_data["req_res"]
		var del_res = j_data.get("del_res", {}) # Use get for safety if old saves exist
		
		var related_obj = null
		
		# 1. Handle Blueprints (BUILD Jobs)
		if type == Job.Type.BUILD:
			# Recreate Blueprint
			var bp_script = load("res://Scripts/Entities/Blueprint.gd")
			var bp = bp_script.new()
			map_manager.add_child(bp)
			bp.position = target_pos # Or use get_cell_center(target_grid)
			bp.setup(target_grid, build_id)
			related_obj = bp
			
		# 2. Handle Resources (HAUL/HARVEST Jobs)
		elif type in [Job.Type.HAUL, Job.Type.HARVEST]:
			var obj_pos_data = j_data.get("related_obj_pos")
			if obj_pos_data:
				var obj_pos = Vector2(obj_pos_data[0], obj_pos_data[1])
				# Find resource at this position
				# Since floats can be slightly off, use a small threshold or grid snap
				# Actually resources are stored in map_manager.resources
				for res in map_manager.resources:
					if is_instance_valid(res) and res.position.distance_squared_to(obj_pos) < 1.0:
						related_obj = res
						break
				
				# If resource not found (e.g. glitch), skip job or create without obj?
				if not related_obj:
					print("Warning: Could not find related resource for job at ", target_grid)
					continue
		
		# Create Job
		var job = Job.new(type, target_pos, target_grid, build_id, related_obj, req_res)
		job.delivered_resources = del_res # Restore delivered amount
		
		JobManager.add_job(job)
