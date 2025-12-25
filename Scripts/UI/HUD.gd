extends Control

class_name HUD

# References
var map_manager: MapManager
var construction_manager: ConstructionManager
var zone_manager: ZoneManager
var selection_manager: SelectionManager
var time_manager: TimeManager
var save_manager: SaveManager

# UI Elements (From Scene)
@onready var main_panel: PanelContainer = %MainPanel
@onready var time_panel: PanelContainer = %TimePanel
@onready var main_button_container: VBoxContainer = %MainButtonContainer
@onready var sub_menu_container: VBoxContainer = %SubMenuContainer
@onready var inspector_panel: PanelContainer = %InspectorPanel
@onready var inspector_content: VBoxContainer = %InspectorContent
@onready var time_label: Label = %TimeLabel
@onready var lock_btn: Button = %LockBtn
@onready var speed_hbox: HBoxContainer = %SpeedHBox

var scroll_container: ScrollContainer

# Other UI
var production_ui: Control # ProductionUI
var hierarchy_ui: Control # HierarchyUI

# Drag & Drop Variables
var dragging := false
var drag_offset := Vector2.ZERO
var time_panel_locked := false

func _ready() -> void:
	# Get reference to ScrollContainer (parent of SubMenuContainer)
	if sub_menu_container:
		scroll_container = sub_menu_container.get_parent()
		# Hide by default
		if scroll_container:
			scroll_container.visible = false

	# Ensure HierarchyManager exists (if not autoloaded)
	if not has_node("/root/HierarchyManager"):
		var hm = load("res://Scripts/Managers/HierarchyManager.gd").new()
		hm.name = "HierarchyManager"
		get_tree().root.call_deferred("add_child", hm)
		
	_setup_theme()
	_create_main_buttons()
	_setup_time_buttons()
	
	# Connect Lock Button
	if lock_btn:
		lock_btn.pressed.connect(toggle_time_panel_lock)
		lock_btn.toggled.connect(func(pressed): lock_btn.text = "🔒" if pressed else "🔓")

func setup(mm: MapManager, cm: ConstructionManager, zm: ZoneManager, sm: SelectionManager, tm: TimeManager, svm: SaveManager) -> void:
	map_manager = mm
	construction_manager = cm
	zone_manager = zm
	selection_manager = sm
	time_manager = tm
	save_manager = svm
	
	selection_manager.selection_changed.connect(_on_selection_changed)
	selection_manager.stockpile_selected.connect(_on_stockpile_selected)
	selection_manager.building_selected.connect(_on_building_selected)
	
	# Connect time update
	time_manager.minute_changed.connect(func(_m): 
		time_label.text = time_manager.get_full_date_string()
	)
	
	# Setup StockpileUI (It's a child node now)
	if has_node("StockpileUI"):
		get_node("StockpileUI").setup(map_manager)
		
	# 1b. Production UI (Keep dynamic for now, or move to scene later)
	production_ui = load("res://Scripts/UI/ProductionUI.gd").new()
	add_child(production_ui)
	production_ui.setup()
	
	# 1c. Hierarchy UI (Initialized but not added until requested)
	hierarchy_ui = load("res://Scripts/UI/HierarchyUI.tscn").instantiate()

func _setup_theme() -> void:
	if not has_node("/root/ThemeManager"): return
	var tm = get_node("/root/ThemeManager")
	
	tm.apply_panel_style(inspector_panel)
	tm.apply_panel_style(time_panel)
	tm.apply_panel_style(main_panel)
	
	time_label.add_theme_font_size_override("font_size", tm.get_font_size("size_title"))
	time_label.add_theme_color_override("font_color", tm.get_color("text_primary"))

func _setup_time_buttons() -> void:
	_add_speed_button("||", 0.0, speed_hbox)
	_add_speed_button(">", 1.0, speed_hbox)
	_add_speed_button(">>", 5.0, speed_hbox) 
	_add_speed_button(">>>", 10.0, speed_hbox)

func toggle_time_panel_lock():
	time_panel_locked = !time_panel_locked

func _input(event):
	if time_panel_locked:
		return

	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed and time_panel.get_global_rect().has_point(event.position):
				dragging = true
				drag_offset = event.position - time_panel.global_position
			else:
				dragging = false

	elif event is InputEventMouseMotion and dragging:
		time_panel.global_position = event.position - drag_offset



func _create_main_buttons() -> void:
	_add_button("Příkazy", _on_orders_clicked)
	_add_button("Stavba", _on_build_clicked)
	_add_button("Zóny", _on_zone_clicked)
	_add_button("Práce", _on_work_clicked)
	_add_button("Systém", _on_system_clicked)
	_add_button("Zrušit", _on_cancel_clicked)

func _on_hierarchy_clicked() -> void:
	_clear_sub_menu()
	if scroll_container: scroll_container.visible = false
	
	if not is_instance_valid(hierarchy_ui):
		hierarchy_ui = load("res://Scripts/UI/HierarchyUI.tscn").instantiate()
	
	# Ensure it's a child of HUD, not sub_menu
	if hierarchy_ui.get_parent() != self:
		if hierarchy_ui.get_parent():
			hierarchy_ui.get_parent().remove_child(hierarchy_ui)
		add_child(hierarchy_ui)
	
	hierarchy_ui.visible = true
	hierarchy_ui.set_anchors_preset(Control.PRESET_CENTER)
	hierarchy_ui.move_to_front()

func _on_orders_clicked() -> void:
	print("HUD: _on_orders_clicked")
	_clear_sub_menu()
	if scroll_container: scroll_container.visible = true
	
	_add_button("Kácet stromy", func(): 
		print("HUD: Kácet stromy clicked")
		zone_manager.set_mode(ZoneManager.Mode.CHOP)
	, sub_menu_container)
	_add_button("Těžit kámen", func(): 
		print("HUD: Těžit kámen clicked")
		zone_manager.set_mode(ZoneManager.Mode.MINE)
	, sub_menu_container)
	_add_button("Sklidit vše", func(): 
		print("HUD: Sklidit vše clicked")
		zone_manager.set_mode(ZoneManager.Mode.HARVEST)
	, sub_menu_container)

func _on_system_clicked() -> void:
	print("HUD: Systém clicked")
	_clear_sub_menu()
	if scroll_container: scroll_container.visible = true
	
	_add_button("Rychlé Uložení", func(): 
		save_manager.save_game("quicksave")
		_show_toast("Hra uložena")
	, sub_menu_container)
	
	_add_button("Rychlé Načtení", func(): 
		if save_manager.load_game("quicksave"):
			_show_toast("Hra načtena")
	, sub_menu_container)
	
	_add_button("Vedení kolonie", _on_hierarchy_clicked, sub_menu_container)

func _show_toast(text: String) -> void:
	# Simple toast implementation
	var label = Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 24)
	label.add_theme_color_override("font_color", Color.GREEN)
	add_child(label)
	label.set_anchors_preset(Control.PRESET_CENTER)
	
	var tween = create_tween()
	tween.tween_property(label, "position:y", label.position.y - 50, 2.0)
	tween.parallel().tween_property(label, "modulate:a", 0.0, 2.0)
	tween.tween_callback(label.queue_free)

func _on_work_clicked() -> void:
	_clear_sub_menu()
	if scroll_container: scroll_container.visible = false
	# Check if WorkTab already open
	if has_node("WorkTab"):
		get_node("WorkTab").queue_free()
		return
		
	var work_tab = load("res://Scripts/UI/WorkTab.tscn").instantiate()
	work_tab.name = "WorkTab"
	add_child(work_tab)
	
	# Center it
	work_tab.set_anchors_preset(Control.PRESET_CENTER)
	
	var pawns = get_tree().get_nodes_in_group("Pawns")
	work_tab.setup(pawns)

func _add_button(text: String, callback: Callable, parent: Control = main_button_container) -> Button:
	var btn = Button.new()
	btn.text = text
	btn.pressed.connect(callback)
	var h = 35
	if has_node("/root/ThemeManager"):
		h = get_node("/root/ThemeManager").get_layout("button_height")
	btn.custom_minimum_size = Vector2(0, h)
	btn.focus_mode = Control.FOCUS_NONE
	if has_node("/root/ThemeManager"):
		get_node("/root/ThemeManager").apply_button_style(btn)
	parent.add_child(btn)
	return btn

func _add_speed_button(text: String, speed: float, parent: Control) -> void:
	var btn = Button.new()
	btn.text = text
	btn.custom_minimum_size = Vector2(30, 30)
	btn.focus_mode = Control.FOCUS_NONE
	btn.pressed.connect(func(): time_manager.set_time_scale(speed))
	if has_node("/root/ThemeManager"):
		get_node("/root/ThemeManager").apply_button_style(btn)
	parent.add_child(btn)


func _on_build_clicked() -> void:
	print("HUD: _on_build_clicked")
	_clear_sub_menu()
	if scroll_container: scroll_container.visible = true
	
	var game_data = get_node("/root/GameData")
	var buildings = []
	for id in game_data.buildings:
		buildings.append(game_data.buildings[id])
	
	print("HUD: Found ", buildings.size(), " buildings")
		
	# Sort by name
	buildings.sort_custom(func(a, b): return a["name"] < b["name"])
	
	for def in buildings:
		var cost_str = ""
		var cost = def.get("construction", {}).get("cost", {})
		for res in cost:
			cost_str += "- " + res.capitalize() + ": " + str(cost[res]) + "\n"
			
		var tooltip = def["name"] + "\n" + def["description"] + "\n\nCena:\n" + cost_str.strip_edges()
		
		_add_icon_button(def["name"], game_data.get_icon(def["id"]), tooltip, func(): 
			construction_manager.set_build_mode(true, def["id"])
		, sub_menu_container)
		
	# Cancel Build (Blueprints)
	_add_icon_button("Zrušit stavbu", null, "Zrušit naplánovanou stavbu (Blueprints)", func():
		construction_manager.set_build_mode(false)
		construction_manager.set_cancel_mode()
	, sub_menu_container)

	# Demolish
	_add_icon_button("Bourat", null, "Odstranit existující budovy", func():
		construction_manager.set_build_mode(false)
		construction_manager.set_demolish_mode()
	, sub_menu_container)

func _add_icon_button(text: String, icon: Texture2D, tooltip: String, callback: Callable, parent: Control) -> Button:
	var btn = Button.new()
	btn.text = text
	if icon:
		btn.icon = icon
		btn.expand_icon = true
	
	btn.tooltip_text = tooltip
	btn.pressed.connect(callback)
	var h = 40
	if has_node("/root/ThemeManager"):
		h = get_node("/root/ThemeManager").get_layout("button_height") + 5
	btn.custom_minimum_size = Vector2(0, h)
	btn.focus_mode = Control.FOCUS_NONE
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	if has_node("/root/ThemeManager"):
		get_node("/root/ThemeManager").apply_button_style(btn)
	parent.add_child(btn)
	return btn

func _on_zone_clicked() -> void:
	print("HUD: Zóny clicked")
	_clear_sub_menu()
	if scroll_container: scroll_container.visible = true
	_add_button("Skladiště", func(): zone_manager.set_mode(ZoneManager.Mode.STOCKPILE), sub_menu_container)
	_add_button("Pěstební zóna", _show_crop_selection, sub_menu_container)

func _show_crop_selection() -> void:
	_clear_sub_menu()
	
	_add_button("<- Zpět", _on_zone_clicked, sub_menu_container)
	
	var crops = [
		{"id": "plant_wheat", "name": "Pšenice"},
		{"id": "plant_potato", "name": "Brambory"}
	]
	
	for crop in crops:
		_add_button(crop.name, func():
			zone_manager.selected_crop_id = crop.id
			zone_manager.set_mode(ZoneManager.Mode.GROWING)
			print("Selected crop: ", crop.id)
			_show_toast("Vybráno: " + crop.name)
		, sub_menu_container)

func _on_cancel_clicked() -> void:
	_clear_sub_menu()
	if scroll_container: scroll_container.visible = false
	construction_manager.set_build_mode(false)
	zone_manager.set_mode(ZoneManager.Mode.NONE)
	selection_manager._deselect_all()

func _clear_sub_menu() -> void:
	for child in sub_menu_container.get_children():
		if child == hierarchy_ui:
			sub_menu_container.remove_child(child)
			child.visible = false
		else:
			child.queue_free()

func _on_building_selected(grid_pos: Vector2i, building_id: String) -> void:
	if production_ui:
		production_ui.open(grid_pos, building_id)
	
	# Also show inspector for building info
	inspector_panel.show()
	_update_inspector_building(building_id)

func _update_inspector_building(id: String) -> void:
	# Basic info
	for child in inspector_content.get_children():
		child.queue_free()
		
	var game_data = get_node("/root/GameData")
	var def = game_data.buildings.get(id, {})
	
	var lbl = Label.new()
	lbl.text = def.get("name", id)
	inspector_content.add_child(lbl)
	
	var desc = Label.new()
	desc.text = def.get("description", "")
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD
	inspector_content.add_child(desc)

func _on_selection_changed(pawns: Array, object: Node) -> void:
	# Hide Production UI when selection changes (unless it's a building, which will be reopened)
	if production_ui:
		production_ui.hide()
	
	if pawns.is_empty() and object == null:
		inspector_panel.visible = false
		return

	# Clear Inspector
	for child in inspector_content.get_children():
		child.queue_free()
	
	if not pawns.is_empty():
		inspector_panel.visible = true
		
		# Title
		var title = Label.new()
		title.text = "Jednotky (" + str(pawns.size()) + ")"
		if has_node("/root/ThemeManager"):
			title.add_theme_font_size_override("font_size", get_node("/root/ThemeManager").get_font_size("size_title"))
		inspector_content.add_child(title)
		
		inspector_content.add_child(HSeparator.new())
		
		var pawn = pawns[0] # Just show first for now
		_add_label("Jméno: " + pawn.name)
		
		# State translation
		var state_str = "Idle"
		match pawn.current_state:
			Pawn.State.MOVING: state_str = "Pohyb"
			Pawn.State.WORKING: state_str = "Práce"
			Pawn.State.USER_COMMAND_MOVE: state_str = "Příkaz"
			Pawn.State.IDLE: state_str = "Nečinnost"
			
		_add_label("Stav: " + state_str)
		
		# Job
		if pawn.current_job:
			var job_def = get_node("/root/GameData").get_job_def_by_enum(pawn.current_job.type)
			var job_name = job_def.get("name", "Neznámý úkol")
			_add_label("Úkol: " + job_name)
		
		inspector_content.add_child(HSeparator.new())
		
		# Needs
		if "needs" in pawn:
			for need_name in pawn.needs:
				var need = pawn.needs[need_name]
				var val = int(need.current_value)
				_add_label(need_name + ": " + str(val) + "%")
				
		inspector_content.add_child(HSeparator.new())
		
		# Inventory
		if "inventory" in pawn:
			var inv_text = "Inventář: "
			if pawn.inventory.is_empty():
				inv_text += "Prázdný"
			else:
				for item in pawn.inventory:
					inv_text += "\n- " + item + ": " + str(pawn.inventory[item])
			_add_label(inv_text)
			
	elif object:
		inspector_panel.visible = true
		_add_label("Objekt: " + object.name)
		if "resource_type" in object:
			_add_label("Typ: " + object.resource_type)
		if "amount" in object:
			_add_label("Množství: " + str(object.amount))
			
	else:
		inspector_panel.visible = false

func _on_stockpile_selected(grid_pos: Vector2i) -> void:
	# Clear Inspector
	for child in inspector_content.get_children():
		child.queue_free()
	
	inspector_panel.visible = true
	
	var title = Label.new()
	title.text = "Skladiště (" + str(grid_pos.x) + "," + str(grid_pos.y) + ")"
	if has_node("/root/ThemeManager"):
		title.add_theme_font_size_override("font_size", get_node("/root/ThemeManager").get_font_size("size_title"))
	inspector_content.add_child(title)
	inspector_content.add_child(HSeparator.new())
	
	# Get Settings
	if not map_manager.stockpile_settings.has(grid_pos):
		# Create default if missing (shouldn't happen but safe)
		map_manager.stockpile_settings[grid_pos] = {
			"allow_all": true,
			"allowed_items": {},
			"priority": 1
		}
	
	var settings = map_manager.stockpile_settings[grid_pos]
	
	# Priority
	var prio_hbox = HBoxContainer.new()
	inspector_content.add_child(prio_hbox)
	var prio_lbl = Label.new()
	prio_lbl.text = "Priorita:"
	prio_hbox.add_child(prio_lbl)
	
	var prio_opt = OptionButton.new()
	prio_opt.add_item("Nízká (0)")
	prio_opt.add_item("Normální (1)")
	prio_opt.add_item("Vysoká (2)")
	prio_opt.selected = settings.get("priority", 1)
	prio_opt.item_selected.connect(func(idx): 
		settings["priority"] = idx
		print("Stockpile priority set to ", idx)
	)
	prio_hbox.add_child(prio_opt)
	
	inspector_content.add_child(HSeparator.new())
	
	# Filter Title
	var filter_lbl = Label.new()
	filter_lbl.text = "Povolené položky:"
	inspector_content.add_child(filter_lbl)
	
	# Allow All Checkbox
	var allow_all_check = CheckBox.new()
	allow_all_check.text = "Povolit vše"
	allow_all_check.button_pressed = settings.get("allow_all", true)
	inspector_content.add_child(allow_all_check)
	
	# Container for individual items
	var item_list_container = VBoxContainer.new()
	inspector_content.add_child(item_list_container)
	item_list_container.visible = not allow_all_check.button_pressed
	
	allow_all_check.toggled.connect(func(pressed):
		settings["allow_all"] = pressed
		item_list_container.visible = not pressed
	)
	
	# List Items
	var game_data = get_node("/root/GameData")
	var allowed_map = settings.get("allowed_items", {})
	
	# Get all items
	var items = []
	for id in game_data.items:
		items.append(game_data.items[id])
	items.sort_custom(func(a, b): return a["name"] < b["name"])
	
	for item in items:
		var id = item["id"]
		var check = CheckBox.new()
		check.text = item["name"]
		check.button_pressed = allowed_map.get(id, false)
		
		check.toggled.connect(func(pressed):
			allowed_map[id] = pressed
			settings["allowed_items"] = allowed_map
		)
		item_list_container.add_child(check)
		
	# Add a "Copy settings to all stockpiles" button
	inspector_content.add_child(HSeparator.new())
	var copy_btn = Button.new()
	copy_btn.text = "Kopírovat do všech skladů"
	copy_btn.pressed.connect(func():
		var current_settings = settings.duplicate(true)
		for key in map_manager.stockpile_settings:
			map_manager.stockpile_settings[key] = current_settings.duplicate(true)
		print("Stockpile settings copied to all.")
	)
	if has_node("/root/ThemeManager"):
		get_node("/root/ThemeManager").apply_button_style(copy_btn)
	inspector_content.add_child(copy_btn)

func _add_label(text: String) -> void:
	var lbl = Label.new()
	lbl.text = text
	if has_node("/root/ThemeManager"):
		lbl.add_theme_color_override("font_color", get_node("/root/ThemeManager").get_color("text_primary"))
	inspector_content.add_child(lbl)
