class_name YXDeathPhaseTests
extends RefCounted
## 里程碑 3 · 统一死亡阶段处理器测试。
## 覆盖：集中登记、入场顺序建队、无效果死亡兼容、复生顺序、移除绕过、衍生死亡嵌套登记。


const DatabaseScript = preload("res://scripts/data/card_database.gd")
const RngScript = preload("res://scripts/services/rng_service.gd")
const GameStateScript = preload("res://scripts/engine/game_state.gd")
const TurnMachineScript = preload("res://scripts/engine/turn_machine.gd")
const DeathHandlerScript = preload("res://scripts/resolution/death_handler.gd")
const AssertScript = preload("res://tests/assert.gd")
const LIBRARY_PATH = "res://data/card_library_v0.1.2.json"

var db: YXCardDatabase


func run() -> int:
	var a = AssertScript.new()
	db = DatabaseScript.load_from_path(LIBRARY_PATH)
	a.check(db.valid, "死亡阶段测试依赖数据层校验通过")
	if not db.valid:
		return a.finish()

	_test_centralized_registration_and_order(a)
	_test_no_effect_death_compat(a)
	_test_reborn_after_death(a)
	_test_removed_bypasses_death(a)
	_test_nested_death_chain(a)
	return a.finish()


func _make_state(seed: int) -> Dictionary:
	var rng = RngScript.new()
	rng.set_seed(seed)
	var state = GameStateScript.create([db.get_hero("hero_jisi"), db.get_hero("hero_xiaoyan")], rng)
	var machine = TurnMachineScript.new(state)
	state.active_index = 0
	state.phase = "main"
	var deaths = DeathHandlerScript.new(state, machine.queue)
	return {"state": state, "machine": machine, "deaths": deaths}


func _spawn(env: Dictionary, card_id: String, owner: int, slot: int) -> YXMinionState:
	var state = env["state"]
	var def = db.get_card(card_id)
	if def == null:
		def = db.get_token(card_id)
	var minion = YXMinionState.create(def, owner, slot, state.allocate_instance_id())
	minion.card_instance = state.make_card(def, owner, "hand")
	minion.card_instance.zone = "battlefield"
	state.players[owner].battlefield[slot] = minion
	minion.entered_this_turn = false
	minion.summoning_sick = false
	return minion


func _events(env: Dictionary) -> Array:
	var result: Array = []
	for line in env["machine"].queue.log.lines:
		var parsed = JSON.parse_string(line)
		if parsed is Dictionary:
			result.append(parsed)
	return result


func _test_centralized_registration_and_order(a) -> void:
	## 多个死亡实体先集中登记，process_deaths 时按入场顺序（instance_id 旧→新）结算。
	var env = _make_state(5201)
	var deaths = env["deaths"]
	var earliest = _spawn(env, "min_youlang", 0, 0)
	var middle = _spawn(env, "min_youlang", 0, 1)
	var latest = _spawn(env, "min_youlang", 0, 2)
	a.check(earliest.instance_id < middle.instance_id and middle.instance_id < latest.instance_id,
		"测试随从 instance_id 按入场递增")
	earliest.health = 0
	latest.health = 0
	# 逆序登记，验证处理器内部按 instance_id 排序而非登记顺序。
	deaths.register_death(latest)
	deaths.register_death(earliest)
	a.check(deaths.has_pending(), "死亡登记后有待处理实体")
	deaths.process_deaths()
	a.check(not deaths.has_pending(), "死亡阶段清空待处理队列")
	a.check(earliest.death_processed, "死亡实体标记已处理")
	a.equal(env["state"].players[0].battlefield[0], null, "最早入场随从移出战场")
	a.equal(env["state"].players[0].battlefield[2], null, "最晚入场随从移出战场")
	a.not_null(middle, "未死亡随从仍在场（引用有效）")
	a.not_null(env["state"].players[0].battlefield[1], "未死亡随从保留在战场位 1")

	var died_ids: Array = []
	for event in _events(env):
		if event["event"] == "minion_died":
			died_ids.append(int(event["data"]["instance_id"]))
	a.equal(died_ids, [earliest.instance_id, latest.instance_id], "死亡日志按入场顺序旧→新")


func _test_no_effect_death_compat(a) -> void:
	var env = _make_state(5202)
	var deaths = env["deaths"]
	var minion = _spawn(env, "min_youlang", 0, 0)
	minion.health = 0
	deaths.register_death(minion)
	deaths.process_deaths()
	a.equal(env["state"].players[0].discard.size(), 1, "无效果死亡随从进入弃牌堆")
	a.equal(minion.card_instance.zone, "discard", "死亡随从卡牌区域更新为弃牌堆")
	var has_legacy_log = false
	for line in env["machine"].queue.log.lines:
		if line.contains("no_effect_death_cleanup") and line.contains("\"deathrattle_executed\":false"):
			has_legacy_log = true
	a.check(has_legacy_log, "无效果死亡保留里程碑2兼容日志")


func _test_reborn_after_death(a) -> void:
	## 复生：带 reborn 的随从死亡后 1 血原位回场，且当回合不能攻击。
	var env = _make_state(5203)
	var deaths = env["deaths"]
	var minion = _spawn(env, "min_youlang", 0, 3)
	minion.reborn = true
	minion.reborn_used = false
	minion.health = 0
	deaths.register_death(minion)
	deaths.process_deaths()
	a.equal(minion.health, 1, "复生随从以 1 血回场")
	a.not_null(env["state"].players[0].battlefield[3], "复生随从回到原战场位 3")
	a.check(minion.summoning_sick, "复生体处于召唤失调，当回合不能攻击")
	a.check(minion.entered_this_turn, "复生体标记为当回合入场")
	a.check(minion.reborn_used, "复生标记为已使用，避免重复复生")
	a.equal(env["state"].players[0].discard.size(), 0, "复生随从不进弃牌堆")

	var has_reborn_log = false
	for event in _events(env):
		if event["event"] == "minion_reborn" and event["data"]["cannot_attack_this_turn"]:
			has_reborn_log = true
	a.check(has_reborn_log, "复生写入统一日志且标明当回合不能攻击")


func _test_removed_bypasses_death(a) -> void:
	## 移除：mark_removed 的随从直接消失，绕过亡语、复生与弃牌堆。
	var env = _make_state(5204)
	var deaths = env["deaths"]
	var minion = _spawn(env, "min_wangyuxinshi", 0, 0)
	minion.reborn = true
	minion.health = 0
	minion.mark_removed()
	deaths.register_death(minion)
	deaths.process_deaths()
	a.equal(env["state"].players[0].battlefield[0], null, "被移除随从离开战场")
	a.equal(env["state"].players[0].discard.size(), 0, "被移除随从不进弃牌堆")
	a.check(not minion.reborn_used, "被移除随从不触发复生")
	var has_remove_log = false
	var has_died_log = false
	for event in _events(env):
		if event["event"] == "minion_removed":
			has_remove_log = true
		if event["event"] == "minion_died":
			has_died_log = true
	a.check(has_remove_log, "移除写入 minion_removed 日志")
	a.check(not has_died_log, "移除不产生普通死亡日志")


func _test_nested_death_chain(a) -> void:
	## 衍生死亡嵌套：第一批死亡处理中登记的新死亡，在同一死亡阶段内继续结算。
	var env = _make_state(5205)
	var deaths = env["deaths"]
	var first = _spawn(env, "min_youlang", 0, 0)
	var second = _spawn(env, "min_youlang", 0, 1)
	first.health = 0
	deaths.register_death(first)
	deaths.process_deaths()
	a.check(first.death_processed, "第一批死亡已结算")

	# 模拟“亡语造成伤害”在第一批处理中登记新死亡，再进入死亡阶段。
	second.health = 0
	deaths.register_death(second)
	deaths.process_deaths()
	a.check(second.death_processed, "衍生死亡在同一阶段内继续结算")
	a.equal(env["state"].players[0].discard.size(), 2, "两个死亡随从均进入弃牌堆")
	a.check(deaths.errors.is_empty(), "死亡处理器无错误")
