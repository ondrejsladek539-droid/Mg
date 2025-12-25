class_name Job

enum Type {
	NONE,
	MOVE,
	HARVEST, # Cutting trees, mining
	BUILD,   # Constructing buildings
	HAUL,    # Carrying resources to stockpile
	CRAFT,    # Making items
	EAT,      # Consuming food (Personal job)
	DEMOLISH,  # Destroying buildings
	SOW       # Planting crops
}

var type: int = Type.NONE
var target_position: Vector2
var target_grid_pos: Vector2i
var build_id: String # What to build
var related_object: Node # e.g., the Blueprint node

# Resources
var required_resources: Dictionary = {} # e.g. {"wood": 5, "stone": 2}
var delivered_resources: Dictionary = {}

func _init(t: int, pos: Vector2, grid: Vector2i, id: String = "", obj: Node = null, req_res: Dictionary = {}) -> void:
	type = t
	target_position = pos
	target_grid_pos = grid
	build_id = id
	related_object = obj
	required_resources = req_res
	
	# Initialize delivered
	for key in required_resources:
		delivered_resources[key] = 0

func is_ready_to_build() -> bool:
	for key in required_resources:
		if delivered_resources.get(key, 0) < required_resources[key]:
			return false
	return true
