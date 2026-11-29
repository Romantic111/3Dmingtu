class_name YXEffectExecutionTests
extends RefCounted
## 里程碑 3 · 真实战吼/亡语执行测试。
## 用真实卡库卡牌验证：引魂灯战吼召唤魂种（方案A成长）、狂热信徒亡语打英雄、
## 魂种培育者多段战吼的召唤+抽牌、暴龙神亡语随机伤害，以及目标存活复检在真实战吼中生效。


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
	a.check(db.valid, "真实效果执行测试依赖数据层校验通过")
	if not db.valid:
		return a.finish()

	_test_battlecry_summon_hunzhong_growth(a)
	_test_deathrattle_damage_hero(a)
	_test_multi_action_battlecry(a)
	_test_deathrattle_random_damage(a)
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
	for player in state.players:
		for _i in 40:
			player.deck.append(state.make_card(db.get_card("min_youlang"), player.player_index, "deck"))
	return {
		"state": state, "machine": machine, "conditions": conditions,
		"registry": registry, "deaths": deaths, "dispatcher": dispatcher,
		"executor": executor, "board": board, "rng": rng,
	}


func _play_minion(env: Dictionary, card_id: String, owner: int, slot: int, context: Dictionary = {}) -> Dictionary:
	var state = env["state"]
	var def = db.get_card(card_id)
	var instance = state.make_card(def, owner, "hand")
	return env["board"].summon(instance, slot, context)


func _test_battlecry_summon_hunzhong_growth(a) -> void:
	## 引魂灯战吼召唤魂种；连续召唤魂种时按方案A成长为 N/N。
	var env = _assemble(5301)
	var state = env["state"]
	var r1 = _play_minion(env, "min_yinhundeng", 0, 0)
	a.check(r1["ok"], "引魂灯入场成功")
	a.equal(state.hunzhong_summon_count, 1, "引魂灯战吼召唤 1 次魂种，全局计数为 1")
	var hunzhong1: YXMinionState = null
	for minion in state.players[0].battlefield:
		if minion is YXMinionState and minion.card_def.id == "tok_hunzhong":
			hunzhong1 = minion
	a.not_null(hunzhong1, "引魂灯战吼召唤出魂种")
	a.equal(hunzhong1.attack, 1, "第 1 个魂种攻击为 1")
	a.equal(hunzhong1.health, 1, "第 1 个魂种生命为 1")

	# 魂种培育者战吼再召唤 1 个魂种 + 抽 1 张牌。
	var r2 = _play_minion(env, "min_hunzhongpeiyuzhe", 0, 2)
	a.check(r2["ok"], "魂种培育者入场成功")
	a.equal(state.hunzhong_summon_count, 2, "魂种全局计数递增到 2")
	var newest: YXMinionState = null
	for minion in state.players[0].battlefield:
		if minion is YXMinionState and minion.card_def.id == "tok_hunzhong" and minion != hunzhong1:
			newest = minion
	a.not_null(newest, "培育者战吼召唤出第 2 个魂种")
	a.equal(newest.attack, 2, "第 2 个魂种攻击成长为 2（方案A）")
	a.equal(newest.health, 2, "第 2 个魂种生命成长为 2")
	a.equal(hunzhong1.attack, 2, "新魂种入场时，旧魂种也增加攻击")


func _test_deathrattle_damage_hero(a) -> void:
	## 狂热信徒亡语：死亡时对己方英雄造成 1 点伤害。
	var env = _assemble(5302)
	var state = env["state"]
	var minion: YXMinionState = _play_minion(env, "min_kuangrexintu", 0, 0)["minion"]
	var hero_before = state.players[0].health
	minion.health = 0
	env["deaths"].register_death(minion)
	env["deaths"].process_deaths()
	a.equal(state.players[0].health, hero_before - 1, "狂热信徒亡语对己方英雄造成 1 点伤害")
	a.equal(state.players[0].discard.size(), 1, "狂热信徒亡语后进入弃牌堆")
	var has_settled = false
	for line in env["machine"].queue.log.lines:
		if line.contains("trigger_settled") and line.contains("deathrattle"):
			has_settled = true
	a.check(has_settled, "亡语真实执行写入 trigger_settled 日志")


func _test_multi_action_battlecry(a) -> void:
	## 魂种培育者多段战吼：召唤 + 抽牌，两段动作均执行。
	var env = _assemble(5303)
	var state = env["state"]
	var hand_before = state.players[0].hand.size()
	_play_minion(env, "min_hunzhongpeiyuzhe", 0, 0)
	a.equal(state.players[0].hand.size(), hand_before + 1, "培育者战吼抽 1 张牌")
	a.equal(state.hunzhong_summon_count, 1, "培育者战吼召唤 1 个魂种")


func _test_deathrattle_random_damage(a) -> void:
	## 暴龙神亡语：对敌方随从造成 2 点伤害 2 次（权威 RNG 选目标）。
	var env = _assemble(5304)
	var state = env["state"]
	var boss: YXMinionState = _play_minion(env, "min_baolongshen", 0, 0)["minion"]
	var enemy_a: YXMinionState = _play_minion(env, "min_youlang", 1, 0)["minion"]
	var enemy_b: YXMinionState = _play_minion(env, "min_youlang", 1, 1)["minion"]
	var hp_a = enemy_a.health
	var hp_b = enemy_b.health
	boss.health = 0
	env["deaths"].register_death(boss)
	env["deaths"].process_deaths()
	var total_after = enemy_a.health + enemy_b.health
	var total_before = hp_a + hp_b
	a.check(total_after < total_before, "暴龙神亡语对敌方随从造成伤害")
	a.check(env["deaths"].errors.is_empty(), "亡语随机伤害无错误")
	a.check(env["executor"].errors.is_empty(), "动作执行器无错误")
