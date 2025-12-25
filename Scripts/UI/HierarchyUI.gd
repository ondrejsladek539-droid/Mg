extends PanelContainer

class_name HierarchyUI

# UI Nodes - Retrieved from Scene
@onready var department_list: VBoxContainer = %DepartmentList
@onready var details_panel: VBoxContainer = %DetailsPanel
@onready var reports_container: VBoxContainer = %ReportsContainer
@onready var title_lbl: Label = %TitleLabel
@onready var close_btn: Button = %CloseButton

var selected_department: int = 1 # Default to Farming
var brush_type: int = 1 # Default to WORK brush

var hierarchy_manager: Node

# Draggable Logic
var dragging := false
var drag_offset := Vector2.ZERO

func _ready() -> void:
	# Find HierarchyManager
	if has_node("/root/HierarchyManager"):
		hierarchy_manager = get_node("/root/HierarchyManager")
		hierarchy_manager.hierarchy_changed.connect(_refresh_details)
		hierarchy_manager.new_report.connect(_on_new_report)
	
	_setup_theme()
	_setup_connections()
	_populate_departments()
	_refresh_details()

func _setup_theme() -> void:
	if has_node("/root/ThemeManager"):
		var tm = get_node("/root/ThemeManager")
		tm.apply_panel_style(self)
		title_lbl.add_theme_font_size_override("font_size", tm.get_font_size("size_title"))

func _setup_connections() -> void:
	close_btn.pressed.connect(queue_free)

func _populate_departments() -> void:
	for child in department_list.get_children():
		child.queue_free()
		
	for i in range(1, 6): # Skip NONE (0)
		var btn = Button.new()
		if hierarchy_manager:
			btn.text = hierarchy_manager.get_department_name(i)
		else:
			btn.text = "Dep " + str(i)
		btn.pressed.connect(func(): _select_department(i))
		department_list.add_child(btn)

# --- Event Handlers ---

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				dragging = true
				drag_offset = get_global_mouse_position() - global_position
			else:
				dragging = false
	elif event is InputEventMouseMotion and dragging:
		global_position = get_global_mouse_position() - drag_offset

func _select_department(dep_id: int) -> void:
	selected_department = dep_id
	_refresh_details()

func _refresh_details() -> void:
	if not hierarchy_manager: return
	if not details_panel: return
	
	# Clear previous
	for c in details_panel.get_children():
		c.queue_free()
		
	var dep_name = hierarchy_manager.get_department_name(selected_department)
	var dep_data = hierarchy_manager.departments.get(selected_department)
	
	if not dep_data: return
	
	# Title
	var title = Label.new()
	title.text = dep_name
	title.add_theme_font_size_override("font_size", 20)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	details_panel.add_child(title)
	
	details_panel.add_child(HSeparator.new())
	
	# --- Leader Section ---
	var l_lbl = Label.new()
	l_lbl.text = "Vedoucí:"
	details_panel.add_child(l_lbl)
	
	var leader = dep_data["leader"]
	if is_instance_valid(leader):
		var l_box = HBoxContainer.new()
		var l_name = Label.new()
		var p_name = leader.get("pawn_name")
		if p_name != null and str(p_name) != "":
			l_name.text = str(p_name)
		else:
			l_name.text = leader.name
			
		l_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l_box.add_child(l_name)
		
		# Traits display
		if not leader.traits.is_empty():
			var traits_lbl = Label.new()
			var t_names = []
			var gd = get_node("/root/GameData")
			for t_id in leader.traits:
				var t_def = gd.traits.get(t_id, {})
				t_names.append(t_def.get("name", t_id))
			traits_lbl.text = "(" + ", ".join(t_names) + ")"
			traits_lbl.modulate = Color.YELLOW
			l_box.add_child(traits_lbl)
		
		var unassign_btn = Button.new()
		unassign_btn.text = "Odvolat"
		unassign_btn.pressed.connect(func():
			leader.set_role(0) # Back to worker
			leader.set_department(0)
			hierarchy_manager.assign_leader(leader, 0) # Trigger update
		)
		l_box.add_child(unassign_btn)
		details_panel.add_child(l_box)
	else:
		var assign_btn = Button.new()
		assign_btn.text = "Jmenovat vedoucího..."
		assign_btn.pressed.connect(_open_assign_leader_popup)
		details_panel.add_child(assign_btn)
		
	details_panel.add_child(HSeparator.new())
	
	# --- Policy Section ---
	var p_hbox = HBoxContainer.new()
	details_panel.add_child(p_hbox)
	
	var p_lbl = Label.new()
	p_lbl.text = "Politika:"
	p_hbox.add_child(p_lbl)
	
	var policy_opt = OptionButton.new()
	var game_data = get_node("/root/GameData")
	var current_pol = dep_data.get("active_policy", "standard")
	var idx = 0
	var to_select = 0
	
	# Populate policies
	for p_id in game_data.policies:
		var p_def = game_data.policies[p_id]
		# Filter by department?
		var target_dep = p_def.get("department", "ANY")
		if target_dep == "ANY" or target_dep == _get_dep_string(selected_department):
			policy_opt.add_item(p_def.get("name", p_id))
			policy_opt.set_item_metadata(idx, p_id)
			if p_id == current_pol:
				to_select = idx
			idx += 1
			
	policy_opt.selected = to_select
	policy_opt.item_selected.connect(func(index):
		var p_id = policy_opt.get_item_metadata(index)
		hierarchy_manager.set_department_policy(selected_department, p_id)
	)
	p_hbox.add_child(policy_opt)
	
	# Stats Display
	var stats = dep_data.get("stats", {})
	var eff = stats.get("efficiency", 1.0)
	var mood = stats.get("mood_modifier", 0.0)
	
	var stats_lbl = Label.new()
	stats_lbl.text = "Efektivita: %d%% | Nálada: %+d" % [eff * 100, mood]
	if eff > 1.0: stats_lbl.modulate = Color.GREEN
	elif eff < 1.0: stats_lbl.modulate = Color.RED
	details_panel.add_child(stats_lbl)
	
	# --- Schedule Section ---
	details_panel.add_child(HSeparator.new())
	
	var sched_lbl = Label.new()
	sched_lbl.text = "Rozvrh (24h):"
	details_panel.add_child(sched_lbl)
	
	# Palette
	var palette_box = HBoxContainer.new()
	details_panel.add_child(palette_box)
	
	var palette_lbl = Label.new()
	palette_lbl.text = "Nástroj:"
	palette_box.add_child(palette_lbl)
	
	var brush_types = [
		{"id": 0, "name": "Spánek", "color": Color(0.2, 0.2, 0.8)},
		{"id": 1, "name": "Práce", "color": Color(0.9, 0.6, 0.1)},
		{"id": 2, "name": "Volno", "color": Color(0.2, 0.8, 0.2)}
	]
	
	for b in brush_types:
		var btn = Button.new()
		btn.text = b["name"]
		if brush_type == b["id"]:
			btn.text = "[" + b["name"] + "]"
			
		var style = StyleBoxFlat.new()
		style.bg_color = b["color"]
		btn.add_theme_stylebox_override("normal", style)
		btn.add_theme_stylebox_override("hover", style)
		btn.add_theme_stylebox_override("pressed", style)
		
		btn.pressed.connect(func():
			brush_type = b["id"]
			_refresh_details()
		)
		palette_box.add_child(btn)
	
	# Schedule Grid
	var sched_hbox = HBoxContainer.new()
	sched_hbox.add_theme_constant_override("separation", 1)
	details_panel.add_child(sched_hbox)
	
	var schedule = dep_data.get("schedule", [])
	if schedule.size() != 24:
		schedule.resize(24)
		schedule.fill(1) # Default to work if missing
	
	for h in range(24):
		var hour_rect = ColorRect.new()
		hour_rect.custom_minimum_size = Vector2(12, 24)
		# Ensure mouse events are processed but don't stop propagation unnecessarily for drag? 
		# Actually STOP is fine for ColorRect as it doesn't capture focus like Button.
		hour_rect.mouse_filter = Control.MOUSE_FILTER_STOP 
		hour_rect.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		
		var type = schedule[h]
		var tooltip = "%02d:00 - %02d:00\n" % [h, h+1]
		
		# Function to resolve color
		var get_col = func(t):
			match t:
				0: return Color(0.2, 0.2, 0.8) # Sleep
				1: return Color(0.9, 0.6, 0.1) # Work
				2: return Color(0.2, 0.8, 0.2) # Leisure
			return Color.GRAY
			
		hour_rect.color = get_col.call(type)
		hour_rect.tooltip_text = tooltip
		
		# Painting logic
		var apply_sched = func():
			# Update data (no signal)
			hierarchy_manager.set_department_schedule_hour(selected_department, h, brush_type, false)
			# Update visual immediately
			hour_rect.color = get_col.call(brush_type)
			
		hour_rect.gui_input.connect(func(event):
			if event is InputEventMouseButton:
				if event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
					apply_sched.call()
		)
		
		hour_rect.mouse_entered.connect(func():
			if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
				apply_sched.call()
		)
		
		sched_hbox.add_child(hour_rect)
		
	details_panel.add_child(HSeparator.new())

	# --- Workers Target Section ---
	var w_hbox = HBoxContainer.new()
	details_panel.add_child(w_hbox)
	
	var w_lbl = Label.new()
	w_lbl.text = "Cílový stav:"
	w_hbox.add_child(w_lbl)
	
	var target_count = dep_data.get("target_workers", 0)
	
	var minus_btn = Button.new()
	minus_btn.text = "-"
	minus_btn.pressed.connect(func():
		hierarchy_manager.set_department_target(selected_department, target_count - 1)
	)
	w_hbox.add_child(minus_btn)
	
	var count_lbl = Label.new()
	count_lbl.text = str(target_count)
	count_lbl.custom_minimum_size = Vector2(30, 0)
	count_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	w_hbox.add_child(count_lbl)
	
	var plus_btn = Button.new()
	plus_btn.text = "+"
	plus_btn.pressed.connect(func():
		hierarchy_manager.set_department_target(selected_department, target_count + 1)
	)
	w_hbox.add_child(plus_btn)
	
	# Current Count info
	var current_workers = dep_data["workers"]
	var curr_lbl = Label.new()
	curr_lbl.text = "(Aktuálně: " + str(current_workers.size()) + ")"
	w_hbox.add_child(curr_lbl)
	
	details_panel.add_child(HSeparator.new())
	
	# --- Worker List (Read Only) ---
	var list_scroll = ScrollContainer.new()
	list_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	details_panel.add_child(list_scroll)
	
	var list_vbox = VBoxContainer.new()
	list_scroll.add_child(list_vbox)
	
	for worker in current_workers:
		if not is_instance_valid(worker): continue
		var row = HBoxContainer.new()
		var name_lbl = Label.new()
		name_lbl.text = worker.name
		
		# Status indicators
		if worker.get("is_injured"):
			name_lbl.text += " (ZRANĚN)"
			name_lbl.modulate = Color.ORANGE
		elif worker.get("morale") < 20.0:
			name_lbl.text += " (NAŠTVANÝ)"
			name_lbl.modulate = Color(1, 0.5, 0.5) # Light Red
			
		row.add_child(name_lbl)
		
		# Show skill?
		var skill_val = _get_worker_skill_for_dep(worker, selected_department)
		var skill_lbl = Label.new()
		skill_lbl.text = " (Skill: " + str(skill_val) + ")"
		skill_lbl.modulate = Color.GRAY
		row.add_child(skill_lbl)
		
		list_vbox.add_child(row)

func _get_dep_string(dep_id: int) -> String:
	match dep_id:
		1: return "FARMING"
		2: return "CRAFTING"
		3: return "SECURITY"
		4: return "LOGISTICS"
		5: return "FAITH"
	return "NONE"

func _get_worker_skill_for_dep(pawn: Node, dep_id: int) -> int:
	var skill = "general"
	match dep_id:
		1: skill = "farming"
		2: skill = "crafting"
		3: skill = "combat"
		5: skill = "social"
	return pawn.skills.get(skill, 0)

func _on_new_report(data: Dictionary) -> void:
	var entry = VBoxContainer.new()
	
	var header = Label.new()
	header.text = "Od: " + data["source"] + " [" + data["type"] + "]"
	header.modulate = Color.ORANGE
	entry.add_child(header)
	
	var desc = Label.new()
	desc.text = data["description"]
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	entry.add_child(desc)
	
	var solve_btn = Button.new()
	solve_btn.text = "Vyřešit"
	solve_btn.pressed.connect(func(): entry.queue_free())
	entry.add_child(solve_btn)
	
	entry.add_child(HSeparator.new())
	
	reports_container.add_child(entry)

func _open_assign_leader_popup() -> void:
	# Temporary: Find first worker without department and promote
	for p in get_tree().get_nodes_in_group("Pawns"):
		if p.role == 0 and p.department == 0:
			p.set_role(1) # Leader
			hierarchy_manager.assign_leader(p, selected_department)
			return
	print("No eligible workers found for Leader!")
