extends Node2D

# --- Main Game Scene ---
# Orchestrates the game startup

var map_manager: MapManager
var construction_manager: ConstructionManager
var selection_manager: SelectionManager
var zone_manager: ZoneManager
var time_manager: TimeManager
var save_manager: SaveManager
var camera: Camera2D
var ui_layer: CanvasLayer

var day_night_modulate: CanvasModulate


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_setup_map()
	_setup_camera()
	_setup_time_system()
	_setup_entities()
	_setup_construction()
	_setup_zone_manager()
	_setup_selection()
	_setup_save_system()
	_setup_ui()

func _setup_save_system() -> void:
	save_manager = load("res://Scripts/Core/SaveManager.gd").new()
	add_child(save_manager)
	save_manager.setup(map_manager, time_manager, self)


func _process(_delta: float) -> void:
	if time_manager and day_night_modulate:
		var intensity = time_manager.get_daylight_intensity()
		day_night_modulate.color = Color(intensity, intensity, intensity * 1.1) # Slightly blue at night

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			# Cancel build/zone mode if active
			if construction_manager and construction_manager.current_mode != ConstructionManager.Mode.NONE:
				construction_manager.set_build_mode(false)
				if zone_manager: zone_manager.set_mode(ZoneManager.Mode.NONE)

func _setup_time_system() -> void:
	time_manager = load("res://Scripts/Core/TimeManager.gd").new()
	add_child(time_manager)
	
	day_night_modulate = CanvasModulate.new()
	day_night_modulate.color = Color.WHITE
	add_child(day_night_modulate)

func _setup_map() -> void:
	map_manager = MapManager.new()
	add_child(map_manager)

func _setup_camera() -> void:
	camera = load("res://Scripts/Core/RTSCamera.gd").new()
	add_child(camera)
	# Center camera roughly
	camera.position = Vector2(1000, 1000)

func _setup_entities() -> void:
	# Spawn a starting population
	var pawn_script = load("res://Scripts/Entities/Pawn.gd")
	var names = [
		"Aleš", "Bára", "Cyril", "Dana", "Emil", 
		"Filip", "Gábina", "Honza", "Ivan", "Jana", 
		"Karel", "Lenka", "Martin", "Nina", "Ondra",
		"Petr", "Quido", "Radka", "Standa", "Tereza"
	]
	
	# Spawn 15 pawns
	for i in range(15):
		var pawn = pawn_script.new()
		var p_name = names.pick_random()
		# Ensure unique node name
		pawn.name = p_name + "_" + str(i)
		pawn.pawn_name = p_name
		# We might want a display name property later, but for now Node.name is used by Pawn.gd
		
		add_child(pawn)
		
		# Spread them around center
		var spawn_pos = Vector2(1050, 1050) + Vector2(randf_range(-100, 100), randf_range(-100, 100))
		pawn.setup(map_manager, spawn_pos)

func _setup_construction() -> void:
	construction_manager = ConstructionManager.new()
	add_child(construction_manager)
	construction_manager.setup(map_manager, camera)

func _setup_zone_manager() -> void:
	zone_manager = load("res://Scripts/Core/ZoneManager.gd").new()
	add_child(zone_manager)
	zone_manager.setup(map_manager, construction_manager)

func _setup_selection() -> void:
	selection_manager = load("res://Scripts/Core/SelectionManager.gd").new()
	add_child(selection_manager)
	selection_manager.setup(construction_manager, zone_manager)

func _setup_ui() -> void:
	ui_layer = CanvasLayer.new()
	ui_layer.layer = 100 # Ensure it's on top
	add_child(ui_layer)
	
	var hud = load("res://Scripts/UI/HUD.tscn").instantiate()
	ui_layer.add_child(hud)
	
	hud.setup(map_manager, construction_manager, zone_manager, selection_manager, time_manager, save_manager)
