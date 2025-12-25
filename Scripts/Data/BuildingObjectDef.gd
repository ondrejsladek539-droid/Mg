extends Resource
class_name BuildingObjectDef

@export var id: String
@export var display_name: String
@export var size: Vector2i = Vector2i(1, 1)

# Type: "WORK", "FURNITURE", "DECOR"
@export var type: String = "FURNITURE"

# Costs
@export var cost_type: String = "wood"
@export var cost_amount: int = 10

# Logic
@export var work_type: String = "" # e.g. "cooking", "blacksmithing"
@export var clearance_needed: Array[Vector2i] = [] # Relative positions that must be empty
