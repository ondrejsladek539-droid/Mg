extends PanelContainer

class_name WorkTab

# UI Nodes
@onready var grid: GridContainer = %GridContainer
@onready var title_lbl: Label = %TitleLabel
@onready var drag_spacer: Control = %DragSpacer
@onready var lock_btn: Button = %LockBtn
@onready var close_btn: Button = %CloseBtn

var pawns: Array = []
var sorted_jobs: Array = []

var _dragging: bool = false
var _drag_offset: Vector2 = Vector2()
var _locked: bool = false

func _ready() -> void:
	_setup_theme()
	_setup_connections()

func _setup_theme() -> void:
	if has_node("/root/ThemeManager"):
		var tm = get_node("/root/ThemeManager")
		tm.apply_panel_style(self)
		title_lbl.add_theme_font_size_override("font_size", 24)

func _setup_connections() -> void:
	close_btn.pressed.connect(queue_free)
	lock_btn.toggled.connect(_on_lock_toggled.bind(lock_btn))
	drag_spacer.gui_input.connect(_on_header_gui_input)

func setup(pawn_list: Array) -> void:
	pawns = pawn_list
	_prepare_jobs()
	_populate_grid()

func _prepare_jobs() -> void:
	var game_data = get_node("/root/GameData")
	sorted_jobs = []
	
	for id in game_data.jobs:
		var def = game_data.jobs[id]
		if def.get("work_tab", false):
			sorted_jobs.append(def)
			
	# Sort by enum_value
	sorted_jobs.sort_custom(func(a, b):
		return a.get("enum_value", 0) < b.get("enum_value", 0)
	)

func _populate_grid() -> void:
	# Clean up previous content
	for child in grid.get_children():
		child.queue_free()
	
	# Set columns
	grid.columns = 1 + sorted_jobs.size()
	
	# Headers
	_add_header("Jméno")
	
	for job_def in sorted_jobs:
		_add_header(job_def.get("name", "Job"))
	
	# Rows
	for pawn in pawns:
		if not is_instance_valid(pawn): continue
		
		# Name
		var name_lbl = Label.new()
		name_lbl.text = pawn.name
		grid.add_child(name_lbl)
		
		# Buttons
		for job_def in sorted_jobs:
			var enum_val = int(job_def.get("enum_value", 0))
			_add_priority_button(pawn, enum_val)

func _on_lock_toggled(pressed: bool, btn: Button) -> void:
	_locked = pressed
	btn.text = "🔒" if _locked else "🔓"

func _on_header_gui_input(event: InputEvent) -> void:
	if _locked: return

	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_dragging = true
				_drag_offset = get_global_mouse_position() - global_position
			else:
				_dragging = false
	elif event is InputEventMouseMotion and _dragging:
		global_position = get_global_mouse_position() - _drag_offset

func _add_header(text: String) -> void:
	var lbl = Label.new()
	lbl.text = text
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.add_theme_color_override("font_color", Color.LIGHT_GRAY)
	grid.add_child(lbl)

func _add_priority_button(pawn: Node, job_type: int) -> void:
	var btn = Button.new()
	btn.custom_minimum_size = Vector2(40, 30)
	btn.focus_mode = Control.FOCUS_NONE 
	
	var current_prio = pawn.work_priorities.get(job_type, 0)
	_update_button_visual(btn, current_prio)
	
	# Connect gui_input
	btn.gui_input.connect(func(event):
		if event is InputEventMouseButton and event.pressed:
			var last_click = btn.get_meta("last_click_time", 0)
			var now = Time.get_ticks_msec()
			if now - last_click < 150: 
				return
			btn.set_meta("last_click_time", now)
			
			var fresh_prio = pawn.work_priorities.get(job_type, 0)
			var new_prio = fresh_prio
			
			if event.button_index == MOUSE_BUTTON_LEFT:
				if new_prio == 0: new_prio = 10
				elif new_prio > 1: new_prio -= 1
				else: new_prio = 0
			elif event.button_index == MOUSE_BUTTON_RIGHT:
				if new_prio == 0: new_prio = 1
				elif new_prio < 10: new_prio += 1
				else: new_prio = 0
			
			pawn.work_priorities[job_type] = new_prio
			_update_button_visual(btn, new_prio)
			get_viewport().set_input_as_handled()
	)
	
	grid.add_child(btn)

func _update_button_visual(btn: Button, priority: int) -> void:
	if priority == 0:
		btn.text = ""
		btn.modulate = Color(0.3, 0.3, 0.3) 
	else:
		btn.text = str(priority)
		var t = float(priority - 1) / 9.0 
		btn.modulate = Color.GREEN.lerp(Color.RED, t)
