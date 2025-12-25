extends Node2D

class_name SelectionManager

signal selection_changed(pawns, object)
signal stockpile_selected(grid_pos)
signal building_selected(grid_pos, building_id)

var is_dragging: bool = false
var drag_start: Vector2
var drag_end: Vector2
var selected_pawns: Array[Pawn] = []
var selected_object: Node = null # Building or Resource

# Visuals
var selection_rect_color: Color = Color(0.8, 0.8, 0.8, 0.2)
var selection_border_color: Color = Color(0.8, 0.8, 0.8, 0.8)

var construction_manager: ConstructionManager
var zone_manager: ZoneManager

func setup(cm: ConstructionManager, zm: ZoneManager) -> void:
	construction_manager = cm
	zone_manager = zm

func _unhandled_input(event: InputEvent) -> void:
	# If we are in build mode, don't do anything (handled by ConstructionManager)
	if construction_manager and construction_manager.current_mode != ConstructionManager.Mode.NONE:
		return
		
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				# Start Drag
				is_dragging = true
				drag_start = get_global_mouse_position()
				drag_end = drag_start
			else:
				# End Drag
				if is_dragging:
					is_dragging = false
					drag_end = get_global_mouse_position()
					_select_units_in_rect()
					queue_redraw()
					
		elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			var mouse_pos = get_global_mouse_position()
			if _try_open_context_menu(mouse_pos):
				return
				
			# Move Command
			if not selected_pawns.is_empty():
				_issue_move_command(mouse_pos)
				
	elif event is InputEventMouseMotion:
		if is_dragging:
			drag_end = get_global_mouse_position()
			queue_redraw()

func _draw() -> void:
	if is_dragging:
		var rect = Rect2(drag_start, drag_end - drag_start)
		draw_rect(rect, selection_rect_color, true)
		draw_rect(rect, selection_border_color, false, 2.0)

func _select_units_in_rect() -> void:
	# Deselect current
	_deselect_all()
	
	var rect = Rect2(drag_start, drag_end - drag_start).abs()
	var is_click = rect.size.length() < 10
	
	# If rect is very small, treat as point click
	if is_click:
		rect = Rect2(drag_start - Vector2(16, 16), Vector2(32, 32))
	
	var all_pawns = get_tree().get_nodes_in_group("Pawns")
	for node in all_pawns:
		if node is Pawn:
			if rect.has_point(node.global_position):
				node.set_selected(true)
				selected_pawns.append(node)
	
	# If no pawns selected and it was a click, try to select an object
	if selected_pawns.is_empty() and is_click:
		_try_select_object(drag_start)
	
	print("Selected ", selected_pawns.size(), " pawns. Object: ", selected_object)
	
	# Only emit regular selection if we didn't select a stockpile (handled inside _try_select_object)
	# But wait, _try_select_object sets selected_object.
	# If selected_object is null, we might have selected a stockpile.
	
	emit_signal("selection_changed", selected_pawns, selected_object)

func _try_select_object(world_pos: Vector2) -> void:
	if not construction_manager or not construction_manager.map_manager:
		return
		
	var mm = construction_manager.map_manager
	
	# 1. Check Resources
	var closest_res = null
	var min_dist = 24.0 # Click radius
	
	for res in mm.resources:
		if not is_instance_valid(res): continue
		var dist = res.position.distance_to(world_pos)
		if dist < min_dist:
			min_dist = dist
			closest_res = res
			
	if closest_res:
		selected_object = closest_res
		return
		
	# 1.5 Check Buildings / Stations
	var grid_pos = mm.world_to_grid(world_pos)
	var pm = get_node_or_null("/root/ProductionManager")
	if pm:
		var station = pm.get_station(grid_pos)
		if station:
			emit_signal("building_selected", grid_pos, station.building_id)
			print("Selected Station: ", station.building_id)
			return
			
	# 2. Check Stockpile
	if mm.stockpile_tiles.has(grid_pos):
		# It's a stockpile!
		# We don't set selected_object (it's for Nodes), but we emit a special signal
		emit_signal("stockpile_selected", grid_pos)
		print("Selected Stockpile at ", grid_pos)
		return

func _deselect_all() -> void:
	for pawn in selected_pawns:
		if is_instance_valid(pawn):
			pawn.set_selected(false)
	selected_pawns.clear()
	selected_object = null
	emit_signal("selection_changed", [], null)
	# Also clear building/stockpile UI if any
	# This is handled by UI listening to selection_changed usually

func _issue_move_command(target_pos: Vector2) -> void:
	print("Commanding ", selected_pawns.size(), " pawns to move to ", target_pos)
	
	# Spiral formation to prevent stacking
	var spacing = 32.0 
	
	for i in range(selected_pawns.size()):
		var pawn = selected_pawns[i]
		if not is_instance_valid(pawn): continue
		
		var offset = Vector2.ZERO
		if i > 0:
			# Golden angle spiral
			var angle = i * 2.39996 # ~137.5 degrees in radians
			var radius = spacing * sqrt(i)
			offset = Vector2(cos(angle), sin(angle)) * radius
			
		pawn.command_move_to(target_pos + offset)

func _try_open_context_menu(pos: Vector2) -> bool:
	if not construction_manager or not construction_manager.map_manager:
		return false
		
	var mm = construction_manager.map_manager
	
	# Iterate resources
	for res in mm.resources:
		if not is_instance_valid(res): continue
		
		# Only interact with nodes (vegetation), not dropped items
		var is_node = false
		if "is_node" in res: is_node = res.is_node
		if not is_node: continue
		
		if res.position.distance_to(pos) < 24.0: 
			_show_context_menu(res, pos)
			return true
			 
	return false

func _show_context_menu(res: Node, _world_pos: Vector2) -> void:
	var popup = PopupMenu.new()
	# Position needs to be screen relative
	var screen_pos = get_viewport().get_mouse_position()
	popup.position = Vector2i(screen_pos)
	
	var type = res.resource_type
	if "tree" in type:
		popup.add_item("Kácet", 0)
	elif "rock" in type or "stone" in type:
		popup.add_item("Těžit", 1)
	elif "bush" in type or "berries" in type or "herb" in type:
		popup.add_item("Sbírat", 2)
	else:
		popup.add_item("Harvest", 99)
		
	popup.id_pressed.connect(_on_context_menu_action.bind(popup, _world_pos))
	popup.popup_hide.connect(popup.queue_free)
	
	add_child(popup)
	popup.popup()

func _on_context_menu_action(_id: int, popup: PopupMenu, world_pos: Vector2) -> void:
	var grid_pos = construction_manager.map_manager.world_to_grid(world_pos)
	if zone_manager:
		zone_manager.mark_harvest(grid_pos)
	popup.queue_free()
