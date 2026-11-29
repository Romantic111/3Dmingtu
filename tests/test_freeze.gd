class_name YXFreezeTests
extends RefCounted
## 里程碑 3 · 冻结完整语义测试。
## 冻结随从（含冲锋）跳过下一次攻击机会后解冻；英雄不能被冻结。


const DatabaseScript = preload("res://scripts/data/card_database.gd")
const RngScript = preload("res://scripts/services/rng_service.gd")
const GameStateScript = preload("res://scripts/engine/game_state.gd")
const TurnMachineScript = preload("res://scripts/engine/turn_machine.gd")
const ConditionScript = preload("res://scripts/resolution/condition_evaluator.gd")
const ActionRegistryScript = preload("res://scripts/resolution/action_registry.gd")
const TriggerScript = preload("res://scripts/resolution/trigger_dispatcher.gd")
const DeathHandlerScript = preload("res://scripts/resolution/death_handler.gd")
const EffectExecutorScript = preload("res://scripts/resolution/effect_executor.gd")
const AttackServiceScript = preload("res://scripts/rules/attack_service.gd")
const AssertScript = preload("res://tests/assert.gd")
const LIBRARY_PATH = "res://data/card_library_v0.1.2.json"

var db: YXCardDatabase


func run() -> int:
	var a = AssertScript.new()
	db = DatabaseScript.load_from_path(LIBRARY_PATH)
	a.check(db.valid, "冻结测试依赖数据层校验通过")
	if not db.valid:
		return a.finish()

	_test_frozen_charge_skips_then_unfreezes(a)
	_test_hero_cannot_be_frozen(a)
	return a.finish()


func _assemble(seed: int) -> Dictionary:
	var rng = RngScript.new()
	rng.set_seed(seed)
	var state = GameStateScript.create([db.get_hero("hero_jisi"), db.get_hero("hero_xiaoyan")], rng)
	var filler = db.get_card("min_youlang")
	for player in state.players:
		for _i in 40:
			player.deck.append(state.make_card(filler, player.player_index, "deck"))
	var machine = TurnMachineScript.new(state)
	machine.start_match(db.get_card("sys_haqi"), 0)
	for _i in 3:
		machine.advance_phase()  # ready->start->draw->main（玩家0）
	var conditions = ConditionScript.new()
	var registry = ActionRegistryScript.new()
	registry.register_builtin_primitives()
	var deaths = DeathHandlerScript.new(state, machine.queue)
	var dispatcher = TriggerScript.new(state, machine.queue, conditions, registry)
	var executor = EffectExecutorScript.new(state, machine.queue, registry, deaths, db)
	deaths.dispatcher = dispatcher
	var attack = AttackServiceScript.new(state, machine.queue, deaths, dispatcher)
	return {
		"state": state, "machine": machine, "registry": registry,
		"dispatcher": dispatcher, "executor": executor, "deaths": deaths, "attack": attack,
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


func _advance_to_player_main(machine: YXTurnMachine, player_index: int) -> void:
	while true:
		machine.advance_phase()
		if machine.state.active_index == player_index and machine.state.phase == "main":
			return


func _test_frozen_charge_skips_then_unfreezes(a) -> void:
	## 冻结冲锋随从：本回合无法攻击（跳过机会）；经过自身回合的清除阶段后解冻；
	## 下个回合恢复攻击能力。
	var env = _assemble(5401)
	var state = env["state"]
	var machine = env["machine"]
	var attack = env["attack"]
	var charger = _spawn(env, "tok_lang_4_4_chongfeng", 0, 0)
	a.check(charger.has_keyword("charge"), "测试随从具备冲锋")
	# 冻结它（模拟被对手冻结）。
	charger.frozen = true
	a.check(not attack.validate_attack(charger, "hero")["ok"], "冻结随从本回合不能攻击")
	a.equal(attack.validate_attack(charger, "hero")["reason"], "该随从被冻结", "冻结禁攻原因正确")

	# 推进：玩家0 main -> end -> cleanup（清除阶段解冻玩家0随从）-> 玩家1 整回合 -> 玩家0 main
	_advance_to_player_main(machine, 0)
	a.check(not charger.frozen, "经过自身回合清除阶段后冻结解除")
	a.check(charger.can_attack_this_turn(), "解冻后随从恢复当回合攻击能力")
	var hero_before = state.players[1].health
	var result = attack.attack(charger, "hero")
	a.check(result["ok"], "解冻后的冲锋随从可以攻击英雄")
	a.equal(state.players[1].health, hero_before - charger.attack, "解冻后攻击造成正确伤害")

	# 冻结状态随回合推进正确记录日志。
	var has_frozen_log = false
	for line in machine.queue.log.lines:
		var parsed = JSON.parse_string(line)
		if parsed is Dictionary and parsed["event"] == "temp_coins_cleared":
			var data = parsed.get("data", {})
			if data is Dictionary and data.has("unfrozen"):
				has_frozen_log = true
	a.check(has_frozen_log, "清除阶段写入解冻日志")


func _test_hero_cannot_be_frozen(a) -> void:
	## 英雄不能被冻结：freeze 动作解析到英雄实体时被忽略，英雄不会获得冻结状态。
	var env = _assemble(5402)
	var state = env["state"]
	var executor = env["executor"]
	var hero = state.players[1]
	# 通过注册表执行 freeze 动作，target 指向敌方英雄。
	var action = {"type": "freeze", "target": "enemy_hero"}
	var context = {"owner_index": 0, "source": null}
	var result = env["registry"].execute(action, context)
	a.check(result is Dictionary, "freeze 动作通过注册表执行")
	a.check((result["frozen"] as Array).is_empty(), "冻结英雄不产生任何冻结目标")
	a.check(hero.get("frozen") == null, "英雄状态不存在 frozen 字段（英雄不可被冻结）")
	a.check(executor.errors.is_empty(), "冻结英雄不产生错误")
