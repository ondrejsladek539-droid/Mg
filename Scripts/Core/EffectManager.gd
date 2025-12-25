extends Node

class_name EffectManager

# --- EffectManager ---
# Static helper to interpret and execute effects defined in JSON.

static func apply_effects(target: Node, effects: Array) -> void:
	for effect in effects:
		apply_single_effect(target, effect)

static func apply_single_effect(target: Node, effect: Dictionary) -> void:
	var code = effect.get("code", "")
	var value = effect.get("value", 0)
	
	match code:
		"heal_hp":
			if "health" in target:
				target.health += value
				print("Effect: Healed ", target.name, " for ", value, " HP.")
			else:
				print("Effect: Target ", target.name, " has no health property.")
				
		"restore_energy":
			# Assuming target is a Pawn with 'needs' system
			if target.get("needs") and target.needs.has("Energy"):
				target.needs["Energy"].add(float(value))
				print("Effect: Restored ", value, " Energy to ", target.name)
				
		"restore_food":
			if target.get("needs") and target.needs.has("Food"):
				target.needs["Food"].add(float(value))
				print("Effect: Fed ", target.name, " for ", value)
				
		"add_speed":
			if "move_speed" in target:
				target.move_speed += value
				print("Effect: Increased speed of ", target.name, " by ", value)
				
		_:
			print("EffectManager: Unknown effect code: ", code)
