extends Node

class_name Need

var need_name: String
var current_value: float
var max_value: float
var decay_rate: float # How much it drops per second
var thresholds: Dictionary # e.g. {"low": 30, "critical": 0}

func _init(p_name: String, p_max: float, p_decay: float) -> void:
	need_name = p_name
	max_value = p_max
	current_value = p_max
	decay_rate = p_decay

func tick(delta: float) -> void:
	current_value -= decay_rate * delta
	current_value = clamp(current_value, 0, max_value)

func add(amount: float) -> void:
	current_value += amount
	current_value = clamp(current_value, 0, max_value)

func get_percentage() -> float:
	return current_value / max_value
