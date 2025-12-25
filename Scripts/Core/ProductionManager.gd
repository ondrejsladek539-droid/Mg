extends Node

# --- Production Manager ---
# Handles production logic, crafting bills, and workstation states.

# Dictionary mapping grid_pos (Vector2i) -> StationData
var stations: Dictionary = {}

class StationData:
	var grid_pos: Vector2i
	var building_id: String
	var bills: Array[Bill] = []
	var inventory: Dictionary = {} # Resources currently on the table
	var current_progress: float = 0.0
	var active_bill_index: int = 0
	
	func _init(pos: Vector2i, id: String):
		grid_pos = pos
		building_id = id

class Bill:
	var recipe_id: String
	var target_amount: int = 1 # How many times to craft. -1 = Forever
	var crafted_amount: int = 0
	var suspended: bool = false
	
	func _init(rec_id: String, amount: int = 1):
		recipe_id = rec_id
		target_amount = amount

func _ready() -> void:
	print("ProductionManager initialized.")

# Called when a building is placed
func register_station(grid_pos: Vector2i, building_id: String) -> void:
	# Check if this building has crafting capabilities (is in recipes as a station)
	if not _is_workstation(building_id):
		return
		
	if not stations.has(grid_pos):
		stations[grid_pos] = StationData.new(grid_pos, building_id)
		print("Registered workstation: ", building_id, " at ", grid_pos)

func unregister_station(grid_pos: Vector2i) -> void:
	if stations.has(grid_pos):
		stations.erase(grid_pos)

func get_station(grid_pos: Vector2i) -> StationData:
	return stations.get(grid_pos)

func add_bill(grid_pos: Vector2i, recipe_id: String, amount: int = 1) -> void:
	var station = get_station(grid_pos)
	if station:
		var bill = Bill.new(recipe_id, amount)
		station.bills.append(bill)
		_check_for_jobs(grid_pos)

func remove_bill(grid_pos: Vector2i, index: int) -> void:
	var station = get_station(grid_pos)
	if station and index >= 0 and index < station.bills.size():
		station.bills.remove_at(index)

func _is_workstation(building_id: String) -> bool:
	# Check against GameData if any recipe uses this station
	# This is a bit slow, better to cache "workstations" list in GameData
	# For now, quick check
	var game_data = get_node("/root/GameData")
	for r_id in game_data.recipes:
		var r = game_data.recipes[r_id]
		if r.get("station") == building_id:
			return true
	return false

# Check if we should create a CRAFT job for this station
func _check_for_jobs(grid_pos: Vector2i) -> void:
	var station = get_station(grid_pos)
	if not station: return
	if station.bills.is_empty(): return
	
	# Check if JobManager already has a job for this station
	var job_manager = get_node("/root/JobManager")
	for job in job_manager.available_jobs:
		if job.type == Job.Type.CRAFT and job.target_grid_pos == grid_pos:
			return # Job already exists
			
	# Check if any Pawn is already working on this station
	var pawns = get_tree().get_nodes_in_group("Pawns")
	for pawn in pawns:
		if pawn.current_job and pawn.current_job.type == Job.Type.CRAFT and pawn.current_job.target_grid_pos == grid_pos:
			return # Someone is working on it
			
	# Create new CRAFT Job
	# Position is the station position
	var map_manager = get_tree().root.find_child("MapManager", true, false)
	if not map_manager: return
	
	var world_pos = map_manager.get_cell_center(grid_pos)
	
	# Requirements depend on current bill
	var bill = station.bills[station.active_bill_index]
	var game_data = get_node("/root/GameData")
	var recipe = game_data.recipes.get(bill.recipe_id)
	
	if not recipe:
		print("Invalid recipe id: ", bill.recipe_id)
		return
		
	var req_res = recipe.get("ingredients", {}).duplicate()
	
	# Create Job
	# related_object is null because station is not a Node (it's data)
	# But maybe we can pass the station data or something? 
	# Job related_object is typed Node, so we can't pass StationData.
	# But we rely on grid_pos.
	
	var job = Job.new(Job.Type.CRAFT, world_pos, grid_pos, bill.recipe_id, null, req_res)
	
	# Initialize delivered resources based on what is already on the table
	for item in station.inventory:
		job.delivered_resources[item] = station.inventory[item]
		
	job_manager.add_job(job)
	print("Created CRAFT job for ", bill.recipe_id, " at ", grid_pos)

# Called by Pawn to get ingredients needed for the active bill
func get_required_ingredients(grid_pos: Vector2i) -> Dictionary:
	var station = get_station(grid_pos)
	if not station or station.bills.is_empty(): return {}
	
	var bill = station.bills[station.active_bill_index]
	var game_data = get_node("/root/GameData")
	var recipe = game_data.recipes.get(bill.recipe_id)
	
	if not recipe: return {}
	
	var ingredients = recipe.get("ingredients", {}).duplicate()
	
	# Subtract what's already on the table
	for item in station.inventory:
		if ingredients.has(item):
			ingredients[item] = max(0, ingredients[item] - station.inventory[item])
			
	return ingredients

# Called when Pawn delivers item
func add_ingredient(grid_pos: Vector2i, item_id: String, amount: int) -> void:
	var station = get_station(grid_pos)
	if station:
		station.inventory[item_id] = station.inventory.get(item_id, 0) + amount

# Called when Pawn finishes work
func complete_craft(grid_pos: Vector2i) -> Dictionary:
	var station = get_station(grid_pos)
	if not station: return {}
	
	var bill = station.bills[station.active_bill_index]
	var game_data = get_node("/root/GameData")
	var recipe = game_data.recipes.get(bill.recipe_id)
	
	# Consume ingredients (remove from inventory)
	# Logic assumes we have exactly enough or more, but we clear exact amounts
	for item in recipe.get("ingredients", {}):
		var needed = recipe["ingredients"][item]
		station.inventory[item] -= needed
		# Clean up if 0
		if station.inventory[item] <= 0:
			station.inventory.erase(item)
			
	# Update bill stats
	bill.crafted_amount += 1
	if bill.target_amount != -1 and bill.crafted_amount >= bill.target_amount:
		# Bill complete, remove or suspend?
		# For now remove
		station.bills.remove_at(station.active_bill_index)
		# Reset progress for next bill
		station.active_bill_index = 0
		
	station.current_progress = 0.0
	
	return {
		"result_id": recipe.get("result_item_id"),
		"amount": recipe.get("amount", 1)
	}
