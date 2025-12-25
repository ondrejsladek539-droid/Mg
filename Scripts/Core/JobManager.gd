extends Node

# --- JobManager (Autoload) ---
# Central hub for assigning tasks to pawns.

var available_jobs: Array[Job] = []

# Reference to MapManager (will be found)
var map_manager: MapManager

func _ready() -> void:
	# Polling fallback to ensure resources are hauled even if events are missed
	var timer = Timer.new()
	timer.wait_time = 3.0
	timer.autostart = true
	timer.timeout.connect(_on_poll_timer_timeout)
	add_child(timer)

func _on_poll_timer_timeout() -> void:
	if not map_manager:
		map_manager = get_tree().root.find_child("MapManager", true, false)
	if not map_manager: return
	
	for res in map_manager.resources:
		if is_instance_valid(res):
			create_haul_job_if_needed(res)
	
	_check_growing_zones()

func _check_growing_zones() -> void:
	var time_manager = get_tree().root.find_child("TimeManager", true, false)
	var game_data = get_node("/root/GameData")
	var season_key = ""
	if time_manager:
		season_key = time_manager.get_season_key()
		
	for grid_pos in map_manager.growing_zones:
		var zone_data = map_manager.growing_zones[grid_pos]
		var crop_id = zone_data["crop_id"]
		
		# Check for existing jobs
		var has_job = false
		for job in available_jobs:
			if job.target_grid_pos == grid_pos and (job.type == Job.Type.SOW or job.type == Job.Type.HARVEST):
				has_job = true
				break
		if has_job: continue
		
		# Check if active pawn has job
		var pawns = get_tree().get_nodes_in_group("Pawns")
		for pawn in pawns:
			if pawn.current_job and pawn.current_job.target_grid_pos == grid_pos:
				has_job = true
				break
		if has_job: continue
		
		# Check content
		var res = map_manager.get_resource_at(grid_pos)
		
		if res == null:
			# Empty -> SOW
			
			# Check Season Validity
			if season_key != "":
				var def = game_data.get_def(crop_id)
				if not def.is_empty() and def.has("growth"):
					var seasons = def["growth"].get("seasons", [])
					if not seasons.has(season_key):
						# Wrong season, don't sow
						continue
			
			var world_pos = map_manager.get_cell_center(grid_pos)
			var job = Job.new(Job.Type.SOW, world_pos, grid_pos, crop_id)
			add_job(job)
		
		elif res is Plant:
			# Check maturity
			if res.growth_progress >= 1.0:
				# Harvest
				var world_pos = map_manager.get_cell_center(grid_pos)
				var job = Job.new(Job.Type.HARVEST, world_pos, grid_pos, "", res)
				
				job.required_resources = {} # HARVEST does not require input resources
				add_job(job)

# Called by MapManager when resource spawns/drops
func create_haul_job_if_needed(resource: Node) -> void:
	if not map_manager:
		map_manager = get_tree().root.find_child("MapManager", true, false)
		if not map_manager: return
		
	var game_data = get_node("/root/GameData")
	var def = game_data.get_def(resource.resource_type)
	
	# Only haul items, not static nodes like trees (unless felled)
	var is_node = false
	if not def.is_empty():
		if def.get("type") in ["vegetation", "resource_node"]:
			is_node = true
	# Fallback
	if resource.resource_type in ["tree", "rock", "bush", "tree_oak", "tree_pine", "bush_berry"]: 
		is_node = true
		
	if is_node: return
	
	var grid_pos = map_manager.world_to_grid(resource.position)
	
	# Check if already in stockpile
	if map_manager.stockpile_tiles.has(grid_pos):
		return
		
	# Check if job already exists
	for job in available_jobs:
		if job.related_object == resource and job.type == Job.Type.HAUL:
			return
			
	# Find closest empty stockpile slot
	var stockpile_pos = map_manager.find_best_stockpile_tile(resource.position, resource.resource_type)
	if stockpile_pos != Vector2.INF:
		var target_grid = map_manager.world_to_grid(stockpile_pos)
		
		if _is_grid_reserved_for_haul(target_grid):
			return
			
		var req = {resource.resource_type: resource.amount}
		var job = Job.new(Job.Type.HAUL, stockpile_pos, target_grid, "", resource, req)
		add_job(job)
		print("Event: Created Haul job for ", resource.resource_type)
	# else:
	# 	print("JobManager: No stockpile found for ", resource.resource_type)

func _is_grid_reserved_for_haul(grid_pos: Vector2i) -> bool:
	# Check available jobs
	for job in available_jobs:
		if job.type == Job.Type.HAUL and job.target_grid_pos == grid_pos:
			return true
			
	# Check active pawns
	var pawns = get_tree().get_nodes_in_group("Pawns")
	for pawn in pawns:
		if pawn.current_job and pawn.current_job.type == Job.Type.HAUL and pawn.current_job.target_grid_pos == grid_pos:
			return true
			
	return false

func get_best_job_for_pawn(pawn: Node) -> Job:
	# Iterate through available jobs and find the best one based on priorities
	var best_job: Job = null
	var best_priority = 999
	var best_distance = INF
	
	# Clean up invalid jobs first
	var valid_jobs: Array[Job] = []
	for job in available_jobs:
		# Check if job is still valid (e.g. resource didn't rot away)
		if job.type == Job.Type.HAUL and not is_instance_valid(job.related_object):
			continue
		valid_jobs.append(job)
	available_jobs = valid_jobs
	
	for job in available_jobs:
		# Check pawn work priorities
		# Pawn work_priorities: 0 = Disabled, 1 = Highest, 5 = Lowest
		var priority = pawn.work_priorities.get(job.type, 3)
		
		if priority == 0: continue # Disabled
		
		# If we found a higher priority job type (lower number), take it
		# If equal priority, check distance
		if priority < best_priority:
			best_job = job
			best_priority = priority
			best_distance = pawn.position.distance_to(job.target_position)
		elif priority == best_priority:
			var dist = pawn.position.distance_to(job.target_position)
			if dist < best_distance:
				best_job = job
				best_distance = dist
	
	if best_job:
		available_jobs.erase(best_job)
		return best_job
		
	return null

func add_job(job: Job) -> void:
	available_jobs.append(job)
	print("Job added: ", Job.Type.keys()[job.type], " at ", job.target_grid_pos)

func get_job(pawn: Node) -> Job:
	# pawn is typed as Node to avoid cyclic dependency issues in Godot 4.x sometimes, 
	# but we know it's a Pawn.
	
	if available_jobs.is_empty():
		return null
		
	# Cleanup invalid jobs first
	for i in range(available_jobs.size() - 1, -1, -1):
		var job = available_jobs[i]
		if job.type in [Job.Type.HARVEST, Job.Type.HAUL]:
			# For Haul, if object is missing but we don't have it yet... actually Haul logic handles missing objects
			# But for Harvest, if tree is gone, job is invalid.
			if not is_instance_valid(job.related_object):
				available_jobs.remove_at(i)
	
	# Get priorities from Pawn
	var priorities = {}
	if "work_priorities" in pawn:
		priorities = pawn.work_priorities
	
	# Sort types by priority (Higher is better)
	# We want to iterate: Priority 1, then 2, then 3... 
	# Actually user said: "Priority and Specialization"
	# Usually 1 is highest priority. 
	
	# Let's group job types by priority
	var jobs_by_priority = {} # Priority (int) -> Array[Job.Type]
	
	for type in priorities:
		var p = priorities[type]
		if p <= 0: continue # Disabled
		
		if not jobs_by_priority.has(p):
			jobs_by_priority[p] = []
		jobs_by_priority[p].append(type)
		
	# Sort priorities keys (1, 2, 3...)
	var sorted_priorities = jobs_by_priority.keys()
	sorted_priorities.sort() # Ascending (1, 2, 3)
	
	# Iterate priorities
	for p in sorted_priorities:
		var types_in_priority = jobs_by_priority[p]
		
		# Find closest job among these types
		var best_job: Job = null
		var min_dist: float = INF
		
		for job in available_jobs:
			if job.type in types_in_priority:
				# Candidate found
				
				# Distance check
				var check_pos = job.target_position
				if job.type == Job.Type.HAUL and is_instance_valid(job.related_object):
					check_pos = job.related_object.position
					
				var dist = pawn.global_position.distance_squared_to(check_pos)
				if dist < min_dist:
					min_dist = dist
					best_job = job
					
		if best_job:
			available_jobs.erase(best_job)
			return best_job
			
	return null

func find_job_for_resources(inventory: Dictionary, pawn_pos: Vector2) -> Job:
	# Find a build job that can be fulfilled by the current inventory
	var best_job: Job = null
	var min_dist: float = INF
	
	for i in range(available_jobs.size() - 1, -1, -1):
		var job = available_jobs[i]
		if job.type != Job.Type.BUILD: continue
		
		# Check if we have ANY resource this job needs
		var useful = false
		for req_res in job.required_resources:
			var needed = job.required_resources[req_res] - job.delivered_resources.get(req_res, 0)
			if needed > 0 and inventory.get(req_res, 0) > 0:
				useful = true
				break
		
		if useful:
			var dist = pawn_pos.distance_squared_to(job.target_position)
			if dist < min_dist:
				min_dist = dist
				best_job = job
	
	if best_job:
		available_jobs.erase(best_job)
		print("JobManager: Found chained job for inventory ", inventory)
		return best_job
		
	return null

func return_job(job: Job) -> void:
	# If a pawn cancels/fails, return job to queue
	available_jobs.append(job)

func cancel_job_at(grid_pos: Vector2i) -> void:
	# 1. Remove from available jobs
	for i in range(available_jobs.size() - 1, -1, -1):
		var job = available_jobs[i]
		if job.target_grid_pos == grid_pos:
			available_jobs.remove_at(i)
			print("Job cancelled at ", grid_pos)
			
	# 2. Check active pawns
	var pawns = get_tree().get_nodes_in_group("Pawns")
	for pawn in pawns:
		if pawn.current_job and pawn.current_job.target_grid_pos == grid_pos:
			print("Forcing pawn ", pawn.name, " to drop cancelled job.")
			pawn.current_job = null
			pawn.current_state = 0 # IDLE
			pawn.label.text = "Job Cancelled"
			# Optional: Make them drop resources if they were carrying any for this job?
			# For simplicity, they keep them in inventory and might use them later.

func clear_all() -> void:
	available_jobs.clear()
	print("JobManager: All jobs cleared.")
