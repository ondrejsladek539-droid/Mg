extends PanelContainer

class_name StockpileUI

# UI Nodes
@onready var content_container: VBoxContainer = %ContentContainer
@onready var title_lbl: Label = %TitleLabel

var map_manager: MapManager
var game_data: Node
var update_timer: Timer

func _ready() -> void:
	_setup_theme()
	
	# Timer for updates
	update_timer = Timer.new()
	update_timer.wait_time = 0.5
	update_timer.autostart = true
	update_timer.timeout.connect(_update_counts)
	add_child(update_timer)

func setup(mm: MapManager) -> void:
	map_manager = mm
	game_data = get_node("/root/GameData")
	_update_counts()

func _setup_theme() -> void:
	if has_node("/root/ThemeManager"):
		var tm = get_node("/root/ThemeManager")
		tm.apply_panel_style(self)
		title_lbl.add_theme_font_size_override("font_size", tm.get_font_size("size_title"))

func _update_counts() -> void:
	if not map_manager: return
	
	# Calculate totals in stockpile zones
	var totals = {} # id -> amount
	
	# Optimization: Iterate resources and check if they are on a stockpile tile
	for res in map_manager.resources:
		if not is_instance_valid(res): continue
		
		var grid_pos = map_manager.world_to_grid(res.position)
		if map_manager.stockpile_tiles.has(grid_pos):
			totals[res.resource_type] = totals.get(res.resource_type, 0) + res.amount
			
	# Update UI
	if not content_container: return
	
	for child in content_container.get_children():
		child.queue_free()
		
	if totals.is_empty():
		var lbl = Label.new()
		lbl.text = "Prázdné"
		lbl.modulate = Color(0.7, 0.7, 0.7)
		content_container.add_child(lbl)
		return
		
	for id in totals:
		var count = totals[id]
		_add_entry(id, count)

func _add_entry(id: String, count: int) -> void:
	var hbox = HBoxContainer.new()
	
	# Icon
	if game_data:
		var tex = game_data.get_icon(id)
		var icon = TextureRect.new()
		icon.texture = tex
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.custom_minimum_size = Vector2(24, 24)
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		hbox.add_child(icon)
		
		# Name and Count
		var def = game_data.get_def(id)
		var name_str = def.get("name", id.capitalize())
		
		var lbl = Label.new()
		lbl.text = str(count) + "x " + name_str
		if has_node("/root/ThemeManager"):
			lbl.add_theme_color_override("font_color", get_node("/root/ThemeManager").get_color("text_primary"))
		hbox.add_child(lbl)
	
	content_container.add_child(hbox)
