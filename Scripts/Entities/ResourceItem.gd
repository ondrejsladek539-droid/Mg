extends Node2D

class_name ResourceItem

var resource_type: String = "wood"
var amount: int = 0
var max_stack: int = 75
var max_health: int = 50
var health: int = 50
var is_node: bool = false # Distinguish between world nodes (trees) and dropped items

# Spoilage System
var freshness: float = 1.0 # 0.0 to 1.0
var spoils: bool = false
var spoilage_rate: float = 0.01 # Freshness loss per minute at 20C

var sprite: Sprite2D
var label: Label
var time_manager: Node

func setup(type: String, amt: int) -> void:
	resource_type = type
	amount = amt
	_update_visuals()

func _ready() -> void:
	time_manager = get_tree().root.find_child("TimeManager", true, false)
	
	# Visuals will be created if setup wasn't called yet
	if not sprite:
		_create_visuals()

func _create_visuals() -> void:
	sprite = Sprite2D.new()
	# Center the sprite (texture center is 0,0)
	# Assuming textures are designed to be placed with center at (0,0)
	# If they are 32x32, this is fine.
	add_child(sprite)
	
	label = Label.new()
	label.scale = Vector2(0.5, 0.5)
	label.position = Vector2(-10, -10)
	add_child(label)
	
	_update_visuals()

func _update_visuals() -> void:
	if not sprite: return
	
	# Attempt to load from GameData
	var game_data = get_node("/root/GameData")
	var def = game_data.get_def(resource_type)
	
	if not def.is_empty():
		if def.has("stats"):
			max_stack = def["stats"].get("stack_limit", 75)
			max_health = def["stats"].get("max_health", 50)
			if health == 50: # Initialize only if default
				health = max_health
		
		# Spoilage load
		if def.has("spoilage"):
			spoils = true
			spoilage_rate = def["spoilage"].get("rate", 0.001)
	
	if not def.is_empty() and def.has("assets") and def["assets"].has("sprite"):
		var texture_path = def["assets"]["sprite"]
		var tex = game_data.get_texture(texture_path)
		if tex:
			sprite.texture = tex
			# Optional: Offset for taller textures (like trees)
			# If texture is taller than 32px, we might want to align bottom
			if tex.get_height() > 32:
				sprite.offset.y = -(tex.get_height() - 32) / 2.0
			else:
				sprite.offset = Vector2.ZERO
	else:
		# Fallback to procedural drawing if no definition or sprite found
		_draw_procedural_fallback()
	
	# Show label for loose items (stacks), hide for resource nodes (trees/rocks)
	# We determine this by type or if it has a 'harvest_resource' in stats (meaning it IS a node)
	is_node = false
	if not def.is_empty() and def.has("type") and (def["type"] == "vegetation" or def["type"] == "resource_node"):
		is_node = true
		
	if not is_node and amount > 1:
		label.visible = true
		label.text = str(amount)
	else:
		label.visible = false

func _process(delta: float) -> void:
	if is_node or not spoils: return
	
	# Get Temperature
	var temp = 20.0
	if time_manager:
		temp = time_manager.current_temperature
	
	# Temperature factor: Below 0 = Frozen (no decay), High temp = Fast decay
	var temp_factor = 1.0
	if temp < 0:
		temp_factor = 0.1 # Frozen
	elif temp < 10:
		temp_factor = 0.5 # Cold
	elif temp > 30:
		temp_factor = 2.0 # Hot
		
	# Decay (delta is in seconds, rate is per minute usually, let's say per second for simplicity here or adjust)
	# If rate is 0.001 per second
	freshness -= spoilage_rate * temp_factor * delta
	
	if freshness <= 0:
		_rot_away()

func _rot_away() -> void:
	# Convert to "Rot" or destroy
	print(resource_type, " has rotted away.")
	queue_free()

func _draw_procedural_fallback() -> void:
	var color = Color.WHITE
	var size = 16
	
	match resource_type:
		"wood": color = Color.SADDLE_BROWN
		"stone": color = Color.DARK_GRAY
		"food": color = Color.RED
		_: color = Color.MAGENTA # Error color
	
	var img = Image.create(size, size, false, Image.FORMAT_RGBA8)
	img.fill(Color(0,0,0,0))
	
	# Circle-ish
	var center = Vector2(size/2.0, size/2.0)
	var radius = size/2.0 - 1
	for x in range(size):
		for y in range(size):
			if Vector2(x, y).distance_to(center) < radius:
				img.set_pixel(x, y, color)
				
	sprite.texture = ImageTexture.create_from_image(img)

func add_amount(amt: int) -> int:
	var added = min(amt, max_stack - amount)
	amount += added
	_update_visuals()
	return added

func take_damage(dmg_amount: int) -> void:
	health -= dmg_amount
	print(resource_type, " took ", dmg_amount, " damage. Health: ", health, "/", max_health)
	
	if sprite:
		sprite.modulate = Color.RED
		var tween = create_tween()
		tween.tween_property(sprite, "modulate", Color.WHITE, 0.2)
	
	if health <= 0:
		print(resource_type, " destroyed!")
		queue_free()

func take_amount(amt: int) -> int:
	var taken = min(amt, amount)
	amount -= taken
	print("ResourceItem: Taking ", amt, " | Taken: ", taken, " | Remaining: ", amount)
	_update_visuals()
	
	if amount <= 0:
		print("ResourceItem: Depleted, queueing free.")
		queue_free()
		
	return taken
