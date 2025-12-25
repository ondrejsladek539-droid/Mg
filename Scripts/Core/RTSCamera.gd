extends Camera2D

# --- RTS Camera Controller ---
# Handles zooming, panning, and dragging logic.

const MIN_ZOOM: float = 0.5
const MAX_ZOOM: float = 3.0
const ZOOM_SPEED: float = 0.1
const PAN_SPEED: float = 500.0

var _target_zoom: Vector2 = Vector2.ONE

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	# Enable smoothing for better feel
	position_smoothing_enabled = true
	position_smoothing_speed = 10.0
	
func _process(delta: float) -> void:
	_handle_keyboard_pan(delta)
	
	# Smooth zoom interpolation
	# Use exponential decay for frame-rate independence and stability (prevents overshoot to 0)
	var weight = 1.0 - exp(-10.0 * delta)
	zoom = zoom.lerp(_target_zoom, weight)
	
	# Safety clamp to prevent zero zoom (determinant error)
	zoom.x = max(zoom.x, 0.1)
	zoom.y = max(zoom.y, 0.1)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.is_pressed():
			if event.button_index == MOUSE_BUTTON_WHEEL_UP:
				_zoom_in()
			elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				_zoom_out()

func _handle_keyboard_pan(delta: float) -> void:
	var move_vec: Vector2 = Vector2.ZERO
	
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		move_vec.y -= 1
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		move_vec.y += 1
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		move_vec.x -= 1
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		move_vec.x += 1
		
	# Normalize to prevent faster diagonal movement
	move_vec = move_vec.normalized()
	position += move_vec * PAN_SPEED * (1.0 / zoom.x) * delta

func _zoom_in() -> void:
	_target_zoom.x = min(_target_zoom.x + ZOOM_SPEED, MAX_ZOOM)
	_target_zoom.y = min(_target_zoom.y + ZOOM_SPEED, MAX_ZOOM)

func _zoom_out() -> void:
	_target_zoom.x = max(_target_zoom.x - ZOOM_SPEED, MIN_ZOOM)
	_target_zoom.y = max(_target_zoom.y - ZOOM_SPEED, MIN_ZOOM)
