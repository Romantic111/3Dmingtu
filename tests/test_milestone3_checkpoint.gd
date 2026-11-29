class_name YXMilestone3CheckpointTests
extends RefCounted
## 里程碑 3 检查点：用真实卡牌 + 测试专用卡具跑通
## 测试④亡语连锁（入场顺序 A 先触发、A 亡语杀 C、C 亡语嵌套）
## 测试⑤复生 vs 亡语顺序（跳过亡语 → 1 血原位复生 → 本回合不能攻击）
## 以及引魂灯战吼召唤魂种 + 魂种死亡链。


const DatabaseScript = preload("res://scripts/data/card_database.gd")
const RngScript = preload("res://scripts/services/rng_service.gd")
const GameStateScript = preload("res://scripts/engine/game_state.gd")
const TurnMachineScript = preload("res://scripts/engine/turn_machine.gd")
const ConditionScript = preload("res://scripts/resolution/condition_evaluator.gd")
const ActionRegistryScript = preload("res://scripts/resolution/action_registry.gd")
const TriggerScript = preload("res://scripts/resolution/trigger_dispatcher.gd")
const DeathHandlerScript = preload("res://scripts/resolution/death_handler.gd")
const EffectExecutorScript = preload("res://scripts/resolution/effect_executor.gd")
const BoardServiceScript = preload("res://scripts/rules/board_service.gd")
const EffectBlockScript = preload("res://scripts/data/effect_block.gd")
const AssertScript = preload("res://tests/assert.gd")
const LIBRARY_PATH = "res://data/card_library_v0.1.2.json"

var db: YXCardDatabase


func run() -> int:
	var a = AssertScript.new()
	db = DatabaseScript.load_from_path(LIBRARY_PATH)
	a.check(db.valid, "里程碑3检查点依赖数据层校验通过")
	if not db.valid:
		return a.finish()

	_test_deathrattle_chain_order_and_nesting(a)
	_test_reborn_after_deathrattle(a)
	_test_yinhundeng_hunzhong_death_chain(a)
	return a.finish()


func _assemble(seed: int) -> Dictionary:
	var rng = RngScript.new()
	rng.set_seed(seed)
	var state = GameStateScript.create([db.get_hero("hero_jisi"), db.get_hero("hero_xiaoyan")], rng)
	var machine = TurnMachineScript.new(state)
	state.active_index = 0
	state.phase = "main"
	var conditions = ConditionScript.new()
	var registry = ActionRegistryScript.new()
	registry.register_builtin_primitives()
	var deaths = DeathHandlerScript.new(state, machine.queue)
	var dispatcher = TriggerScript.new(state, machine.queue, conditions, registry)
	var executor = EffectExecutorScript.new(state, machine.queue, registry, deaths, db)
	deaths.dispatcher = dispatcher
	var board = BoardServiceScript.new(state, machine.queue, dispatcher)
	return {
		"state": state, "machine": machine, "conditions": conditions,
		"registry": registry, "deaths": deaths, "dispatcher": dispatcher,
		"executor": executor, "board": board, "rng": rng,
	}


func _spawn(env: Dictionary, card_id: String, owner: int, slot: int) -> YXMinionState:
	var state = env["state"]
	var def = db.get_card(card_id)
	if def == null:
		def = db.get_token(card_id)
	var minion = YXMinionState.create(def, owner, slot, state.allocate_instance_id())
	minion.card_instance = state.make_card(def, owner, "hand")
	minion.card_instance.zone = "battlefield"
	state.players[owner].battlefield[slot] = minion
	minion.summoning_sick = false
	minion.entered_this_turn = false
	return minion


func _register_deathrattle(env: Dictionary, minion: YXMinionState, source_id: String, actions: Array) -> void:
	## 用测试专用效果块注册亡语监听，entry_order 用实体 instance_id 做精确匹配。
	var effect = EffectBlockScript.from_dict(
		{"trigger": "deathrattle", "actions": actions}, source_id, "minion"
	)
	env["dispatcher"].register_effect(source_id, effect, minion.instance_id)


func _settled_sources(env: Dictionary) -> Array:
	## 按日志顺序返回 deathrattle 真实执行的 source_id。
	var sources: Array = []
	for line in env["machine"].queue.log.lines:
		var parsed = JSON.parse_string(line)
		if parsed is Dictionary and parsed["event"] == "trigger_settled":
			var data = parsed.get("data", {})
			if data is Dictionary and str(data.get("trigger", "")) == "deathrattle":
				sources.append(str(parsed["source_id"]))
	return sources


func _test_deathrattle_chain_order_and_nesting(a) -> void:
	## 测试④：A(入场序1) 与 B(入场序2) 同时死亡，A 先触发；
	## A 亡语打 1 杀死 C(1血)，C 的亡语在死亡阶段内继续嵌套触发。
	var env = _assemble(5501)
	var state = env["state"]
	# A：亡语 damage 1 到所有敌方随从（敌方只有 C，故精确杀死 C）。
	var a_minion = _spawn(env, "min_kuangrexintu", 0, 0)
	_register_deathrattle(env, a_minion, "chain_A", [
		{"type": "damage", "value": 1, "target": "all_enemy_minions"},
	])
	# B：亡语 damage 1 到己方英雄。
	var b_minion = _spawn(env, "min_kuangrexintu", 0, 1)
	_register_deathrattle(env, b_minion, "chain_B", [
		{"type": "damage", "value": 1, "target": "own_hero"},
	])
	# C：敌方 1 血随从，亡语 damage 1 到己方英雄。
	var c_minion = _spawn(env, "min_kuangrexintu", 1, 0)
	c_minion.health = 1
	c_minion.max_health = 1
	_register_deathrattle(env, c_minion, "chain_C", [
		{"type": "damage", "value": 1, "target": "own_hero"},
	])

	a.check(a_minion.instance_id < b_minion.instance_id, "A 入场顺序早于 B")
	a.check(c_minion.is_dead() == false, "C 初始存活")
	var hero0_before = state.players[0].health
	var hero1_before = state.players[1].health

	# A、B 同时死亡，登记后进入统一死亡阶段。
	a_minion.health = 0
	b_minion.health = 0
	env["deaths"].register_death(a_minion)
	env["deaths"].register_death(b_minion)
	env["deaths"].process_deaths()

	# 顺序：A 先 → A 亡语杀 C → C 亡语嵌套 → B（由 instance_id 保证 A 先于 B）。
	var sources = _settled_sources(env)
	a.equal(sources, ["chain_A", "chain_C", "chain_B"],
		"亡语结算顺序为 A→C(嵌套)→B：入场顺序旧到新且衍生死亡立即结算")
	a.check(c_minion.is_dead(), "A 的亡语杀死了 C")
	a.check(c_minion.death_processed, "C 的死亡在同一死亡阶段内被处理")
	a.equal(state.players[1].health, hero1_before - 1, "C 的亡语对玩家1英雄造成 1 点伤害")
	a.equal(state.players[0].health, hero0_before - 1, "B 的亡语对玩家0英雄造成 1 点伤害")
	a.check(env["deaths"].errors.is_empty(), "亡语连锁无死亡处理器错误")
	a.check(env["dispatcher"].errors.is_empty(), "亡语连锁无分发器错误")

	var has_reborn_log = false
	for line in env["machine"].queue.log.lines:
		if line.contains("minion_died") and line.contains("deathrattle_executed\":true"):
			has_reborn_log = true
	a.check(has_reborn_log, "带亡语的死亡写入 deathrattle_executed:true 日志")


func _test_reborn_after_deathrattle(a) -> void:
	## 测试⑤：带亡语+复生的随从死亡 → 跳过亡语 → 1 血原位复生 → 本回合不能攻击。
	var env = _assemble(5502)
	var state = env["state"]
	var minion = _spawn(env, "min_kuangrexintu", 0, 3)
	minion.reborn = true
	minion.reborn_used = false
	_register_deathrattle(env, minion, "reborn_source", [
		{"type": "damage", "value": 1, "target": "own_hero"},
	])
	var hero_before = state.players[0].health
	minion.health = 0
	env["deaths"].register_death(minion)
	env["deaths"].process_deaths()

	# 首次死亡的复生跳过亡语。
	a.equal(state.players[0].health, hero_before, "首次死亡复生时不触发亡语")
	a.equal(minion.health, 1, "复生后随从为 1 血")
	a.not_null(state.players[0].battlefield[3], "复生随从回到原位 3")
	a.check(minion.summoning_sick, "复生体本回合不能攻击（召唤失调）")

	# 日志只出现复生。
	var deathrattle_index := -1
	var reborn_index := -1
	var index := 0
	for line in env["machine"].queue.log.lines:
		var parsed = JSON.parse_string(line)
		if parsed is Dictionary:
			if parsed["event"] == "trigger_settled" and str(parsed["source_id"]) == "reborn_source":
				deathrattle_index = index
			elif parsed["event"] == "minion_reborn":
				reborn_index = index
		index += 1
	a.check(deathrattle_index < 0 and reborn_index >= 0, "首次复生只写入复生日志")


func _test_yinhundeng_hunzhong_death_chain(a) -> void:
	## 引魂灯战吼召唤魂种（全场成长），魂种死亡后进入弃牌堆不触发亡语，
	## 且不影响战吼来源引魂灯的正常结算。
	var env = _assemble(5503)
	var state = env["state"]
	var yinhundeng_def = db.get_card("min_yinhundeng")
	var instance = state.make_card(yinhundeng_def, 0, "hand")
	var result = env["board"].summon(instance, 0, {})
	a.check(result["ok"], "引魂灯入场成功")

	var hunzhong: YXMinionState = null
	for minion in state.players[0].battlefield:
		if minion is YXMinionState and minion.card_def.id == "tok_hunzhong":
			hunzhong = minion
	a.not_null(hunzhong, "引魂灯战吼召唤出魂种")
	a.equal(hunzhong.attack, 1, "第 1 个魂种为 1/1")

	# 魂种死亡进入统一死亡阶段；无亡语，直接归弃。
	var discard_before = state.players[0].discard.size()
	hunzhong.health = 0
	env["deaths"].register_death(hunzhong)
	env["deaths"].process_deaths()
	a.equal(state.players[0].discard.size(), discard_before + 1, "魂种死亡后进入弃牌堆")
	a.equal(state.players[0].battlefield[hunzhong.slot], null, "魂种死亡后移出战场")

	var has_hunzhong_death = false
	for line in env["machine"].queue.log.lines:
		var parsed = JSON.parse_string(line)
		if parsed is Dictionary and parsed["event"] == "minion_died":
			if str(parsed["source_id"]) == "tok_hunzhong":
				has_hunzhong_death = true
	a.check(has_hunzhong_death, "魂种死亡写入统一日志")
	a.check(env["deaths"].errors.is_empty(), "魂种死亡链无错误")
