extends PanelContainer

var grid_pos: Vector2i
var building_id: String
var bills_container: VBoxContainer
var production_manager: Node

func setup():
	production_manager = get_node("/root/ProductionManager")
	hide()
	
	# Anchors for center right placement
	set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	grow_horizontal = Control.GROW_DIRECTION_BEGIN
	offset_right = -270 # Moved left to avoid sidebar overlap (Sidebar width 250 + margin)
	offset_left = -470
	
	if has_node("/root/ThemeManager"):
		get_node("/root/ThemeManager").apply_panel_style(self)
	
	# Setup UI layout
	var vbox = VBoxContainer.new()
	add_child(vbox)
	
	var title = Label.new()
	title.text = "Production"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.mouse_filter = Control.MOUSE_FILTER_STOP
	title.gui_input.connect(_on_title_gui_input)
	if has_node("/root/ThemeManager"):
		var tm = get_node("/root/ThemeManager")
		title.add_theme_font_size_override("font_size", tm.get_font_size("size_title"))
		title.add_theme_color_override("font_color", tm.get_color("text_primary"))
	
	# Header container for Title + Lock
	var header = HBoxContainer.new()
	vbox.add_child(header)
	header.add_child(title)
	
	var lock_btn = Button.new()
	lock_btn.text = "🔓"
	lock_btn.toggle_mode = true
	lock_btn.focus_mode = Control.FOCUS_NONE
	lock_btn.toggled.connect(_on_lock_toggled.bind(lock_btn))
	if has_node("/root/ThemeManager"):
		get_node("/root/ThemeManager").apply_button_style(lock_btn)
	header.add_child(lock_btn)
	
	bills_container = VBoxContainer.new()
	vbox.add_child(bills_container)
	
	var add_btn = Button.new()
	add_btn.text = "Add Bill"
	add_btn.pressed.connect(_on_add_bill_pressed)
	if has_node("/root/ThemeManager"):
		get_node("/root/ThemeManager").apply_button_style(add_btn)
	vbox.add_child(add_btn)

func open(pos: Vector2i, id: String):
	grid_pos = pos
	building_id = id
	
	# Check if it's a valid workstation
	if not production_manager._is_workstation(id):
		return # Not a production building
		
	production_manager.register_station(pos, id) # Ensure registered
	
	_refresh_bills()
	show()

func _refresh_bills():
	# Clear existing
	for child in bills_container.get_children():
		child.queue_free()
		
	var station = production_manager.get_station(grid_pos)
	if not station: return
	
	for i in range(station.bills.size()):
		var bill = station.bills[i]
		var hbox = HBoxContainer.new()
		
		var lbl = Label.new()
		var target_str = "INF"
		if bill.target_amount != -1:
			target_str = str(bill.target_amount)
			
		lbl.text = bill.recipe_id + "\n(" + str(bill.crafted_amount) + "/" + target_str + ")"
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if has_node("/root/ThemeManager"):
			lbl.add_theme_color_override("font_color", get_node("/root/ThemeManager").get_color("text_primary"))
		hbox.add_child(lbl)
		
		var del_btn = Button.new()
		del_btn.text = "X"
		del_btn.pressed.connect(func(): 
			production_manager.remove_bill(grid_pos, i)
			_refresh_bills()
		)
		if has_node("/root/ThemeManager"):
			get_node("/root/ThemeManager").apply_button_style(del_btn)
		hbox.add_child(del_btn)
		
		bills_container.add_child(hbox)

func _on_add_bill_pressed():
	var popup = PopupMenu.new()
	# Ensure popup is visible
	popup.reset_size()
	var screen_pos = get_screen_position() + Vector2(0, size.y)
	popup.position = Vector2i(screen_pos)
	
	var game_data = get_node("/root/GameData")
	var idx = 0
	var recipe_ids = []
	
	for r_id in game_data.recipes:
		var r = game_data.recipes[r_id]
		if r.get("station") == building_id:
			# Use localized name if available, else ID
			var label = r_id
			if r.has("description"):
				label = r_id # Keep ID short for menu
				
			popup.add_item(label, idx)
			recipe_ids.append(r_id)
			idx += 1
			
	if idx == 0:
		popup.add_item("No recipes for " + building_id, 0)
		popup.set_item_disabled(0, true)
		
	popup.id_pressed.connect(func(id):
		if id < recipe_ids.size():
			var r_id = recipe_ids[id]
			# Default to Do Forever (-1)
			production_manager.add_bill(grid_pos, r_id, -1) 
			_refresh_bills()
		popup.queue_free()
	)
	popup.popup_hide.connect(func(): popup.queue_free())
	add_child(popup)
	popup.popup()

var _dragging: bool = false
var _drag_offset: Vector2 = Vector2()
var _locked: bool = false

func _on_lock_toggled(pressed: bool, btn: Button) -> void:
	_locked = pressed
	btn.text = "🔒" if _locked else "🔓"

func _on_title_gui_input(event: InputEvent) -> void:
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
