extends Node

# --- HierarchyManager (Autoload) ---
# Manages the social hierarchy: Leaders, Workers, and Departments.
# Refactored for Macro-Management (Targets, Policies, Traits)

signal hierarchy_changed
signal new_report(report_data)

enum Role {
	WORKER,
	LEADER
}

enum Department {
	NONE,
	FARMING,   # Food, Animals
	CRAFTING,  # Workshop, Production
	SECURITY,  # Defense, Guarding
	LOGISTICS, # Hauling, Trade
	FAITH      # Morale, Temple
}

# Data Storage
var leaders: Array = [] # Array of Pawn nodes who are leaders
var workers: Array = [] # Array of Pawn nodes who are workers
var departments: Dictionary = {} 

func _ready() -> void:
	# Initialize departments with extended data
	for dep in Department.values():
		var schedule = []
		# Default Schedule:
		# 00-06: Sleep (0)
		# 06-12: Work (1)
		# 12-13: Leisure (2)
		# 13-18: Work (1)
		# 18-24: Sleep (0)
		for h in range(24):
			if h >= 6 and h < 12:
				schedule.append(1) # WORK
			elif h == 12:
				schedule.append(2) # LEISURE
			elif h >= 13 and h < 18:
				schedule.append(1) # WORK
			else:
				schedule.append(0) # SLEEP
				
		departments[dep] = {
			"leader": null,
			"workers": [],
			"target_workers": 0,
			"active_policy": "standard",
			"schedule": schedule,
			"stats": {
				"efficiency": 1.0,
				"mood_modifier": 0.0,
				"accident_chance": 0.0,
				"fatigue_rate": 1.0,
				"resource_consumption": 1.0
			}
		}
	
	# Start auto-assignment timer
	var timer = Timer.new()
	timer.wait_time = 5.0 # Check every 5 seconds
	timer.autostart = true
	timer.timeout.connect(auto_assign_workers)
	add_child(timer)
	
	# Start consequences timer
	var cons_timer = Timer.new()
	cons_timer.wait_time = 2.0 # Check every 2 seconds
	cons_timer.autostart = true
	cons_timer.timeout.connect(_check_consequences)
	add_child(cons_timer)

const STRIKE_THRESHOLD = 20.0 # Morale below this counts as unhappy
const ACCIDENT_SCALING = 0.005 # Scaling for accident chance per tick

func _check_consequences() -> void:
	for dep in departments:
		if dep == Department.NONE: continue
		var info = departments[dep]
		var stats = info["stats"]
		var dep_workers = info["workers"]
		
		if dep_workers.is_empty(): 
			if info.get("is_striking", false): _end_strike(dep)
			continue
		
		# 1. Apply Mood Modifier (Passive)
		# Assume mood_modifier is "Morale change per game-hour" approx.
		# For gameplay feel, let's make it impactful.
		var mood_change = stats["mood_modifier"] * 0.1 # Per 2 seconds
		
		var unhappy_count = 0
		
		for pawn in dep_workers:
			if not is_instance_valid(pawn): continue
			
			# Apply mood change
			if "morale" in pawn:
				pawn.morale = clamp(pawn.morale + mood_change, 0.0, 100.0)
				
				# Check for unhappiness
				if pawn.morale < STRIKE_THRESHOLD:
					unhappy_count += 1
				
		# 2. Strike Logic
		var unhappy_ratio = float(unhappy_count) / dep_workers.size()
		if unhappy_ratio > 0.4: # > 40% workers unhappy
			if not info.get("is_striking", false):
				_trigger_strike(dep)
		else:
			if info.get("is_striking", false):
				_end_strike(dep)
				
		# 3. Accident Logic
		# active_policy might increase accident_chance (e.g. 0.05 for 5%)
		var acc_chance = stats.get("accident_chance", 0.0)
		if acc_chance > 0 and not info.get("is_striking", false):
			if randf() < (acc_chance * ACCIDENT_SCALING):
				_trigger_accident(dep)

func _trigger_strike(dep: int) -> void:
	var info = departments[dep]
	info["is_striking"] = true
	
	# Apply effect: Efficiency -> 0
	_recalculate_department_stats(dep)
	
	# Visual/Notification
	var dep_name = get_department_name(dep)
	var report_desc = "Pracovníci v oddělení %s vstoupili do STÁVKY! Důvod: Nízká morálka. Produkce zastavena." % dep_name
	
	# Find a representative to file the report
	var rep = info["workers"][0] if not info["workers"].is_empty() else null
	if rep:
		_escalate_to_player(rep, "STÁVKA", report_desc)

func _end_strike(dep: int) -> void:
	var info = departments[dep]
	info["is_striking"] = false
	_recalculate_department_stats(dep)
	
	var dep_name = get_department_name(dep)
	# Find a representative
	var rep = info["workers"][0] if not info["workers"].is_empty() else null
	if rep:
		_escalate_to_player(rep, "KONEC STÁVKY", "Pracovníci v oddělení %s se vrátili do práce." % dep_name)

func _trigger_accident(dep: int) -> void:
	var info = departments[dep]
	var dept_workers = info["workers"]
	if dept_workers.is_empty(): return
	
	var victim = dept_workers.pick_random()
	if is_instance_valid(victim):
		if "is_injured" in victim:
			victim.is_injured = true
			victim.morale -= 20.0
			
			var dep_name = get_department_name(dep)
			_escalate_to_player(victim, "PRACOVNÍ ÚRAZ", "Dělník %s se zranil při práci v oddělení %s! (Vysoké riziko)" % [victim.name, dep_name])

func register_pawn(pawn: Pawn) -> void:
	if pawn.role == Role.LEADER:
		if not leaders.has(pawn):
			leaders.append(pawn)
	else:
		if not workers.has(pawn):
			workers.append(pawn)
	
	_update_department_cache(pawn)
	emit_signal("hierarchy_changed")

func assign_leader(pawn: Pawn, department: int) -> void:
	if pawn.role != Role.LEADER:
		printerr("HierarchyManager: Cannot assign non-leader to lead department.")
		return
		
	# Remove from old department if any
	if pawn.department != Department.NONE:
		if departments[pawn.department]["leader"] == pawn:
			departments[pawn.department]["leader"] = null
			_recalculate_department_stats(pawn.department)
			
	pawn.department = department
	departments[department]["leader"] = pawn
	
	_recalculate_department_stats(department)
	emit_signal("hierarchy_changed")

func set_department_target(dep: int, count: int) -> void:
	if dep == Department.NONE: return
	departments[dep]["target_workers"] = max(0, count)
	auto_assign_workers() # Trigger immediately
	emit_signal("hierarchy_changed")

func set_department_policy(dep: int, policy_id: String) -> void:
	if dep == Department.NONE: return
	departments[dep]["active_policy"] = policy_id
	_recalculate_department_stats(dep)
	emit_signal("hierarchy_changed")

func set_department_schedule_hour(dep: int, hour: int, type: int, emit_update: bool = true) -> void:
	if dep == Department.NONE: return
	if hour < 0 or hour >= 24: return
	
	departments[dep]["schedule"][hour] = type
	if emit_update:
		emit_signal("hierarchy_changed")

func get_department_schedule(dep: int, hour: int) -> int:
	if dep == Department.NONE: return 1 # Default to WORK for unassigned? Or 2 Leisure? Let's say WORK
	if hour < 0 or hour >= 24: return 1
	var info = departments.get(dep)
	if info and info.has("schedule"):
		return info["schedule"][hour]
	return 1

func get_department_stats(dep: int) -> Dictionary:
	if dep == Department.NONE: return {}
	var info = departments.get(dep)
	if info and info.has("stats"):
		return info["stats"]
	return {}

func auto_assign_workers() -> void:
	# 1. Release workers from over-staffed departments
	for dep in departments:
		if dep == Department.NONE: continue
		var info = departments[dep]
		while info["workers"].size() > info["target_workers"]:
			var worker_to_fire = _find_worst_worker(dep)
			if worker_to_fire:
				_set_worker_department(worker_to_fire, Department.NONE)
			else:
				break
	
	# 2. Assign workers to under-staffed departments
	# Sort departments by priority? For now, simple iteration
	for dep in departments:
		if dep == Department.NONE: continue
		var info = departments[dep]
		while info["workers"].size() < info["target_workers"]:
			var best_candidate = _find_best_unemployed_worker(dep)
			if best_candidate:
				_set_worker_department(best_candidate, dep)
			else:
				break # No more candidates
	
	emit_signal("hierarchy_changed")

func _set_worker_department(pawn: Node, dep: int) -> void:
	pawn.department = dep
	
	# Assign leader reference
	if dep != Department.NONE and departments[dep]["leader"]:
		pawn.assigned_leader = departments[dep]["leader"]
	else:
		pawn.assigned_leader = null
		
	_update_department_cache(pawn)
	pawn.set_department(dep) # Notify pawn to update priorities

func _find_best_unemployed_worker(target_dep: int) -> Node:
	var best_pawn = null
	var best_score = -1.0
	
	for pawn in departments[Department.NONE]["workers"]:
		var score = _evaluate_pawn_for_department(pawn, target_dep)
		if score > best_score:
			best_score = score
			best_pawn = pawn
			
	return best_pawn

func _find_worst_worker(dep: int) -> Node:
	var worst_pawn = null
	var worst_score = 9999.0
	
	for pawn in departments[dep]["workers"]:
		var score = _evaluate_pawn_for_department(pawn, dep)
		if score < worst_score:
			worst_score = score
			worst_pawn = pawn
			
	return worst_pawn

func _evaluate_pawn_for_department(pawn: Node, dep: int) -> float:
	# Evaluate based on skills
	var skill_name = "general"
	match dep:
		Department.FARMING: skill_name = "farming"
		Department.CRAFTING: skill_name = "crafting"
		Department.SECURITY: skill_name = "combat"
		Department.FAITH: skill_name = "social"
		Department.LOGISTICS: skill_name = "crafting" # or athletics if exists
	
	var score = pawn.skills.get(skill_name, 1) + randf() # Add randomness to break ties
	return score

func _recalculate_department_stats(dep: int) -> void:
	if dep == Department.NONE: return
	
	var stats = {
		"efficiency": 1.0,
		"mood_modifier": 0.0,
		"accident_chance": 0.0,
		"fatigue_rate": 1.0,
		"resource_consumption": 1.0
	}
	
	var game_data = get_node("/root/GameData")
	
	# 1. Apply Leader Traits
	var leader = departments[dep]["leader"]
	if leader:
		for trait_id in leader.traits:
			var t_def = game_data.traits.get(trait_id, {})
			if t_def.has("effects"):
				var eff = t_def["effects"]
				stats["efficiency"] *= eff.get("department_efficiency", 1.0)
				stats["mood_modifier"] += eff.get("department_mood_loss", 0.0)
				
	# 2. Apply Policy
	var policy_id = departments[dep]["active_policy"]
	var p_def = game_data.policies.get(policy_id, {})
	if p_def.has("effects"):
		var eff = p_def["effects"]
		stats["efficiency"] *= eff.get("efficiency", 1.0)
		stats["mood_modifier"] += eff.get("mood_cost", 0.0) 
		stats["accident_chance"] += eff.get("accident_chance", 0.0)
		stats["fatigue_rate"] *= eff.get("fatigue_rate", 1.0)
		stats["resource_consumption"] *= eff.get("resource_consumption", 1.0)

	# 3. Apply Global Events
	if has_node("/root/EventManager"):
		var event_effects = get_node("/root/EventManager").get_active_effects()
		if not event_effects.is_empty():
			stats["efficiency"] *= event_effects.get("global_efficiency", 1.0)
			stats["mood_modifier"] += event_effects.get("global_mood_modifier", 0.0)
			stats["accident_chance"] += event_effects.get("global_accident_chance", 0.0)
			stats["fatigue_rate"] *= event_effects.get("global_fatigue_rate", 1.0)

	departments[dep]["stats"] = stats
	print("HierarchyManager: Dept ", get_department_name(dep), " stats updated: ", stats)

func recalculate_all_department_stats() -> void:
	for dep in departments:
		if dep != Department.NONE:
			_recalculate_department_stats(dep)

func _update_department_cache(pawn: Node) -> void:
	# Remove from all lists first
	for dep in departments:
		if departments[dep]["workers"].has(pawn):
			departments[dep]["workers"].erase(pawn)
			
	if pawn.role == Role.WORKER:
		# Use pawn.department directly
		if departments.has(pawn.department):
			departments[pawn.department]["workers"].append(pawn)

func get_department_name(dep: int) -> String:
	match dep:
		Department.NONE: return "Nezařazeno"
		Department.FARMING: return "Zemědělství"
		Department.CRAFTING: return "Výroba"
		Department.SECURITY: return "Obrana"
		Department.LOGISTICS: return "Obchod & Sklad"
		Department.FAITH: return "Duchovenstvo"
	return "Unknown"

# --- Escalation System ---

func file_report(worker: Pawn, type: String, description: String) -> void:
	# Worker -> Leader
	if worker.assigned_leader:
		worker.assigned_leader.receive_report(worker, type, description)
	else:
		_escalate_to_player(worker, type, description + " (Bez přímého nadřízeného)")

func _escalate_to_player(source: Node, type: String, description: String) -> void:
	var source_name = source.name
	var p_name = source.get("pawn_name")
	if p_name != null and str(p_name) != "":
		source_name = str(p_name)
		
	var data = {
		"source": source_name,
		"type": type,
		"description": description,
		"timestamp": Time.get_ticks_msec()
	}
	emit_signal("new_report", data)
