extends Resource
class_name BuildingDef

@export var id: String
@export var display_name: String
@export var min_size: Vector2i = Vector2i(3, 3)

# Materials required for the basic structure (walls per tile)
@export var wall_cost_type: String = "wood"
@export var wall_cost_amount: int = 5

@export var floor_cost_type: String = "wood"
@export var floor_cost_amount: int = 2

# Procedural Rules
@export var required_objects: Array[Resource] # Array of BuildingObjectDef
@export var optional_furniture: Array[Resource] # Array of BuildingObjectDef
@export var zone_rules: Dictionary = {} # e.g. {"work": 0.4, "storage": 0.3}
