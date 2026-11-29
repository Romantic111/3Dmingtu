class_name YXLimitService
extends RefCounted
## 限次服务，支持两种模型：
## 1. 每实体独立计数：相同关键词/效果在不同实体上各自计数；
## 2. 同名共享计数：shared_by_name=true 时，同名实体共享同一个计数器。


var _turn_counts: Dictionary = {}
var _game_counts: Dictionary = {}


func can_trigger(
	service_key: String,
	entity_id: String,
	entity_name: String,
	limit: Dictionary
) -> bool:
	## 判断本次触发是否仍处于限次内。limit 为空时视为不限次。
	if limit.is_empty():
		return true
	var counter_key := _counter_key(service_key, entity_id, entity_name, limit)
	var count := current_count(service_key, entity_id, entity_name, limit)
	return count < int(limit.get("count", 0)) and not counter_key.is_empty()


func consume(
	service_key: String,
	entity_id: String,
	entity_name: String,
	limit: Dictionary
) -> int:
	## 消耗一次次数并返回消耗后的计数；超限时不消耗并返回 -1。
	if limit.is_empty():
		return 0
	if not can_trigger(service_key, entity_id, entity_name, limit):
		return -1
	var store := _store_for(limit)
	var counter_key := _counter_key(service_key, entity_id, entity_name, limit)
	var next_count := int(store.get(counter_key, 0)) + 1
	store[counter_key] = next_count
	return next_count


func current_count(
	service_key: String,
	entity_id: String,
	entity_name: String,
	limit: Dictionary
) -> int:
	if limit.is_empty():
		return 0
	var store := _store_for(limit)
	var counter_key := _counter_key(service_key, entity_id, entity_name, limit)
	return int(store.get(counter_key, 0))


func remaining(
	service_key: String,
	entity_id: String,
	entity_name: String,
	limit: Dictionary
) -> int:
	if limit.is_empty():
		return -1
	return int(limit.get("count", 0)) - current_count(service_key, entity_id, entity_name, limit)


func reset_turn() -> void:
	## 回合切换时只清除 per=turn 的计数；per=game 保留。
	_turn_counts.clear()


func _store_for(limit: Dictionary) -> Dictionary:
	var period := str(limit.get("per", "turn"))
	if period == "game":
		return _game_counts
	return _turn_counts


func _counter_key(service_key: String, entity_id: String, entity_name: String, limit: Dictionary) -> String:
	## shared_by_name=true 时用名称共享；否则用实体 ID 独立。
	var period := str(limit.get("per", "turn"))
	var owner_key := entity_name if bool(limit.get("shared_by_name", false)) else entity_id
	if owner_key.is_empty():
		return ""
	return "%s|%s|%s" % [service_key, period, owner_key]
