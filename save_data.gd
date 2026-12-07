extends RefCounted

const SAVE_PATH := "user://huarongdao_v2.cfg"

var config := ConfigFile.new()


func load_data() -> void:
	config = ConfigFile.new()
	config.load(SAVE_PATH)


func save_data() -> void:
	config.save(SAVE_PATH)


func is_sound_enabled() -> bool:
	return bool(config.get_value("settings", "sound", true))


func set_sound_enabled(enabled: bool) -> void:
	config.set_value("settings", "sound", enabled)
	save_data()


func is_haptics_enabled() -> bool:
	return bool(config.get_value("settings", "haptics", true))


func set_haptics_enabled(enabled: bool) -> void:
	config.set_value("settings", "haptics", enabled)
	save_data()


func get_last_grid_size() -> int:
	var n := int(config.get_value("settings", "grid_size", 5))
	return n if n in [3, 4, 5] else 5


func set_last_grid_size(n: int) -> void:
	config.set_value("settings", "grid_size", n)
	save_data()


func _record_section(n: int, diff_key: String) -> String:
	return "record_%d_%s" % [n, diff_key]


func get_record(n: int, diff_key: String) -> Dictionary:
	var sec := _record_section(n, diff_key)
	return {
		"best_moves": int(config.get_value(sec, "best_moves", 0)),
		"best_time": float(config.get_value(sec, "best_time", 0.0)),
		"wins": int(config.get_value(sec, "wins", 0)),
	}


func record_win(n: int, diff_key: String, moves: int, elapsed_sec: float) -> Dictionary:
	var sec := _record_section(n, diff_key)
	var prev_moves := int(config.get_value(sec, "best_moves", 0))
	var prev_time := float(config.get_value(sec, "best_time", 0.0))
	var wins := int(config.get_value(sec, "wins", 0)) + 1
	var new_best_moves := prev_moves == 0 or moves < prev_moves
	var new_best_time := prev_time <= 0.0 or elapsed_sec < prev_time
	if new_best_moves:
		config.set_value(sec, "best_moves", moves)
	if new_best_time:
		config.set_value(sec, "best_time", elapsed_sec)
	config.set_value(sec, "wins", wins)
	save_data()
	return {
		"new_best_moves": new_best_moves,
		"new_best_time": new_best_time,
		"best_moves": moves if new_best_moves else prev_moves,
		"best_time": elapsed_sec if new_best_time else prev_time,
		"wins": wins,
	}


func is_daily_completed(n: int, date_str: String) -> bool:
	return bool(config.get_value("daily", "%d_%s" % [n, date_str], false))


func mark_daily_completed(n: int, date_str: String) -> void:
	config.set_value("daily", "%d_%s" % [n, date_str], true)
	save_data()


func save_resume(state: Dictionary) -> void:
	if state.is_empty():
		if config.has_section("resume"):
			config.erase_section("resume")
		save_data()
		return
	for k in state.keys():
		config.set_value("resume", str(k), state[k])
	save_data()


func load_resume() -> Dictionary:
	if not config.has_section("resume"):
		return {}
	var board: Variant = config.get_value("resume", "board", [])
	if typeof(board) != TYPE_ARRAY or board.is_empty():
		return {}
	return {
		"grid_size": int(config.get_value("resume", "grid_size", 5)),
		"diff_key": str(config.get_value("resume", "diff_key", "easy")),
		"deal_steps": int(config.get_value("resume", "deal_steps", 16)),
		"is_daily": bool(config.get_value("resume", "is_daily", false)),
		"daily_date": str(config.get_value("resume", "daily_date", "")),
		"board": board,
		"move_count": int(config.get_value("resume", "move_count", 0)),
		"elapsed_sec": float(config.get_value("resume", "elapsed_sec", 0.0)),
		"undo_stack": config.get_value("resume", "undo_stack", []),
	}


func clear_resume() -> void:
	save_resume({})
