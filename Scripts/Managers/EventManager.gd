extends Node

# --- EventManager (Autoload) ---
# Manages random global events affecting the colony.

signal event_started(event_id, event_def)
signal event_ended(event_id)

var active_event: Dictionary = {} # Store current event definition
var event_timer: Timer

func _ready() -> void:
	event_timer = Timer.new()
	event_timer.wait_time = 60.0 # Try to trigger event every 60 seconds for testing
	event_timer.autostart = true
	event_timer.timeout.connect(_try_trigger_event)
	add_child(event_timer)
	
	print("EventManager: Initialized.")

func _try_trigger_event() -> void:
	if not active_event.is_empty():
		return # Already running an event
		
	var game_data = get_node("/root/GameData")
	var possible_events = []
	var total_weight = 0
	
	for id in game_data.events:
		var ev = game_data.events[id]
		possible_events.append(ev)
		total_weight += ev.get("weight", 10)
		
	if possible_events.is_empty(): 
		print("EventManager: No events found.")
		return
	
	var roll = randf() * total_weight
	var current_weight = 0.0
	
	for ev in possible_events:
		current_weight += ev.get("weight", 10)
		if roll < current_weight:
			_start_event(ev)
			break

func _start_event(ev_def: Dictionary) -> void:
	active_event = ev_def.duplicate()
	var duration = ev_def.get("duration", 60)
	
	print("EventManager: Starting event ", ev_def["name"])
	emit_signal("event_started", ev_def["id"], ev_def)
	
	# Notify Player
	var hierarchy_manager = get_node("/root/HierarchyManager")
	if hierarchy_manager:
		# Use HierarchyManager itself as source (hacky but works if source is typed Node/Object)
		# Or find a random pawn to "announce" it?
		# Let's just use a dummy object or pass null if supported, but _escalate_to_player expects Pawn source usually for name.
		# HierarchyManager uses source.name.
		hierarchy_manager._escalate_to_player(self, "UDÁLOST", ev_def["name"] + "\n" + ev_def["description"])
		
		# Apply effects
		hierarchy_manager.recalculate_all_department_stats()
		
	# Start end timer
	# We use a one-shot timer node to avoid issues with SceneTreeTimer if paused (though usually we want pause to stop time)
	var end_timer = Timer.new()
	end_timer.wait_time = duration
	end_timer.one_shot = true
	end_timer.autostart = true
	end_timer.timeout.connect(func(): 
		_end_event()
		end_timer.queue_free()
	)
	add_child(end_timer)

func _end_event() -> void:
	if active_event.is_empty(): return
	
	var event_name = active_event["name"]
	var event_id = active_event["id"]
	
	print("EventManager: Ending event ", event_name)
	emit_signal("event_ended", event_id)
	
	active_event = {} # Clear active event
	
	var hierarchy_manager = get_node("/root/HierarchyManager")
	if hierarchy_manager:
		hierarchy_manager._escalate_to_player(self, "KONEC UDÁLOSTI", "Událost " + event_name + " skončila. Situace se vrací k normálu.")
		hierarchy_manager.recalculate_all_department_stats()

func get_active_effects() -> Dictionary:
	if active_event.is_empty(): return {}
	return active_event.get("effects", {})
