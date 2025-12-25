extends Node

class_name TimeManager

signal hour_changed(hour)
signal minute_changed(minute)
signal day_changed(day)
signal season_changed(season)
signal year_changed(year)

# Constants
const MINUTES_PER_DAY = 1440
const DAYS_PER_SEASON = 15
const DAY_START_HOUR = 6
const NIGHT_START_HOUR = 20

enum Season {
	SPRING,
	SUMMER,
	AUTUMN,
	WINTER
}

# Settings
var game_minutes_per_real_sec: float = 1.0 # 1 real second = 1 game minute

# State
var total_minutes: float = 6 * 60 # Start at 6:00 AM
var year: int = 1
var season: int = Season.SPRING
var day: int = 1
var hour: int = 6
var minute: int = 0

var current_temperature: float = 20.0
var is_night: bool = false

func _ready() -> void:
	# Ensure this runs normally unless paused, but we control pause via Engine.time_scale
	process_mode = Node.PROCESS_MODE_PAUSABLE

func _process(delta: float) -> void:
	# delta is scaled by Engine.time_scale automatically for PAUSABLE nodes
	total_minutes += delta * game_minutes_per_real_sec
	
	var current_day_minutes = int(total_minutes) % MINUTES_PER_DAY
	var new_hour = int(current_day_minutes / 60.0)
	var new_minute = current_day_minutes % 60
	
	# Update hour
	if new_hour != hour:
		hour = new_hour
		emit_signal("hour_changed", hour)
		_check_day_night_phase()
		
	# Update day
	var new_day = 1 + int(total_minutes / MINUTES_PER_DAY)
	if new_day != day:
		day = new_day
		_check_season_change()
		emit_signal("day_changed", day)
		
	if new_minute != minute:
		minute = new_minute
		_update_temperature()
		emit_signal("minute_changed", minute)

func _check_season_change() -> void:
	# Calculate relative day in year
	# If day > DAYS_PER_SEASON * 4 -> New Year
	# This simple logic assumes continuous day count. 
	# If 'day' is total days played:
	
	var day_in_year = (day - 1) % (DAYS_PER_SEASON * 4)
	var new_season = int(day_in_year / float(DAYS_PER_SEASON))
	
	if new_season != season:
		season = new_season
		emit_signal("season_changed", season)
		print("Season changed to: ", Season.keys()[season])
		
	var new_year = 1 + int((day - 1) / float(DAYS_PER_SEASON * 4))
	if new_year != year:
		year = new_year
		emit_signal("year_changed", year)
		print("Happy New Year! Year ", year)

func _update_temperature() -> void:
	# Base temp by season
	var base_temp = 20.0
	match season:
		Season.SPRING: base_temp = 15.0
		Season.SUMMER: base_temp = 25.0
		Season.AUTUMN: base_temp = 10.0
		Season.WINTER: base_temp = -5.0
	
	# Day/Night fluctuation
	var time_fluctuation = 0.0
	if is_night:
		time_fluctuation = -5.0
	else:
		# Peak at noon (12:00)
		var dist_from_noon = abs(hour - 12)
		time_fluctuation = 5.0 - (dist_from_noon * 0.5)
		
	current_temperature = base_temp + time_fluctuation

func get_season_name() -> String:
	match season:
		Season.SPRING: return "Jaro"
		Season.SUMMER: return "Léto"
		Season.AUTUMN: return "Podzim"
		Season.WINTER: return "Zima"
	return "Neznámé"

func get_season_key() -> String:
	return Season.keys()[season]

func get_full_date_string() -> String:
	var day_in_season = 1 + ((day - 1) % DAYS_PER_SEASON)
	return "Rok %d | %s | Den %d | %02d:%02d" % [year, get_season_name(), day_in_season, hour, minute]

func set_time_scale(scale_val: float) -> void:
	Engine.time_scale = scale_val


func _check_day_night_phase() -> void:
	if hour >= NIGHT_START_HOUR or hour < DAY_START_HOUR:
		if not is_night:
			is_night = true
			print("Night has fallen.")
	else:
		if is_night:
			is_night = false
			print("Morning has broken.")

func get_time_string() -> String:
	return "%02d:%02d" % [hour, minute]

func get_daylight_intensity() -> float:
	# Returns 0.0 (Dark) to 1.0 (Bright)
	# Simple curve
	
	if hour >= DAY_START_HOUR and hour < 18:
		# Day
		return 1.0
	elif hour >= 18 and hour < NIGHT_START_HOUR:
		# Dusk (18-20)
		var progress = float(hour - 18) / 2.0
		return 1.0 - (progress * 0.7) # Go down to 0.3
	elif hour >= NIGHT_START_HOUR or hour < 4:
		# Night
		return 0.3 # Not pitch black
	else:
		# Dawn (4-6)
		var progress = float(hour - 4) / 2.0
		return 0.3 + (progress * 0.7)
