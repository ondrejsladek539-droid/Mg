extends CharacterBody2D

class_name Pawn

enum SocialClass {
	SERF,
	CRAFTSMAN,
	NOBLE
}

enum State {
	IDLE,
	MOVING,
	WORKING,
	USER_COMMAND_MOVE
}

enum JobSubState {
	NONE,
	FETCHING_RESOURCE,
	DELIVERING_RESOURCE,
	BUILDING,
	HARVESTING,
	HAULING,
	SLEEPING,
	EATING,
	DEMOLISHING,
	CRAFTING,
	SOWING
}

# Properties
var pawn_id: String = "serf"
var pawn_name: String = "" # Display name (e.g. "Aleš")
var social_class: int = SocialClass.SERF

# Stats & RPG Elements
var traits: Array = [] # Array of trait IDs
var skills: Dictionary = {} # Skill ID -> Level (int)
var morale: float = 100.0 # 0 to 100
var is_striking: bool = false
var is_injured: bool = false

# Hierarchy Properties
var role: int = 0 # HierarchyManager.Role.WORKER
var department: int = 0 # HierarchyManager.Department.NONE
var assigned_leader: Node = null # Pawn
var assigned_workers: Array = [] # Array of Pawns (if Leader)

var move_speed: float = 100.0
var path: Array[Vector2] = []
var map_manager: MapManager
var time_manager: TimeManager
var current_job: Job = null
var current_state: int = State.IDLE
var current_sub_state: int = JobSubState.NONE
var work_timer: float = 0.0
var is_selected: bool = false
var stuck_timer: float = 0.0
var last_stuck_pos: Vector2 = Vector2.ZERO

# Work Priorities (Job.Type -> Priority Int 0-5)
# 0 = Disabled, 1 = Highest, 5 = Lowest
var work_priorities: Dictionary = {}

# Needs
var needs: Dictionary = {} # String -> Need

var inventory: Dictionary = {} # e.g., {"wood": 10}
var carry_capacity: float = 50.0
var max_health: float = 100.0
var health: float = 100.0
var target_resource: Node = null

# Visuals
var sprite: Sprite2D
var held_item_sprite: Sprite2D
var label: Label
var needs_container: VBoxContainer
var nav_agent: NavigationAgent2D
var hierarchy_manager: Node

func _ready() -> void:
	_setup_nav_agent()
	_load_stats()
	_generate_skills_and_traits()
	
	# Auto-register with Hierarchy (Assuming HierarchyManager is Autoload)
	hierarchy_manager = get_node_or_null("/root/HierarchyManager")
	if hierarchy_manager:
		hierarchy_manager.register_pawn(self)
		
	_setup_priorities()
	_setup_needs()
	_setup_visuals()
	
	# Loop to check for jobs periodically
	var timer = Timer.new()
	timer.wait_time = 1.0
	timer.autostart = true
	timer.timeout.connect(_think_and_decide)
	add_child(timer)

func _setup_nav_agent() -> void:
	# nav_agent = NavigationAgent2D.new()
	# ... (Disabled due to reliability issues without full NavServer setup)
	pass

func _on_velocity_computed(_safe_velocity: Vector2) -> void:
	# velocity = safe_velocity
	# move_and_slide()
	pass

func _generate_skills_and_traits() -> void:
	# Temporary random generation until we have a proper character creator
	skills = {
		"farming": randi_range(1, 10),
		"crafting": randi_range(1, 10),
		"combat": randi_range(1, 10),
		"intellectual": randi_range(1, 10),
		"social": randi_range(1, 10)
	}
	
	# Random trait (10% chance)
	if randf() < 0.1:
		var game_data = get_node("/root/GameData")
		var available = game_data.traits.keys()
		if not available.is_empty():
			var t = available.pick_random()
			traits.append(t)
			print(name, " has trait: ", t)

func _register_hierarchy() -> void:
	if has_node("/root/HierarchyManager"):
		get_node("/root/HierarchyManager").register_pawn(self)

func set_role(new_role: int) -> void:
	role = new_role
	if role == 0: # Worker
		assigned_workers.clear()
	else:
		assigned_leader = null
	
	if has_node("/root/HierarchyManager"):
		get_node("/root/HierarchyManager").register_pawn(self)

func set_department(new_dep: int) -> void:
	department = new_dep
	_update_priorities_based_on_department()
	
	if has_node("/root/HierarchyManager"):
		if role == 1: # Leader
			get_node("/root/HierarchyManager").assign_leader(self, department)

func _update_priorities_based_on_department() -> void:
	# Reset base priorities
	_setup_priorities()
	
	if department == 0: return # NONE
	
	# Reset all to 0 (Disabled) or 5 (Low) first?
	# Let's just boost specific ones and disable unrelated ones
	
	# Disable all main jobs first
	work_priorities[Job.Type.BUILD] = 0
	work_priorities[Job.Type.HARVEST] = 0
	work_priorities[Job.Type.CRAFT] = 0
	# Haul is always useful? Maybe
	
	# 1 = Highest, 5 = Lowest
	match department:
		1: # FARMING
			work_priorities[Job.Type.HARVEST] = 1
			work_priorities[Job.Type.SOW] = 1
			work_priorities[Job.Type.HAUL] = 3
		2: # CRAFTING
			work_priorities[Job.Type.CRAFT] = 1
			work_priorities[Job.Type.BUILD] = 2 # Crafters often build too
			work_priorities[Job.Type.HAUL] = 3
		3: # SECURITY
			# Future: Patrol job
			pass
		4: # LOGISTICS
			work_priorities[Job.Type.HAUL] = 1
		5: # FAITH
			pass

# --- Escalation / Reporting ---
func report_issue(type: String, description: String) -> void:
	if hierarchy_manager:
		hierarchy_manager.file_report(self, type, description)

func receive_report(worker: Node, type: String, description: String) -> void:
	# Leader Logic: Decide whether to escalate
	# Simple logic for now: 50% chance to solve it (ignore), 50% to escalate
	if randf() > 0.5:
		print(name, " (Leader) solved issue from ", worker.name, ": ", type)
	else:
		print(name, " (Leader) escalating issue from ", worker.name)
		if hierarchy_manager:
			hierarchy_manager._escalate_to_player(worker, type, description + " (Přeposláno od " + name + ")")

var action_bubble: Label

func _draw() -> void:
	if is_selected:
		# Draw Selection Circle
		draw_circle(Vector2.ZERO, 12, Color(1, 1, 1, 0.2))
		draw_arc(Vector2.ZERO, 12, 0, TAU, 32, Color.WHITE, 1.0)
		
		# Draw Path Line
		if not path.is_empty():
			var local_points: PackedVector2Array = []
			local_points.append(Vector2.ZERO) # Start from current pos
			for point in path:
				local_points.append(to_local(point))
			
			draw_polyline(local_points, Color(1, 1, 1, 0.5), 2.0)
			# Draw final target X
			var end = local_points[local_points.size()-1]
			draw_line(end - Vector2(4, 4), end + Vector2(4, 4), Color.RED, 2.0)
			draw_line(end - Vector2(-4, 4), end + Vector2(-4, 4), Color.RED, 2.0)

func setup(mgr: MapManager, start_pos: Vector2) -> void:
	map_manager = mgr
	# Find TimeManager
	time_manager = get_tree().root.find_child("TimeManager", true, false)
	position = start_pos

func set_selected(new_selected: bool) -> void:
	is_selected = new_selected
	queue_redraw()
	if not is_selected:
		needs_container.visible = false
	else:
		needs_container.visible = true

func command_move_to(target_pos: Vector2) -> void:
	if current_job:
		JobManager.return_job(current_job)
		current_job = null
	
	current_sub_state = JobSubState.NONE
	label.text = "Moving (Cmd)"
	_move_to_world(target_pos)
	current_state = State.USER_COMMAND_MOVE

func _load_stats() -> void:
	var game_data = get_node("/root/GameData")
	var def = game_data.pawns.get(pawn_id)
	
	if def:
		var stats = def.get("stats", {})
		move_speed = stats.get("move_speed", 100.0)
		carry_capacity = stats.get("carry_capacity", 50.0)
		max_health = stats.get("max_health", 100.0)
		health = max_health
		
		if def.has("social_class"):
			match def["social_class"]:
				"noble": social_class = SocialClass.NOBLE
				"craftsman": social_class = SocialClass.CRAFTSMAN
				_: social_class = SocialClass.SERF
				
		print("Pawn loaded stats: Speed=", move_speed, " Cap=", carry_capacity, " Health=", max_health)
	else:
		print("Pawn: No definition found for ", pawn_id)

func _setup_priorities() -> void:
	# Default all to 3 (Normal)
	work_priorities[Job.Type.BUILD] = 3
	work_priorities[Job.Type.HARVEST] = 3
	work_priorities[Job.Type.HAUL] = 3
	work_priorities[Job.Type.CRAFT] = 3
	work_priorities[Job.Type.DEMOLISH] = 3
	work_priorities[Job.Type.SOW] = 3
	work_priorities[Job.Type.EAT] = 1 # High priority but handled specially
	
	# Class restrictions
	if social_class == SocialClass.NOBLE:
		work_priorities[Job.Type.HAUL] = 0 # Disabled
		work_priorities[Job.Type.HARVEST] = 0
		work_priorities[Job.Type.BUILD] = 0
		work_priorities[Job.Type.DEMOLISH] = 0
		work_priorities[Job.Type.SOW] = 0
		# Noble only fights or does intellectual work (future)

func _setup_needs() -> void:
	var game_data = get_node("/root/GameData")
	var def = game_data.pawns.get(pawn_id)
	
	var food_decay = 0.28
	var energy_decay = 0.14
	
	if def and def.has("needs"):
		food_decay = def["needs"].get("food_decay", 0.28)
		energy_decay = def["needs"].get("sleep_decay", 0.14)
	
	needs["Food"] = Need.new("Food", 100.0, food_decay) 
	needs["Energy"] = Need.new("Energy", 100.0, energy_decay)

func _setup_visuals() -> void:
	sprite = Sprite2D.new()
	var img = Image.create(24, 24, false, Image.FORMAT_RGBA8)
	img.fill(Color.BISQUE)
	img.set_pixel(8, 8, Color.BLACK)
	img.set_pixel(16, 8, Color.BLACK)
	sprite.texture = ImageTexture.create_from_image(img)
	add_child(sprite)
	
	# Held Item Visual
	held_item_sprite = Sprite2D.new()
	held_item_sprite.position = Vector2(0, -12) # Display above head
	held_item_sprite.scale = Vector2(0.5, 0.5) # Smaller than full block
	add_child(held_item_sprite)
	
	var shape = CollisionShape2D.new()
	var rect = RectangleShape2D.new()
	rect.size = Vector2(24, 24)
	shape.shape = rect
	add_child(shape)
	
	# Collision Layer Setup
	# Layer 2 = Pawns
	# Mask 1 = Environment/Walls (assuming Layer 1)
	# We disable Mask 2 so pawns don't physically collide with each other (prevent stucking)
	collision_layer = 2
	collision_mask = 1
	
	label = Label.new()
	label.text = pawn_name if pawn_name != "" else str(name)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.position = Vector2(-20, -40)
	add_child(label)
	
	# Action Bubble
	action_bubble = Label.new()
	action_bubble.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	action_bubble.position = Vector2(-20, -75) # Higher than name
	action_bubble.add_theme_font_size_override("font_size", 20)
	add_child(action_bubble)
	
	# Needs UI
	needs_container = VBoxContainer.new()
	needs_container.position = Vector2(-20, -60)
	needs_container.scale = Vector2(0.5, 0.5) # Make it small
	add_child(needs_container)
	
	add_to_group("Pawns")
	
	_setup_soft_collision()

func _setup_soft_collision() -> void:
	# Create a small area for soft collision detection
	var area = Area2D.new()
	area.name = "SoftCollision"
	area.monitorable = false # Don't be detected by others via this area (use group check instead if needed, or physics)
	area.collision_layer = 0
	area.collision_mask = 2 # Detect other Pawns (Layer 2)
	
	# Actually, better to check for other Areas if we want custom logic, 
	# OR just use PhysicsBody collision.
	# Let's use a dedicated Area that detects other Pawn bodies.
	
	var shape = CollisionShape2D.new()
	var circle = CircleShape2D.new()
	circle.radius = 18.0 # Larger radius for smoother avoidance
	shape.shape = circle
	area.add_child(shape)
	add_child(area)
	
	# We will query this area in process
	soft_collision_area = area

var soft_collision_area: Area2D

func _physics_process(delta: float) -> void:
	match current_state:
		State.IDLE:
			pass
		State.MOVING:
			_process_movement(delta)
		State.USER_COMMAND_MOVE:
			_process_movement(delta)
			if path.is_empty():
				current_state = State.IDLE
		State.WORKING:
			_process_work(delta)
			
	_process_needs(delta)
	_update_needs_ui()
	_update_action_bubble()

func _update_action_bubble() -> void:
	if not action_bubble: return
	
	var icon = ""
	match current_sub_state:
		JobSubState.SLEEPING: icon = "💤"
		JobSubState.EATING: icon = "🍖"
		JobSubState.BUILDING: icon = "🔨"
		JobSubState.HARVESTING: 
			icon = "🪓"
			# Check if mining rock
			if current_job and is_instance_valid(current_job.related_object):
				if "resource_type" in current_job.related_object:
					if current_job.related_object.resource_type in ["rock", "iron_ore", "gold_ore"]:
						icon = "⛏️"
		JobSubState.CRAFTING: icon = "🔧"
		JobSubState.HAULING: icon = "📦"
		JobSubState.FETCHING_RESOURCE: icon = "🤏"
		JobSubState.DELIVERING_RESOURCE: icon = "🚚"
		JobSubState.DEMOLISHING: icon = "💣"
	
	if action_bubble.text != icon:
		action_bubble.text = icon
		
		# Animate pop
		if icon != "":
			action_bubble.pivot_offset = action_bubble.size / 2
			var t = create_tween()
			action_bubble.scale = Vector2.ZERO
			t.tween_property(action_bubble, "scale", Vector2.ONE, 0.2).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

func _process_movement(delta: float) -> void:
	if is_selected: queue_redraw()
	
	if path.is_empty():
		_on_destination_reached()
		return
		
	var target = path[0]
	var direction = global_position.direction_to(target)
	var distance = global_position.distance_to(target)
	
	# 1. Terrain Speed
	var current_speed = move_speed
	if map_manager:
		var grid_pos = map_manager.world_to_grid(global_position)
		if map_manager.astar.get_point_weight_scale(grid_pos) > 1.0:
			current_speed *= 0.5
	
	# 2. Base Velocity
	var desired_velocity = direction * current_speed
	
	# 3. Soft Collision (Push away from overlapping pawns)
	var push_vector = Vector2.ZERO
	if soft_collision_area:
		var bodies = soft_collision_area.get_overlapping_bodies()
		for body in bodies:
			if body == self: continue
			if body is CharacterBody2D: # Assuming Pawns are CharacterBody2D
				var push_dir = global_position - body.global_position
				var push_dist = push_dir.length()
				
				if push_dist == 0:
					push_dir = Vector2(randf() - 0.5, randf() - 0.5).normalized()
					push_dist = 0.1
				
				var push_radius = 40.0
				if push_dist < push_radius:
					# Smooth push
					var strength = (1.0 - (push_dist / push_radius)) * 40.0 
					push_vector += push_dir.normalized() * strength
	
	# 4. Apply
	velocity = desired_velocity + push_vector
	
	# Clamp speed to prevent sprinting when pushed
	if velocity.length() > move_speed:
		velocity = velocity.normalized() * move_speed
	
	# Waypoint Logic
	# Increase acceptance radius to prevent orbiting
	var acceptance_radius = 16.0
	
	if distance < acceptance_radius:
		path.pop_front()
		stuck_timer = 0.0
	else:
		move_and_slide()
		
		# Stuck Detection
		# If we wanted to move but didn't (velocity is low after slide), we are likely stuck on a wall
		if velocity.length() < 5.0 and desired_velocity.length() > 10.0:
			stuck_timer += delta
		else:
			stuck_timer = 0.0
			
		if stuck_timer > 0.5: # Stuck for 0.5s
			print(name, " is stuck! Repathing...")
			stuck_timer = 0.0
			# Recalculate path
			if current_job:
				_move_to_grid(current_job.target_grid_pos)
			elif not path.is_empty():
				# Try to repath to final destination (heuristic)
				# Assuming last point is target
				var final = path[path.size()-1]
				_move_to_world(final)

# Removed unused _calculate_avoidance

func _process_work(delta: float) -> void:
	work_timer -= delta
	
	if work_timer <= 0:
		match current_job.type:
			Job.Type.EAT:
				_finish_eating()
			Job.Type.HARVEST:
				_complete_harvest_job()
			Job.Type.HAUL:
				_complete_haul_action()
			Job.Type.BUILD:
				_process_build_job()
			Job.Type.DEMOLISH:
				_complete_job() # Uses generic complete for demolish
			Job.Type.CRAFT:
				_complete_job() # Uses generic complete for craft
			Job.Type.SOW:
				_complete_sow_job()
			_:
				_complete_job()

func _think_and_decide() -> void:
	if current_state != State.IDLE and current_state != State.WORKING:
		return
		
	# Utility AI Logic
	var scores = {}
	
	# 1. Self Preservation (Hunger)
	var food_need = needs.get("Food", null)
	if food_need:
		var hunger_score = (100.0 - food_need.current_value) / 100.0
		if hunger_score > 0.6: # Hungry
			scores["eat"] = hunger_score * 3.0 # High priority
	
	# 2. Work
	scores["work"] = 1.0
	
	# Pick best action
	var best_action = "work"
	var max_score = -1.0
	
	for action in scores:
		if scores[action] > max_score:
			max_score = scores[action]
			best_action = action
			
	# Execute
	if best_action == "eat":
		# Only try to find food if not already eating
		if current_job == null or current_job.type != Job.Type.EAT:
			_try_find_food()
	elif best_action == "work":
		# Continue working or find new job
		if current_job == null:
			_check_for_jobs()
		elif current_state == State.IDLE and current_job != null:
			 # Resume job if idle but has job (e.g. after path recalc fail)
			_evaluate_job_step()

func _try_find_food() -> void:
	var food_source = _find_food_source()
	if food_source:
		# Create EAT job
		var job = Job.new(Job.Type.EAT, food_source.position, Vector2i.ZERO, "", food_source)
		_assign_job(job)
		print(name, " found food: ", food_source.resource_type)
	else:
		print(name, " is hungry but found no food!")
		label.text = "Hungry!"

func _find_food_source() -> Node:
	# Search map for "Food" resource (items or vegetation)
	var closest: Node = null
	var min_dist = INF
	var game_data = get_node("/root/GameData")
	
	for res in map_manager.resources:
		if not is_instance_valid(res): continue
		
		var type = res.resource_type
		var is_food = false
		
		# Check definition
		var def = game_data.get_def(type)
		if not def.is_empty():
			if def.get("type") == "consumable" and def.get("tags", []).has("food"):
				is_food = true
			# Allow eating raw ingredients if very hungry?
			elif def.get("tags", []).has("raw_food"):
				is_food = true
				
		# Hardcoded fallback for vegetation/bushes
		if type == "bush_berry": is_food = true
		
		if is_food:
			var dist = global_position.distance_squared_to(res.position)
			if dist < min_dist:
				min_dist = dist
				closest = res
				
	return closest

func _check_for_jobs() -> void:
	if current_state == State.USER_COMMAND_MOVE: return
	
	# 1. Critical Needs Check
	if _check_critical_needs():
		return
	
	# Night Logic
	if time_manager and time_manager.is_night:
		if current_sub_state != JobSubState.SLEEPING:
			if current_job:
				JobManager.return_job(current_job)
				current_job = null
			
			current_state = State.IDLE
			current_sub_state = JobSubState.SLEEPING
			label.text = "Zzz..."
			sprite.modulate = Color(0.5, 0.5, 0.8)
			return
		else:
			return # Already sleeping
	
	# Wake up logic
	if current_sub_state == JobSubState.SLEEPING:
		if needs["Energy"].current_value >= 99.0 or (time_manager and not time_manager.is_night):
			current_sub_state = JobSubState.NONE
			label.text = pawn_id.capitalize()
			sprite.modulate = Color.WHITE
			print("Waking up!")
		else:
			return # Keep sleeping
	
	if current_job != null: return
	
	# Opportunistic Hauling
	if not inventory.is_empty():
		var total_items = _get_current_load()
		if total_items > 0:
			var type_to_haul = inventory.keys()[0]
			var stock_pos = map_manager.find_best_stockpile_tile(global_position, type_to_haul)
			if stock_pos != Vector2.INF:
				var stock_grid = map_manager.world_to_grid(stock_pos)
				var haul_job = Job.new(Job.Type.HAUL, stock_pos, stock_grid, "", null, inventory.duplicate())
				_assign_job(haul_job)
				return
	
	# Get Job from Manager
	var job = JobManager.get_best_job_for_pawn(self)
	if job:
		_assign_job(job)
	else:
		if current_state == State.IDLE and randf() < 0.1:
			_wander()

func _check_critical_needs() -> bool:
	if needs["Energy"].current_value <= 0:
		if current_sub_state != JobSubState.SLEEPING:
			_start_sleeping()
		return true
		
	if needs["Food"].get_percentage() < 0.25:
		if current_job and current_job.type == Job.Type.EAT:
			return true
		if current_job:
			JobManager.return_job(current_job)
			current_job = null
		_try_find_food()
		return true
		
	return false

func _start_sleeping() -> void:
	if current_job:
		JobManager.return_job(current_job)
		current_job = null
	current_state = State.IDLE
	current_sub_state = JobSubState.SLEEPING
	label.text = "Zzz... (Exhausted)"
	sprite.modulate = Color(0.5, 0.5, 0.8)

func _assign_job(job: Job) -> void:
	print("Pawn accepted job: ", job)
	current_job = job
	_evaluate_job_step()

func _evaluate_job_step() -> void:
	if not current_job: 
		current_state = State.IDLE
		return
		
	# Safety check
	if current_job.type in [Job.Type.HARVEST, Job.Type.HAUL]:
		var has_haul_item = false
		if current_job.type == Job.Type.HAUL:
			for type in current_job.required_resources:
				if inventory.get(type, 0) > 0:
					has_haul_item = true
					break
		
		if not has_haul_item and not is_instance_valid(current_job.related_object):
			print("Job failed: Related object is missing.")
			current_job = null
			current_state = State.IDLE
			return
		
	if current_job.type == Job.Type.HARVEST:
		current_sub_state = JobSubState.HARVESTING
		label.text = "Harvesting..."
		_move_to_world(current_job.related_object.position)
		return

	if current_job.type == Job.Type.DEMOLISH:
		current_sub_state = JobSubState.DEMOLISHING
		label.text = "Demolishing..."
		var target_pos = map_manager.get_cell_center(current_job.target_grid_pos)
		_move_to_world(target_pos)
		return

	if current_job.type == Job.Type.EAT:
		current_sub_state = JobSubState.EATING
		label.text = "Going to eat..."
		_move_to_world(current_job.target_position)
		return
		
	if current_job.type == Job.Type.HAUL:
		var res_type = ""
		if not current_job.required_resources.is_empty():
			res_type = current_job.required_resources.keys()[0]
		elif is_instance_valid(current_job.related_object):
			res_type = current_job.related_object.resource_type
			
		if res_type == "":
			current_job = null
			current_state = State.IDLE
			return
			
		if inventory.get(res_type, 0) > 0:
			current_sub_state = JobSubState.HAULING
			label.text = "Hauling " + res_type
			_move_to_grid(current_job.target_grid_pos)
		else:
			if is_instance_valid(current_job.related_object):
				target_resource = current_job.related_object
				current_sub_state = JobSubState.FETCHING_RESOURCE
				label.text = "Fetching " + res_type
				_move_to_world(current_job.related_object.position)
			else:
				current_job = null
				current_state = State.IDLE
		return
		
	if current_job.type == Job.Type.CRAFT:
		# Update delivered resources
		var pm = get_node("/root/ProductionManager")
		var station = pm.get_station(current_job.target_grid_pos)
		if station:
			for item in station.inventory:
				current_job.delivered_resources[item] = station.inventory[item]
		
		var missing_res = _get_first_missing_resource()
		if missing_res == "":
			current_sub_state = JobSubState.CRAFTING
			label.text = "Crafting..."
			_move_to_grid(current_job.target_grid_pos)
			return

	if current_job.type == Job.Type.SOW:
		current_sub_state = JobSubState.SOWING
		label.text = "Sowing..."
		_move_to_grid(current_job.target_grid_pos)
		return

	if current_job.type == Job.Type.HARVEST:
		current_sub_state = JobSubState.HARVESTING
		label.text = "Harvesting..."
		if is_instance_valid(current_job.related_object):
			_move_to_world(current_job.related_object.position)
		else:
			_move_to_grid(current_job.target_grid_pos)
		return

	var missing = _get_first_missing_resource()
	
	if missing != "":
		var amount_in_inv = inventory.get(missing, 0)
		if amount_in_inv > 0:
			current_sub_state = JobSubState.DELIVERING_RESOURCE
			label.text = "Delivering " + missing
			_move_to_grid(current_job.target_grid_pos)
		else:
			var res = map_manager.find_closest_resource(global_position, missing)
			if res:
				target_resource = res
				current_sub_state = JobSubState.FETCHING_RESOURCE
				label.text = "Fetching " + missing
				_move_to_world(res.position)
			else:
				print("No " + missing + " found!")
				JobManager.return_job(current_job)
				current_job = null
				current_state = State.IDLE
				label.text = "Idle (No Res)"
	else:
		current_sub_state = JobSubState.BUILDING
		label.text = "Going to build"
		_move_to_grid(current_job.target_grid_pos)

func _on_destination_reached() -> void:
	current_state = State.IDLE 
	
	if current_job == null: return
	
	# Instant actions handling
	match current_sub_state:
		JobSubState.FETCHING_RESOURCE:
			_pickup_resource()
			_evaluate_job_step()
			return
		JobSubState.DELIVERING_RESOURCE:
			_deliver_resource()
			_evaluate_job_step()
			return
		JobSubState.HAULING:
			_drop_haul_item()
			_finish_job() # Job done after hauling? Usually yes for simple haul
			return
	
	# Timed actions handling
	current_state = State.WORKING
	work_timer = 2.0 # Default
	
	if current_sub_state == JobSubState.EATING:
		work_timer = 2.0
		label.text = "Eating..."
	elif current_sub_state == JobSubState.HARVESTING:
		work_timer = 2.0
		if is_instance_valid(current_job.related_object):
			var game_data = get_node("/root/GameData")
			var def = game_data.get_def(current_job.related_object.resource_type)
			if not def.is_empty() and def.has("stats"):
				work_timer = def["stats"].get("harvest_time", 2.0)
		label.text = "Harvesting..."
	elif current_sub_state == JobSubState.BUILDING:
		work_timer = 3.0
		label.text = "Building..."
	elif current_sub_state == JobSubState.DEMOLISHING:
		work_timer = 2.0
		label.text = "Demolishing..."
	elif current_sub_state == JobSubState.CRAFTING:
		work_timer = 5.0 # TODO: Get from recipe
		label.text = "Crafting..."
	elif current_sub_state == JobSubState.SOWING:
		work_timer = 2.0
		# Try to get sow time from crop def
		var game_data = get_node("/root/GameData")
		var def = game_data.get_def(current_job.build_id)
		if not def.is_empty() and def.has("growth"):
			work_timer = def["growth"].get("sow_work", 2.0)
		label.text = "Sowing..."

func _finish_eating() -> void:
	if not is_instance_valid(current_job.related_object):
		_finish_job()
		return

	var food_source = current_job.related_object
	var type = food_source.resource_type
	var nutrition = 10.0
	
	# Data-driven consumption
	var game_data = get_node("/root/GameData")
	var def = game_data.get_def(type)
	
	if not def.is_empty():
		# Apply Effects
		if def.has("effects"):
			for effect in def["effects"]:
				match effect.code:
					"restore_food":
						nutrition = effect.value
					"restore_energy":
						needs["Energy"].add(effect.value)
					"restore_mood":
						morale = min(100.0, morale + effect.value)
					"heal_hp":
						health = min(max_health, health + effect.value)
		
		# Fallback to stats nutrition if no effect
		if nutrition == 10.0 and def.has("stats") and def["stats"].has("nutrition"):
			nutrition = def["stats"]["nutrition"] * 5.0 # Scale up small nutrition values if needed
			
	# Special case for bushes (not items)
	if type == "bush_berry":
		nutrition = 15.0
		if food_source.has_method("take_damage"):
			food_source.take_damage(10)
		else:
			food_source.queue_free()
			map_manager.resources.erase(food_source)
	else:
		# Assume item with amount
		if "amount" in food_source:
			food_source.take_amount(1)
			if food_source.amount <= 0:
				map_manager.resources.erase(food_source)
		else:
			food_source.queue_free()
			map_manager.resources.erase(food_source)
			
	needs["Food"].add(nutrition)
	label.text = "Ate " + type
	
	var label_eat = Label.new()
	label_eat.text = "+Yum"
	label_eat.modulate = Color.GREEN
	label_eat.position = Vector2(0, -50)
	add_child(label_eat)
	var t = create_tween()
	t.tween_property(label_eat, "position:y", -80.0, 1.0)
	t.tween_callback(label_eat.queue_free)
	
	if needs["Food"].get_percentage() < 0.9 and is_instance_valid(food_source) and (not "amount" in food_source or food_source.amount > 0):
		work_timer = 1.0 
		return
		
	_finish_job()

func _complete_harvest_job() -> void:
	var res_node = current_job.related_object
	if not is_instance_valid(res_node):
		_finish_job()
		return
		
	var type = "wood"
	var amount = 10
	
	var game_data = get_node("/root/GameData")
	var def = game_data.get_def(res_node.resource_type)
	
	if not def.is_empty() and def.has("stats"):
		type = def["stats"].get("harvest_resource", "wood")
		amount = def["stats"].get("harvest_yield", 10)
	
	res_node.queue_free()
	map_manager.resources.erase(res_node)
	
	amount = randi_range(amount, amount + 5)
	
	var new_res = map_manager.spawn_resource(current_job.target_grid_pos, type, amount)
	print("Harvested ", amount, " ", type)
	
	if new_res:
		var stockpile_pos = map_manager.find_best_stockpile_tile(new_res.position, type)
		if stockpile_pos != Vector2.INF:
			var stockpile_grid = map_manager.world_to_grid(stockpile_pos)
			var haul_job = Job.new(Job.Type.HAUL, stockpile_pos, stockpile_grid, "", new_res, {type: amount})
			JobManager.add_job(haul_job)
	
	_finish_job()

func _complete_sow_job() -> void:
	# Spawn the plant
	var crop_id = current_job.build_id
	if crop_id == "": crop_id = "plant_wheat" # Fallback
	
	map_manager.spawn_resource(current_job.target_grid_pos, crop_id, 1)
	print(name, " sowed ", crop_id, " at ", current_job.target_grid_pos)
	
	_finish_job()

func _complete_haul_action() -> void:
	_finish_job()

func _process_build_job() -> void:
	map_manager.place_building(current_job.target_grid_pos, current_job.build_id)
	if current_job.related_object:
		current_job.related_object.queue_free()
	_complete_job()

func _complete_job() -> void:
	if current_job.type == Job.Type.DEMOLISH:
		map_manager.demolish_building(current_job.target_grid_pos)
		
	elif current_job.type == Job.Type.CRAFT:
		var pm = get_node("/root/ProductionManager")
		var result = pm.complete_craft(current_job.target_grid_pos)
		if not result.is_empty():
			var res_id = result["result_id"]
			var amount = result["amount"]
			map_manager.spawn_resource(current_job.target_grid_pos, res_id, amount)
	
	_finish_job()
	
	# Job Chaining
	if not inventory.is_empty():
		var next_job = JobManager.find_job_for_resources(inventory, global_position)
		if next_job:
			_assign_job(next_job)

func _finish_job() -> void:
	current_job = null
	current_state = State.IDLE
	work_timer = 0.0
	path = []
	current_sub_state = JobSubState.NONE
	label.text = pawn_id.capitalize()

func _pickup_resource() -> void:
	if is_instance_valid(target_resource):
		if current_job.type == Job.Type.HAUL:
			var res_type = target_resource.resource_type
			var haul_needed = current_job.required_resources.get(res_type, 0)
			if haul_needed == 0 and is_instance_valid(current_job.related_object):
				haul_needed = current_job.related_object.amount
				
			var haul_limit = _get_carry_limit(res_type)
			var current_type_amount = inventory.get(res_type, 0)
			
			var current_total_load = _get_current_load()
			var global_space = max(0, carry_capacity - current_total_load)
			
			var type_space = max(0, haul_limit - current_type_amount)
			var final_space = min(global_space, type_space)
			
			var haul_take = min(haul_needed, final_space)
			
			if haul_take > 0:
				var haul_taken = target_resource.take_amount(haul_take)
				inventory[res_type] = inventory.get(res_type, 0) + haul_taken
				_update_held_item_visual(res_type)
			else:
				print(name, " cannot pick up ", res_type, ". Inventory full? Cap: ", carry_capacity, " Load: ", current_total_load)
				# Try to drop existing items to free space
				_drop_haul_item()
				_finish_job()
			return

		var missing = _get_first_missing_resource()
		if missing == "": return
		
		var needed = current_job.required_resources[missing] - current_job.delivered_resources.get(missing, 0)
		var current_load = _get_current_load()
		var space = max(0, carry_capacity - current_load)
		
		# --- Smart Haul: Pick up extra for other build jobs ---
		if current_job.type == Job.Type.BUILD and space > needed:
			var extra_needed = 0
			var max_extra = space - needed
			
			for job in JobManager.available_jobs:
				if job.type == Job.Type.BUILD and job.required_resources.has(missing):
					var j_needed = job.required_resources[missing] - job.delivered_resources.get(missing, 0)
					if j_needed > 0:
						extra_needed += j_needed
						if extra_needed >= max_extra:
							extra_needed = max_extra
							break
			
			if extra_needed > 0:
				needed += extra_needed
				# print(name, " smart hauling: Picking up extra ", extra_needed, " ", missing)
		# ------------------------------------------------------
		
		var to_take = min(needed, space)
		
		if to_take > 0:
			var taken = target_resource.take_amount(to_take)
			inventory[target_resource.resource_type] = inventory.get(target_resource.resource_type, 0) + taken
			_update_held_item_visual(target_resource.resource_type)

func _deliver_resource() -> void:
	for type in inventory:
		var amount_in_inv = inventory[type]
		if amount_in_inv <= 0: continue
		
		var required = current_job.required_resources.get(type, 0)
		var already_delivered = current_job.delivered_resources.get(type, 0)
		var needed = max(0, required - already_delivered)
		
		if needed > 0:
			var to_deliver = min(amount_in_inv, needed)
			current_job.delivered_resources[type] = already_delivered + to_deliver
			inventory[type] = amount_in_inv - to_deliver
			if inventory[type] <= 0: inventory.erase(type)
	
	if _get_current_load() == 0 and held_item_sprite:
		held_item_sprite.texture = null

func _drop_haul_item() -> void:
	if held_item_sprite:
		held_item_sprite.texture = null
		
	for type in inventory:
		var amount = inventory[type]
		if amount > 0:
			var grid_pos = map_manager.world_to_grid(global_position)
			var existing = map_manager.find_closest_resource(global_position, type)
			
			if existing and map_manager.world_to_grid(existing.position) == grid_pos:
				existing.add_amount(amount)
			else:
				map_manager.spawn_resource(grid_pos, type, amount)
	inventory.clear()

func _update_held_item_visual(type: String) -> void:
	if held_item_sprite:
		var game_data = get_node("/root/GameData")
		var def = game_data.get_def(type)
		if not def.is_empty() and def.has("assets") and def["assets"].has("sprite"):
			var texture_path = def["assets"]["sprite"]
			held_item_sprite.texture = game_data.get_texture(texture_path)
		else:
			var img = Image.create(8, 8, false, Image.FORMAT_RGBA8)
			img.fill(Color.MAGENTA)
			held_item_sprite.texture = ImageTexture.create_from_image(img)

func _get_current_load() -> int:
	var total = 0
	for count in inventory.values():
		total += count
	return total

func _get_carry_limit(type: String) -> int:
	var game_data = get_node("/root/GameData")
	var item_def = game_data.items.get(type)
	if item_def:
		var weight = item_def.get("stats", {}).get("weight", 1.0)
		if weight <= 0: weight = 0.1
		var max_by_weight = floor(carry_capacity / weight)
		var stack_limit = item_def.get("stats", {}).get("stack_limit", 999)
		return min(max_by_weight, stack_limit)
	return 10

func _get_first_missing_resource() -> String:
	for key in current_job.required_resources:
		var required = current_job.required_resources[key]
		var delivered = current_job.delivered_resources.get(key, 0)
		if delivered < required:
			return key
	return ""

func _move_to_grid(grid_pos: Vector2i) -> void:
	if not map_manager: return
	var start = map_manager.world_to_grid(global_position)
	var target_grid = grid_pos
	
	if map_manager.astar.is_point_solid(target_grid):
		target_grid = _find_closest_walkable_neighbor(target_grid, start)
		
	path = map_manager.get_path_points(start, target_grid)
	
	if path.is_empty():
		if start == target_grid: _on_destination_reached()
		else: 
			# Path failed - maybe unreachable?
			print(name, " cannot reach ", target_grid)
			current_state = State.IDLE
			if current_job: JobManager.return_job(current_job)
			current_job = null
	else:
		current_state = State.MOVING

func _move_to_world(pos: Vector2) -> void:
	if not map_manager: return
	var start = map_manager.world_to_grid(global_position)
	var end = map_manager.world_to_grid(pos)
	var target_pos = pos
	
	if start == end:
		path.clear()
		path.append(pos)
		current_state = State.MOVING
		return
		
	if map_manager.astar.is_point_solid(end):
		var old_end = end
		end = _find_closest_walkable_neighbor(end, start)
		if end != old_end:
			target_pos = map_manager.get_cell_center(end)
		
	path = map_manager.get_path_points(start, end)
	
	if not path.is_empty():
		path[path.size() - 1] = target_pos
		current_state = State.MOVING
	else:
		var dist_to_target = global_position.distance_to(pos)
		if dist_to_target < 32.0 and not map_manager.astar.is_point_solid(end):
			path.append(pos)
			current_state = State.MOVING
		else:
			current_state = State.IDLE

func _find_closest_walkable_neighbor(target: Vector2i, start: Vector2i) -> Vector2i:
	var max_radius = 10
	var queue = []
	queue.append(target)
	var visited = {target: true}
	var neighbors = [Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 0), Vector2i(-1, 0)]
	
	if not map_manager.astar.is_point_solid(target): return target
		
	var current_layer = [target]
	for i in range(max_radius):
		var next_layer = []
		var layer_candidates = []
		for pos in current_layer:
			for n in neighbors:
				var check = pos + n
				if not map_manager.astar.is_in_boundsv(check): continue
				if visited.has(check): continue
				visited[check] = true
				if not map_manager.astar.is_point_solid(check):
					layer_candidates.append(check)
				else:
					next_layer.append(check)
		if not layer_candidates.is_empty():
			var best_pos = layer_candidates[0]
			var min_dist = Vector2(start).distance_squared_to(Vector2(best_pos))
			for c in layer_candidates:
				var d = Vector2(start).distance_squared_to(Vector2(c))
				if d < min_dist:
					min_dist = d
					best_pos = c
			return best_pos
		current_layer = next_layer
		if current_layer.is_empty(): break
	return target

func _wander() -> void:
	if not map_manager: return
	var grid_pos = map_manager.world_to_grid(global_position)
	var random_offset = Vector2i(randi_range(-5, 5), randi_range(-5, 5))
	var target = grid_pos + random_offset
	if map_manager.astar.is_in_boundsv(target) and not map_manager.astar.is_point_solid(target):
		_move_to_grid(target)

func _process_needs(delta: float) -> void:
	var hierarchy = get_node_or_null("/root/HierarchyManager")
	var fatigue_mult = 1.0
	var res_mult = 1.0
	
	if hierarchy:
		var stats = hierarchy.get_department_stats(department)
		if stats:
			fatigue_mult = stats.get("fatigue_rate", 1.0)
			res_mult = stats.get("resource_consumption", 1.0)

	for need_name in needs:
		var need = needs[need_name]
		var multiplier = 1.0
		if need_name == "Energy":
			if current_sub_state == JobSubState.SLEEPING:
				multiplier = -5.0 
			elif current_state == State.WORKING:
				multiplier = 1.5 * fatigue_mult
			else:
				multiplier = 1.0 * fatigue_mult
				
		if need_name == "Food":
			if current_sub_state == JobSubState.EATING:
				multiplier = 0.0
			else:
				multiplier = 1.0 * res_mult
				
		need.tick(delta * multiplier)

func _update_needs_ui() -> void:
	if not is_selected: 
		needs_container.visible = false
		return
	needs_container.visible = true
	
	# Create bars if count mismatch (or first run)
	if needs_container.get_child_count() != needs.size():
		for child in needs_container.get_children():
			child.queue_free()
		
		for need_name in needs:
			var bar = ProgressBar.new()
			bar.name = need_name
			bar.custom_minimum_size = Vector2(40, 4)
			bar.show_percentage = false
			var style = StyleBoxFlat.new()
			bar.add_theme_stylebox_override("fill", style)
			needs_container.add_child(bar)
	
	# Update values
	var i = 0
	for need_name in needs:
		if i >= needs_container.get_child_count(): break
		
		var need = needs[need_name]
		var bar = needs_container.get_child(i) as ProgressBar
		
		if bar:
			bar.value = need.current_value
			bar.max_value = need.max_value
			
			var style = bar.get_theme_stylebox("fill") as StyleBoxFlat
			if style:
				if need.get_percentage() < 0.3: style.bg_color = Color.RED
				elif need.get_percentage() < 0.6: style.bg_color = Color.YELLOW
				else: style.bg_color = Color.GREEN
		i += 1
