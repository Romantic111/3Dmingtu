class_name YXMatchHistoryService
extends RefCounted
## 玩家历史战绩与胜率统计服务（按账号隔离，持久化至 user://match_history.json）。

const DEFAULT_PATH := "user://match_history.json"
const MAX_RECORDS_PER_ACCOUNT := 200

var storage_path: String = DEFAULT_PATH
var _records_by_user: Dictionary = {} # username -> Array[Dictionary]


static func load_from_path(path: String = DEFAULT_PATH) -> RefCounted:
	var service := new()
	service.storage_path = path
	service._load()
	return service


func record_match(raw_username: String, entry: Dictionary) -> bool:
	var user_key := _user_key(raw_username)
	var list: Array = _records_by_user.get(user_key, [])
	var record := {
		"timestamp": str(entry.get("timestamp", Time.get_datetime_string_from_system(false, true))),
		"mode": str(entry.get("mode", "local")),
		"player_hero_id": str(entry.get("player_hero_id", "")),
		"player_hero_name": str(entry.get("player_hero_name", "")),
		"opponent_hero_id": str(entry.get("opponent_hero_id", "")),
		"opponent_hero_name": str(entry.get("opponent_hero_name", "")),
		"result": str(entry.get("result", "draw")), # "win" | "loss" | "draw"
		"turns": int(entry.get("turns", 0)),
	}
	list.push_front(record)
	if list.size() > MAX_RECORDS_PER_ACCOUNT:
		list.resize(MAX_RECORDS_PER_ACCOUNT)
	_records_by_user[user_key] = list
	return _save()


func get_records(raw_username: String, limit: int = 50) -> Array:
	var list: Array = _records_by_user.get(_user_key(raw_username), [])
	if limit <= 0 or list.size() <= limit:
		return list.duplicate(true)
	return list.slice(0, limit).duplicate(true)


func get_summary(raw_username: String) -> Dictionary:
	var list: Array = _records_by_user.get(_user_key(raw_username), [])
	var wins := 0
	var losses := 0
	var draws := 0
	for item in list:
		if not item is Dictionary:
			continue
		match str(item.get("result", "")):
			"win":
				wins += 1
			"loss":
				losses += 1
			_:
				draws += 1
	var total := wins + losses + draws
	var win_rate := (float(wins) * 100.0 / float(total)) if total > 0 else 0.0
	return {
		"total": total,
		"wins": wins,
		"losses": losses,
		"draws": draws,
		"win_rate": win_rate,
	}


func get_hero_stats(raw_username: String) -> Array:
	var list: Array = _records_by_user.get(_user_key(raw_username), [])
	var by_hero: Dictionary = {}
	for item in list:
		if not item is Dictionary:
			continue
		var hero_id := str(item.get("player_hero_id", ""))
		if hero_id.is_empty():
			continue
		if not by_hero.has(hero_id):
			by_hero[hero_id] = {
				"hero_id": hero_id,
				"hero_name": str(item.get("player_hero_name", hero_id)),
				"total": 0,
				"wins": 0,
				"losses": 0,
				"draws": 0,
				"win_rate": 0.0,
			}
		var stat: Dictionary = by_hero[hero_id]
		stat["total"] = int(stat["total"]) + 1
		match str(item.get("result", "")):
			"win":
				stat["wins"] = int(stat["wins"]) + 1
			"loss":
				stat["losses"] = int(stat["losses"]) + 1
			_:
				stat["draws"] = int(stat["draws"]) + 1
	var result: Array = []
	for hero_id in by_hero.keys():
		var stat: Dictionary = by_hero[hero_id]
		var total := int(stat["total"])
		stat["win_rate"] = (float(stat["wins"]) * 100.0 / float(total)) if total > 0 else 0.0
		result.append(stat)
	result.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["total"]) != int(b["total"]):
			return int(a["total"]) > int(b["total"])
		if not is_equal_approx(float(a["win_rate"]), float(b["win_rate"])):
			return float(a["win_rate"]) > float(b["win_rate"])
		return str(a["hero_id"]) < str(b["hero_id"])
	)
	return result


func _user_key(raw_username: String) -> String:
	var clean := raw_username.strip_edges().to_lower()
	return clean if not clean.is_empty() else "guest"


func _fallback_path() -> String:
	return OS.get_executable_path().get_base_dir().path_join("yixue_data").path_join("match_history.json")


func _load() -> void:
	_records_by_user.clear()
	var read_path := storage_path
	if not FileAccess.file_exists(read_path):
		var fb := _fallback_path()
		if storage_path == DEFAULT_PATH and FileAccess.file_exists(fb):
			read_path = fb
			storage_path = fb
		else:
			return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(read_path))
	if not parsed is Dictionary:
		return
	var raw: Variant = parsed.get("records_by_user", {})
	if raw is Dictionary:
		for key in raw.keys():
			if raw[key] is Array:
				_records_by_user[str(key)] = (raw[key] as Array).duplicate(true)


func _save() -> bool:
	var text := JSON.stringify({
		"version": "1.0",
		"records_by_user": _records_by_user,
	}, "\t")
	if _write_text(storage_path, text):
		return true
	if storage_path == DEFAULT_PATH:
		var fb := _fallback_path()
		if _write_text(fb, text):
			storage_path = fb
			return true
	return false


func _write_text(path: String, text: String) -> bool:
	var abs_path := ProjectSettings.globalize_path(path)
	var dir_path := abs_path.get_base_dir()
	if not dir_path.is_empty():
		DirAccess.make_dir_recursive_absolute(dir_path)
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		file = FileAccess.open(abs_path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(text)
	file.close()
	return true
