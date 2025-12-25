extends ResourceItem

class_name Plant

var growth_progress: float = 0.0 # 0.0 to 1.0
var days_to_mature: float = 5.0
var allowed_seasons: Array = []
var sow_work_needed: float = 1.0

# Visuals
var stages: Array = []

func setup_plant(type: String) -> void:
	# Call parent setup
	setup(type, 1)
	
	# Load plant specific stats
	var game_data = get_node("/root/GameData")
	var def = game_data.get_def(resource_type)
	
	if not def.is_empty():
		if def.has("growth"):
			days_to_mature = def["growth"].get("days_to_mature", 5.0)
			allowed_seasons = def["growth"].get("seasons", [])
			sow_work_needed = def["growth"].get("sow_work", 1.0)
			
		if def.has("assets") and def["assets"].has("stages"):
			stages = def["assets"]["stages"]
			
	_update_stage_visual()

func _ready() -> void:
	super._ready() # Calls ResourceItem._ready which finds TimeManager
	# But we can also ensure it's found if super didn't (though it should)
	if not time_manager:
		time_manager = get_tree().root.find_child("TimeManager", true, false)

func _process(delta: float) -> void:
	super._process(delta)
	
	if growth_progress >= 1.0: return
	
	# Growth Logic
	# 1. Check Season
	if not time_manager: return
	
	var season_key = time_manager.get_season_key()
	
	# Check if season is allowed
	var season_ok = false
	for s in allowed_seasons:
		if s == season_key:
			season_ok = true
			break
			
	if not season_ok:
		# Die if winter or not allowed season (and strictly enforced)
		if season_key == "WINTER":
			_die("Frozen by winter")
		return
		
	# 2. Check Light (Night/Day)
	if time_manager.is_night: return
	
	# 3. Grow
	# Calculate growth based on game time
	# days_to_mature * 1440 (minutes per day) = total game minutes
	var total_minutes_needed = days_to_mature * 1440.0
	if total_minutes_needed <= 0: total_minutes_needed = 1.0
	
	# How many game minutes passed in this frame?
	var game_minutes_passed = delta * time_manager.game_minutes_per_real_sec
	
	var growth_increment = game_minutes_passed / total_minutes_needed
	
	# Debug/Testing speedup (optional, remove for release)
	# growth_increment *= 100.0 
	
	growth_progress += growth_increment
	
	if growth_progress >= 1.0:
		growth_progress = 1.0
		# Update yield amount based on maturity
		_update_yield()
	
	_update_stage_visual()

func _die(reason: String) -> void:
	print("Plant died: ", reason)
	# Remove from MapManager growing zones if tracked there?
	# MapManager tracks 'plant_ref'. We should probably notify or just queue_free.
	# If we queue_free, the MapManager ref becomes null (if using weakref) or invalid.
	# Let's just queue_free for now.
	queue_free()

func _update_yield() -> void:
	var game_data = get_node("/root/GameData")
	var def = game_data.get_def(resource_type)
	if not def.is_empty() and def.has("stats"):
		amount = def["stats"].get("harvest_yield", 1)

func _update_stage_visual() -> void:
	if stages.is_empty(): return
	if not sprite: return
	
	var stage_idx = int(growth_progress * (stages.size() - 1))
	stage_idx = clamp(stage_idx, 0, stages.size() - 1)
	
	var tex_path = stages[stage_idx]
	var tex = load(tex_path)
	if tex:
		sprite.texture = tex
		# Center/Offset logic
		if tex.get_height() > 32:
			sprite.offset.y = -(tex.get_height() - 32) / 2.0
		else:
			sprite.offset = Vector2.ZERO

func _get_season_string(s: int) -> String:
	match s:
		0: return "SPRING"
		1: return "SUMMER"
		2: return "AUTUMN"
		3: return "WINTER"
	return ""
