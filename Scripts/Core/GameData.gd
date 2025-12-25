extends Node

# --- GameData (Autoload) ---
# Handles loading and accessing JSON data for game entities.
# Acts as the central database for items, buildings, vegetation, etc.

# NOTE: This script is intended to be an Autoload named "GameData".
# If referencing via class_name is preferred, uncomment below, but usually Autoloads are accessed by their node name.
# class_name GameDataClass 

signal data_loaded

# Database: ID -> Dictionary
var database: Dictionary = {}

# Categories for easier lookup (optional)
var items: Dictionary = {}
var buildings: Dictionary = {}
var vegetation: Dictionary = {}
var pawns: Dictionary = {}
var world_gen: Dictionary = {}
var jobs: Dictionary = {}
var recipes: Dictionary = {}
var traits: Dictionary = {}
var policies: Dictionary = {}
var events: Dictionary = {}

# Texture Cache
var texture_cache: Dictionary = {}
const MISSING_TEXTURE_PATH = "res://icon.svg" # Fallback

func _ready() -> void:
	load_all_data()

func load_all_data() -> void:
	print("GameData: Loading definitions...")
	
	# Load Items and general definitions
	_load_json_file("res://Data/items.json")
	
	# Load Buildings
	_load_json_file("res://Data/buildings.json")
	
	# Load Vegetation
	_load_json_file("res://Data/vegetation.json")
	
	# Load Pawns
	_load_json_file("res://Data/pawns.json")

	# Load Jobs
	_load_json_file("res://Data/jobs.json")

	# Load Recipes
	_load_json_file("res://Data/recipes.json")
	
	# Load Traits and Policies
	_load_json_file("res://Data/traits.json")
	_load_json_file("res://Data/policies.json")
	_load_json_file("res://Data/events.json")
	
	# Load World Gen
	_load_world_gen("res://Data/world_gen.json")
		
	print("GameData: Loaded ", database.size(), " entities.")
	emit_signal("data_loaded")

func _load_world_gen(path: String) -> void:
	if not FileAccess.file_exists(path):
		printerr("GameData: WorldGen file not found at ", path)
		return
		
	var file = FileAccess.open(path, FileAccess.READ)
	var content = file.get_as_text()
	var json = JSON.new()
	var error = json.parse(content)
	
	if error == OK:
		world_gen = json.data
	else:
		printerr("GameData: JSON Parse Error in ", path)

func _load_json_file(path: String) -> void:
	if not FileAccess.file_exists(path):
		printerr("GameData: Data file not found at ", path)
		return
		
	var file = FileAccess.open(path, FileAccess.READ)
	var content = file.get_as_text()
	var json = JSON.new()
	var error = json.parse(content)
	
	if error == OK:
		var data = json.data
		if typeof(data) == TYPE_ARRAY:
			_process_data_array(data)
		else:
			printerr("GameData: JSON root must be an Array in ", path)
	else:
		printerr("GameData: JSON Parse Error in ", path, ": ", json.get_error_message(), " at line ", json.get_error_line())

func _process_data_array(data: Array) -> void:
	for entry in data:
		if not entry.has("id"):
			printerr("GameData: Entry missing 'id': ", entry)
			continue
			
		var id = entry["id"]
		database[id] = entry
		
		# Categorize
		var type = entry.get("type", "misc")
		
		# Auto-detect traits and policies based on fields if type is missing or generic
		if entry.has("effects") and entry.has("department"):
			type = "policy"
		elif entry.has("effects") and entry.has("loyalty_gain"): # Heuristic for traits
			type = "trait"

		# Pawns don't have a "type" field usually, check if in pawns.json logic or just assume?
		# Actually, my pawns.json doesn't have "type".
		# Better to deduce or let the caller context handle it.
		# But wait, I'm calling _load_json_file for everything.
		
		if items.has(id) or buildings.has(id) or vegetation.has(id) or pawns.has(id):
			# Already categorized?
			pass
		
		match type:
			"consumable", "weapon", "tool", "material":
				items[id] = entry
			"building":
				buildings[id] = entry
			"vegetation", "resource_node":
				vegetation[id] = entry
			"policy":
				policies[id] = entry
			"trait":
				traits[id] = entry
		
		# Fallback for Pawns if no type
		if entry.has("stats") and entry.has("needs") and not entry.has("type"):
			pawns[id] = entry

		# Check for Job definitions
		if entry.has("enum_value"):
			jobs[id] = entry
			
		# Check for Recipes
		if type == "recipe" or entry.has("ingredients"):
			recipes[id] = entry

		# Check for Events
		if entry.has("duration") and entry.has("weight") and entry.has("effects") and not entry.has("type"):
			events[id] = entry

func get_def(id: String) -> Dictionary:
	return database.get(id, {})

func get_texture(path: String) -> Texture2D:
	if path.is_empty():
		return load(MISSING_TEXTURE_PATH)
		
	if texture_cache.has(path):
		return texture_cache[path]
		
	if ResourceLoader.exists(path):
		var tex = load(path)
		if tex is Texture2D:
			texture_cache[path] = tex
			return tex
			
	print("GameData: Texture not found: ", path)
	return load(MISSING_TEXTURE_PATH)

func get_icon(id: String) -> Texture2D:
	var def = get_def(id)
	if def.is_empty(): return load(MISSING_TEXTURE_PATH)
	
	var assets = def.get("assets", {})
	var icon_path = assets.get("icon", "")
	
	if icon_path == "" and def.has("texture"):
		icon_path = def["texture"]
		
	return get_texture(icon_path)

func get_building_def(id: String) -> Dictionary:
	return buildings.get(id, {})

func get_building_def_by_tile(tile_id: Vector2i) -> Dictionary:
	# Deprecated: Prefer get_building_def(id)
	for id in buildings:
		var def = buildings[id]
		var tid_arr = def.get("construction", {}).get("tile_id", [])
		if tid_arr.size() == 2:
			if tid_arr[0] == tile_id.x and tid_arr[1] == tile_id.y:
				return def
	return {}

func get_job_def_by_enum(enum_val: int) -> Dictionary:
	for id in jobs:
		if jobs[id].get("enum_value") == enum_val:
			return jobs[id]
	return {}
