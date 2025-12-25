extends Node2D

class_name Blueprint

var grid_pos: Vector2i
var build_id: String

func _ready() -> void:
	add_to_group("blueprints")

func setup(pos: Vector2i, id: String) -> void:
	grid_pos = pos
	build_id = id
	
	# Create visual representation (Ghost)
	var sprite = Sprite2D.new()
	var img = Image.create(32, 32, false, Image.FORMAT_RGBA8)
	
	# Draw semi-transparent box
	var color = Color(0, 1, 1, 0.5) # Cyan (Default/Wall)
	
	if build_id == "floor_wood": # Floor
		color = Color(0.6, 0.4, 0.2, 0.5) # Brownish
	elif build_id == "door_wood": # Door
		color = Color(0.8, 0.5, 0.1, 0.5) # Orange/Wood
	
	img.fill(color)
	
	# Border
	for x in range(32):
		img.set_pixel(x, 0, Color.WHITE)
		img.set_pixel(x, 31, Color.WHITE)
	for y in range(32):
		img.set_pixel(0, y, Color.WHITE)
		img.set_pixel(31, y, Color.WHITE)
		
	sprite.texture = ImageTexture.create_from_image(img)
	sprite.centered = true # Center on the node's position
	add_child(sprite)
