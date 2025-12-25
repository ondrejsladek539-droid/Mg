extends Node

# class_name ThemeManager removed to avoid conflict with Autoload

var theme_data: Dictionary = {}
var default_font_size: int = 14

func _ready() -> void:
	_load_theme()

func _load_theme() -> void:
	var path = "res://Data/ui_theme.json"
	if not FileAccess.file_exists(path):
		printerr("ThemeManager: Theme file not found at ", path)
		return
		
	var file = FileAccess.open(path, FileAccess.READ)
	var content = file.get_as_text()
	var json = JSON.new()
	var error = json.parse(content)
	
	if error == OK:
		theme_data = json.data
		print("ThemeManager: Theme loaded successfully.")
	else:
		printerr("ThemeManager: Failed to parse theme JSON.")

func get_color(key: String, default: Color = Color.WHITE) -> Color:
	if theme_data.has("colors") and theme_data["colors"].has(key):
		return Color(theme_data["colors"][key])
	return default

func get_font_size(key: String) -> int:
	if theme_data.has("fonts") and theme_data["fonts"].has(key):
		return theme_data["fonts"][key]
	return 14

func get_layout(key: String, default: int = 0) -> int:
	if theme_data.has("layout") and theme_data["layout"].has(key):
		return theme_data["layout"][key]
	return default

func get_texture_path(key: String) -> String:
	if theme_data.has("textures") and theme_data["textures"].has(key):
		return theme_data["textures"][key]
	return ""

# --- Style Applicators ---

func apply_panel_style(panel: PanelContainer) -> void:
	# Check for texture first
	var tex_path = get_texture_path("panel_background")
	if tex_path != "" and ResourceLoader.exists(tex_path):
		print("ThemeManager: Applying texture panel style: ", tex_path)
		var style = StyleBoxTexture.new()
		style.texture = load(tex_path)
		# Set default margins for texture
		style.texture_margin_left = 5
		style.texture_margin_right = 5
		style.texture_margin_top = 5
		style.texture_margin_bottom = 5
		panel.add_theme_stylebox_override("panel", style)
	else:
		# print("ThemeManager: Applying flat panel style")
		var style = StyleBoxFlat.new()
		style.bg_color = get_color("background_panel", Color(0.1, 0.1, 0.1, 0.9))
		style.border_width_bottom = get_layout("border_width", 1)
		style.border_width_top = get_layout("border_width", 1)
		style.border_width_left = get_layout("border_width", 1)
		style.border_width_right = get_layout("border_width", 1)
		style.border_color = get_color("border", Color.GRAY)
		style.corner_radius_top_left = get_layout("panel_corner_radius", 2)
		style.corner_radius_top_right = get_layout("panel_corner_radius", 2)
		style.corner_radius_bottom_right = get_layout("panel_corner_radius", 2)
		style.corner_radius_bottom_left = get_layout("panel_corner_radius", 2)
		
		panel.add_theme_stylebox_override("panel", style)

func apply_button_style(button: Button) -> void:
	var normal = _create_button_style("button_normal", "background_button")
	var hover = _create_button_style("button_hover", "background_button_hover")
	var pressed = _create_button_style("button_pressed", "background_button_pressed")
	
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", pressed)
	button.add_theme_stylebox_override("disabled", normal) # TODO: Add disabled color
	button.add_theme_stylebox_override("focus", StyleBoxEmpty.new()) # Remove focus ring
	
	button.add_theme_color_override("font_color", get_color("text_primary"))
	button.add_theme_color_override("font_hover_color", get_color("text_primary"))
	button.add_theme_font_size_override("font_size", get_font_size("size_default"))

func _create_button_style(texture_key: String, color_key: String) -> StyleBox:
	# Try Texture
	var tex_path = get_texture_path(texture_key)
	if tex_path != "" and ResourceLoader.exists(tex_path):
		var tex_style = StyleBoxTexture.new()
		tex_style.texture = load(tex_path)
		# Assume 9-slice margins if using texture, hardcoded for now or add to layout
		tex_style.texture_margin_left = 5
		tex_style.texture_margin_right = 5
		tex_style.texture_margin_top = 5
		tex_style.texture_margin_bottom = 5
		tex_style.content_margin_left = 10
		tex_style.content_margin_right = 10
		tex_style.content_margin_top = 5
		tex_style.content_margin_bottom = 5
		return tex_style
	
	# Fallback to Flat
	var flat_style = StyleBoxFlat.new()
	flat_style.bg_color = get_color(color_key)
	flat_style.border_width_bottom = get_layout("border_width", 1)
	flat_style.border_width_top = get_layout("border_width", 1)
	flat_style.border_width_left = get_layout("border_width", 1)
	flat_style.border_width_right = get_layout("border_width", 1)
	flat_style.border_color = get_color("border")
	flat_style.corner_radius_top_left = get_layout("panel_corner_radius", 2)
	flat_style.corner_radius_top_right = get_layout("panel_corner_radius", 2)
	flat_style.corner_radius_bottom_right = get_layout("panel_corner_radius", 2)
	flat_style.corner_radius_bottom_left = get_layout("panel_corner_radius", 2)
	# Padding
	flat_style.content_margin_left = 10
	flat_style.content_margin_right = 10
	flat_style.content_margin_top = 5
	flat_style.content_margin_bottom = 5
	return flat_style
