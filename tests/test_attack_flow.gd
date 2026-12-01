class_name YXAttackFlowTests
extends RefCounted
## 随从完整攻击流程测试。
## 英雄作为攻击发起方暂不开放；带效果随从同样允许攻击并进入统一死亡流程。


const DatabaseScript = preload("res://scripts/data/card_database.gd")
const RngScript = preload("res://scripts/services/rng_service.gd")
const GameStateScript = preload("res://scripts/engine/game_state.gd")
const TurnMachineScript = preload("res://scripts/engine/turn_machine.gd")
const BoardServiceScript = preload("res://scripts/rules/board_service.gd")
const AttackServiceScript = preload("res://scripts/rules/attack_service.gd")
const DeathHandlerScript = preload("res://scripts/resolution/death_handler.gd")
const AssertScript = preload("res://tests/assert.gd")
const LIBRARY_PATH = "res://data/card_library_v0.1.2.json"

var db: YXCardDatabase


func run() -> int:
	var a = AssertScript.new()
	db = DatabaseScript.load_from_path(LIBRARY_PATH)
	a.check(db.valid, "攻击流程测试依赖数据层校验通过")
	if not db.valid:
		return a.finish()

	_test_summoning_sickness_and_once_per_turn(a)
	_test_mutual_minion_damage_and_death_cleanup(a)
	_test_taunt_and_stealth_target_legality(a)
	_test_flying_rush_charge(a)
	_test_charge_rush_combo_priority(a)
	_test_attack_atomic_victory_boundary(a)
	_test_hero_attack_not_open_and_effect_minion_attack(a)
	return a.finish()


func _make_battle(seed: int) -> Dictionary:
	var rng = RngScript.new()
	rng.set_seed(seed)
	var state = GameStateScript.create([db.get_hero("hero_jisi"), db.get_hero("hero_xiaoyan")], rng)
	var filler = db.get_card("min_youlang")
	for player in state.players:
		for _index in 40:
			player.deck.append(state.make_card(filler, player.player_index, "deck"))
	var machine = TurnMachineScript.new(state)
	machine.start_match(db.get_card("sys_haqi"), 0)
	for _index in 3:
		machine.advance_phase()
	var board = BoardServiceScript.new(state, machine.queue)
	var deaths = DeathHandlerScript.new(state, machine.queue)
	var attack = AttackServiceScript.new(state, machine.queue, deaths)
	return {"state": state, "machine": machine, "board": board, "attack": attack, "deaths": deaths}


func _advance_to_player_main(machine: YXTurnMachine, player_index: int) -> void:
	## 从当前玩家主体阶段推进到指定玩家下一回合主体阶段。
	while true:
		machine.advance_phase()
		if machine.state.active_index == player_index and machine.state.phase == "main":
			return


func _summon(board: YXBoardService, state: YXGameState, card_id: String, owner: int, slot: int) -> YXMinionState:
	var card = db.get_card(card_id)
	if card == null:
		card = db.get_token(card_id)
	var instance = state.make_card(card, owner, "hand")
	var result = board.summon(instance, slot, {"owner_index": owner})
	assert(bool(result["ok"]), "测试召唤失败：" + card_id)
	return result["minion"]


func _test_summoning_sickness_and_once_per_turn(a) -> void:
	var battle = _make_battle(5101)
	var state = battle["state"]
	var machine = battle["machine"]
	var attack = battle["attack"]
	var attacker = _summon(battle["board"], state, "min_youlang", 0, 0)
	a.check(attacker.summoning_sick, "新召唤随从处于召唤失调")
	var sick_result = attack.validate_attack(attacker, "hero")
	a.check(not sick_result["ok"], "召唤失调随从不能攻击")
	a.equal(sick_result["reason"], "召唤失调，本回合不能攻击", "召唤失调禁攻原因正确")
	a.equal(state.players[0].minions_played_this_turn, 1, "召唤计入本回合随从入场数")

	_advance_to_player_main(machine, 0)
	a.check(not attacker.summoning_sick, "下一回合开始解除召唤失调")
	a.equal(attacker.attacks_this_turn, 0, "新回合重置攻击次数")
	var hero_before = state.players[1].health
	var first_attack = attack.attack(attacker, "hero")
	a.check(first_attack["ok"], "无嘲讽时随从可以攻击英雄")
	a.equal(state.players[1].health, hero_before - attacker.attack, "英雄受到随从攻击伤害")
	a.equal(attacker.attacks_this_turn, 1, "随从本回合已攻击一次")
	var second_attack = attack.attack(attacker, "hero")
	a.check(not second_attack["ok"], "同一随从每回合只能攻击一次")
	a.equal(second_attack["reason"], "该随从本回合已攻击", "重复攻击禁攻原因正确")
	a.check(attack.errors.is_empty(), "攻击服务无错误")


func _test_mutual_minion_damage_and_death_cleanup(a) -> void:
	var battle = _make_battle(5102)
	var state = battle["state"]
	var machine = battle["machine"]
	var attack = battle["attack"]
	var attacker = _summon(battle["board"], state, "min_youlang", 0, 0)
	var defender = _summon(battle["board"], state, "min_youlang", 1, 0)
	_advance_to_player_main(machine, 0)
	var result = attack.attack(attacker, "minion", 0)
	a.check(result["ok"], "无效果随从可以互相攻击")
	a.check(attacker.is_dead(), "攻击者受到反击伤害死亡")
	a.check(defender.is_dead(), "防守者受到攻击伤害死亡")
	a.check(state.players[0].battlefield[0] == null, "死亡攻击者移出战场")
	a.check(state.players[1].battlefield[0] == null, "死亡防守者移出战场")
	a.equal(state.players[0].discard.size(), 1, "死亡攻击者进入弃牌堆")
	a.equal(state.players[1].discard.size(), 1, "死亡防守者进入弃牌堆")
	var has_death_log = false
	var has_no_deathrattle_log = false
	for line in machine.queue.log.lines:
		if line.contains("minion_died"):
			has_death_log = true
		if line.contains("\"deathrattle_executed\":false"):
			has_no_deathrattle_log = true
	a.check(has_death_log, "随从死亡写入统一日志")
	a.check(has_no_deathrattle_log, "无效果随从死亡不执行亡语")


func _test_taunt_and_stealth_target_legality(a) -> void:
	var battle = _make_battle(5103)
	var state = battle["state"]
	var machine = battle["machine"]
	var attack = battle["attack"]
	var attacker = _summon(battle["board"], state, "min_youlang", 0, 0)
	var normal = _summon(battle["board"], state, "min_youlang", 1, 0)
	var taunt = _summon(battle["board"], state, "tok_xiong_taunt", 1, 1)
	_advance_to_player_main(machine, 0)
	var attack_normal = attack.validate_attack(attacker, "minion", 0)
	a.check(not attack_normal["ok"], "存在嘲讽时不能攻击非嘲讽随从")
	a.equal(attack_normal["reason"], "必须先攻击嘲讽随从", "嘲讽限制原因正确")
	var attack_hero = attack.validate_attack(attacker, "hero")
	a.check(not attack_hero["ok"], "存在嘲讽时不能直接攻击英雄")
	var attack_taunt = attack.attack(attacker, "minion", 1)
	a.check(attack_taunt["ok"], "可以攻击嘲讽随从")
	a.check(taunt.is_dead(), "嘲讽随从受到攻击死亡")
	a.equal(attacker.health, 1, "新版幼狼受到1点反击后仍存活")

	# 潜行目标不能被指向性攻击。
	var battle2 = _make_battle(5104)
	var state2 = battle2["state"]
	var machine2 = battle2["machine"]
	var attack2 = battle2["attack"]
	var attacker2 = _summon(battle2["board"], state2, "min_youlang", 0, 0)
	var stealth_target = _summon(battle2["board"], state2, "min_youlang", 1, 0)
	stealth_target.stealth = true
	_advance_to_player_main(machine2, 0)
	var stealth_result = attack2.validate_attack(attacker2, "minion", 0)
	a.check(not stealth_result["ok"], "不能攻击潜行随从")
	a.equal(stealth_result["reason"], "不能攻击潜行随从", "潜行禁攻原因正确")

	# 潜行使嘲讽无效：潜行的嘲讽随从不计入嘲讽限制。
	var stealth_taunt = _summon(battle2["board"], state2, "tok_xiong_taunt", 1, 1)
	stealth_taunt.stealth = true
	var hero_result = attack2.validate_attack(attacker2, "hero")
	a.check(hero_result["ok"], "潜行嘲讽不产生嘲讽限制")


func _test_flying_rush_charge(a) -> void:
	var battle = _make_battle(5105)
	var state = battle["state"]
	var machine = battle["machine"]
	var attack = battle["attack"]
	var attacker = _summon(battle["board"], state, "min_youlang", 0, 0)
	var taunt = _summon(battle["board"], state, "tok_xiong_taunt", 1, 0)
	_advance_to_player_main(machine, 0)
	a.check(not attack.validate_attack(attacker, "hero")["ok"], "普通随从被嘲讽限制")
	attacker.keywords.append("flying")
	a.check(attack.validate_attack(attacker, "hero")["ok"], "飞行随从可以越过嘲讽攻击英雄")
	var flying_attack = attack.attack(attacker, "hero")
	a.check(flying_attack["ok"], "飞行攻击英雄执行成功")
	a.check(not taunt.is_dead(), "飞行攻击不处理嘲讽随从")

	var rush_battle = _make_battle(5106)
	var rush_state = rush_battle["state"]
	var rush_attack = rush_battle["attack"]
	var rush_minion = _summon(rush_battle["board"], rush_state, "tok_lang_3_2_tuxi", 0, 0)
	a.check(not rush_attack.validate_attack(rush_minion, "hero")["ok"], "突袭随从入场当回合不能攻击英雄")
	var rush_target = _summon(rush_battle["board"], rush_state, "min_youlang", 1, 0)
	a.check(rush_attack.validate_attack(rush_minion, "minion", 0)["ok"], "突袭随从入场当回合可以攻击随从")
	var rush_result = rush_attack.attack(rush_minion, "minion", 0)
	a.check(rush_result["ok"], "突袭攻击随从执行成功")

	var charge_battle = _make_battle(5107)
	var charge_state = charge_battle["state"]
	var charge_attack = charge_battle["attack"]
	var charge_minion = _summon(charge_battle["board"], charge_state, "tok_lang_4_4_chongfeng", 0, 0)
	a.check(charge_attack.validate_attack(charge_minion, "hero")["ok"], "冲锋随从入场当回合可以攻击英雄")
	var charge_result = charge_attack.attack(charge_minion, "hero")
	a.check(charge_result["ok"], "冲锋攻击英雄执行成功")


func _test_charge_rush_combo_priority(a) -> void:
	## 设计裁定：冲锋优先于突袭。同时具备 charge+rush 的随从入场当回合
	## 应被当作冲锋随从处理，可直接攻击英雄。
	var battle = _make_battle(5110)
	var state = battle["state"]
	var attack = battle["attack"]
	# 用冲锋狼测试卡具，手动追加 rush 关键词构造双关键词随从。
	var combo = _summon(battle["board"], state, "tok_lang_4_4_chongfeng", 0, 0)
	a.check(combo.has_keyword("charge"), "双关键词测试卡具具备 charge")
	combo.keywords.append("rush")
	a.check(combo.has_keyword("rush"), "双关键词测试卡具追加 rush")
	var hero_before = state.players[1].health
	var result = attack.validate_attack(combo, "hero")
	a.check(result["ok"], "冲锋+突袭组合入场当回合可攻击英雄（冲锋优先豁免）")
	var attack_result = attack.attack(combo, "hero")
	a.check(attack_result["ok"], "冲锋+突袭组合攻击英雄执行成功")
	a.equal(state.players[1].health, hero_before - combo.attack, "双关键词攻击对英雄造成正确伤害")

	# 对照组：仅突袭、无冲锋时仍不能攻击英雄。
	var rush_battle = _make_battle(5111)
	var rush_state = rush_battle["state"]
	var rush_attack = rush_battle["attack"]
	var rush_only = _summon(rush_battle["board"], rush_state, "tok_lang_3_2_tuxi", 0, 0)
	a.check(not rush_attack.validate_attack(rush_only, "hero")["ok"], "仅突袭随从入场当回合仍不能攻击英雄")


func _test_attack_atomic_victory_boundary(a) -> void:
	var battle = _make_battle(5108)
	var state = battle["state"]
	var machine = battle["machine"]
	var attack = battle["attack"]
	var attacker = _summon(battle["board"], state, "min_youlang", 0, 0)
	state.players[1].health = 1
	_advance_to_player_main(machine, 0)
	var result = attack.attack(attacker, "hero")
	a.check(result["ok"], "致命攻击指令本身执行成功")
	a.check(state.game_over, "英雄生命归零后对局结束")
	a.equal(state.winner_index, 0, "攻击方获胜")
	a.equal(state.phase, "game_over", "胜负在原子边界后标记阶段")
	a.check(not machine.queue.has_pending(), "致命攻击后事件队列清空")
	var events: Array = []
	for line in machine.queue.log.lines:
		var parsed = JSON.parse_string(line)
		if parsed is Dictionary:
			events.append(parsed["event"])
	a.check(events.has("attack_declared"), "攻击声明写入日志")
	a.check(events.has("hero_damaged"), "英雄受伤写入日志")
	a.equal(events[events.size() - 1], "atomic_end", "攻击原子结束后才检查胜负")


func _test_hero_attack_not_open_and_effect_minion_attack(a) -> void:
	var battle = _make_battle(5109)
	var state = battle["state"]
	var attack = battle["attack"]
	var hero_result = attack.hero_attack(0, "hero")
	a.check(not hero_result["ok"], "英雄攻击暂不开放")
	a.equal(hero_result["reason"], "英雄无法攻击该目标", "英雄没有攻击力时禁止攻击")

	var effect_minion = _summon(battle["board"], state, "min_shenyuanxiaogui", 0, 0)
	effect_minion.summoning_sick = false
	var guard_result = attack.validate_attack(effect_minion, "hero")
	a.check(guard_result["ok"], "带效果随从同样可以发起攻击")
	var legal_targets = attack.legal_targets(effect_minion)
	a.check(legal_targets.any(func(target): return target["type"] == "hero"), "效果随从具有合法英雄攻击目标")
