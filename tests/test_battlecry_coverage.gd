class_name YXBattlecryCoverageTests
extends RefCounted
## 问题单1 · 全量战吼审计。
## 目标：
## 1) 遍历卡库全部 68 张可收集随从，按动作类型归档战吼，断言每个出现的动作都有处理器；
## 2) 八类战吼（伤害/召唤/发现/抽牌/增益/抉择/条件分支/复合动作）每类至少一张真实生效；
## 3) 覆盖本次回归的发现战吼（哈莫雷特）端到端：打出→发现候选→选牌→手牌+1 且来源正确；
## 4) 条件类给出正反两例；发现候选池为空时不得静默吞掉。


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
const DiscoverScript = preload("res://scripts/rules/discover_service.gd")
const ChoiceScript = preload("res://scripts/rules/choice_service.gd")
const ControllerScript = preload("res://scripts/engine/match_controller.gd")
const ActionSequenceScript = preload("res://scripts/resolution/action_sequence.gd")
const AssertScript = preload("res://tests/assert.gd")
const LIBRARY_PATH = "res://data/card_library_v0.1.2.json"

var db: YXCardDatabase


func run() -> int:
	var a = AssertScript.new()
	db = DatabaseScript.load_from_path(LIBRARY_PATH)
	a.check(db.valid, "全量战吼审计依赖数据层校验通过")
	if not db.valid:
		return a.finish()

	_test_full_battlecry_audit(a)
	_test_discover_battlecry_end_to_end(a)
	_test_discover_pool_errors_are_not_silent(a)
	_test_discover_mirror_filter(a)
	_test_summon_category(a)
	_test_draw_category(a)
	_test_damage_category(a)
	_test_buff_and_effect_target(a)
	_test_condition_positive_and_negative(a)
	_test_choose_one_category(a)
	_test_composite_category(a)
	_test_extra_battlecry_effects(a)
	_test_skill_modifier_consumption(a)
	return a.finish()


# ---------------------------------------------------------------------------
# 装配助手
# ---------------------------------------------------------------------------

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
	executor.discover = DiscoverScript.new()
	executor.choice = ChoiceScript.new(conditions)
	deaths.dispatcher = dispatcher
	var board = BoardServiceScript.new(state, machine.queue, dispatcher)
	for player in state.players:
		for _i in 12:
			player.deck.append(state.make_card(db.get_card("min_youlang"), player.player_index, "deck"))
	return {
		"state": state, "machine": machine, "conditions": conditions,
		"registry": registry, "deaths": deaths, "dispatcher": dispatcher,
		"executor": executor, "board": board, "rng": rng,
	}


func _play(env: Dictionary, card_id: String, owner: int, slot: int, context: Dictionary = {}) -> Dictionary:
	var state = env["state"]
	var instance = state.make_card(db.get_card(card_id), owner, "hand")
	var merged := context.duplicate(true)
	merged["owner_index"] = owner
	return env["board"].summon(instance, slot, merged)


func _minions_of(env: Dictionary, owner: int) -> Array:
	var result: Array = []
	for minion in env["state"].players[owner].battlefield:
		if minion is YXMinionState and not minion.is_dead() and not minion.removed:
			result.append(minion)
	return result


func _find_minion(env: Dictionary, owner: int, card_id: String) -> YXMinionState:
	for minion in _minions_of(env, owner):
		if minion.card_def.id == card_id:
			return minion
	return null


func _collectible_minions() -> Array:
	var result: Array = []
	for def in db.cards.values():
		if def.card_type == "minion" and def.collectible:
			result.append(def)
	return result


func _make_controller(seed: int, hero_a: String = "hero_jisi", hero_b: String = "hero_xiaoyan") -> Dictionary:
	var controller = ControllerScript.new(db)
	var deck_a: Array = []
	var deck_b: Array = []
	for _i in 12:
		deck_a.append("min_youlang")
		deck_b.append("min_youlang")
	var ok = controller.start_match([hero_a, hero_b], [deck_a, deck_b], seed, 0, false)
	return {"controller": controller, "ok": ok}


func _give_card(controller: YXMatchController, card_id: String, player: int = 0) -> int:
	var card = controller.state.make_card(db.get_card(card_id), player, "hand")
	controller.state.players[player].hand.append(card)
	return card.instance_id


func _grant_coins(controller: YXMatchController, player: int, amount: int) -> void:
	controller.state.players[player].current_coins = amount
	controller.state.players[player].coin_cap = amount


# ---------------------------------------------------------------------------
# 1. 全量审计：68 张随从 → 动作类型 → 处理器覆盖与类别抽样
# ---------------------------------------------------------------------------

func _test_full_battlecry_audit(a) -> void:
	var env = _assemble(6001)
	var registry: YXActionRegistry = env["registry"]
	var minions := _collectible_minions()
	a.equal(minions.size(), 146, "卡库可收集随从总数为146")

	var categories := {
		"damage": [], "summon": [], "discover": [], "draw": [],
		"buff": [], "choose": [], "conditional": [], "composite": [], "other": [],
	}
	var missing: Array = []
	var battlecry_cards := 0
	var battlecry_actions := 0
	var no_battlecry: Array = []
	var action_types: Dictionary = {}
	for def in minions:
		var effects: Array = []
		for effect in def.effects:
			if effect.trigger == "battlecry":
				effects.append(effect)
		if effects.is_empty():
			no_battlecry.append(def.id)
			continue
		battlecry_cards += 1
		var card_types: Dictionary = {}
		var card_action_count := 0
		var conditional := false
		for effect in effects:
			_collect_action_types(effect.actions, card_types)
			_collect_action_types(effect.else_actions, card_types)
			card_action_count += effect.actions.size() + effect.else_actions.size()
			if effect.condition is Dictionary and not effect.condition.is_empty():
				conditional = true
		for action_type in card_types.keys():
			action_types[action_type] = int(action_types.get(action_type, 0)) + 1
			battlecry_actions += 1
			if not registry.has_handler(str(action_type)):
				missing.append(def.id + ":" + str(action_type))
			categories[_category_for(str(action_type))].append(def.id)
		if conditional:
			categories["conditional"].append(def.id)
		if card_action_count >= 2:
			categories["composite"].append(def.id)

	a.equal(battlecry_cards, 93, "带战吼的随从共93张")
	a.equal(battlecry_cards + no_battlecry.size(), minions.size(), "战吼审计覆盖全部可构筑随从")
	a.equal(missing.size(), 0, "所有战吼动作类型均有已注册处理器（缺口：%s）" % str(missing))
	a.check(battlecry_actions > 0, "战吼动作实例统计非空")
	for key in ["damage", "summon", "discover", "draw", "buff", "choose", "conditional", "composite"]:
		a.check(not categories[key].is_empty(), "战吼类别「%s」至少有一张卡" % key)
	# 本次回归的哈莫雷特必须落在发现类，且发现类包含 2 张（哈莫雷特/大祭司）。
	a.check(categories["discover"].has("min_hamuleite"), "哈莫雷特被归档为发现类战吼")
	# 二次扫描：嵌套动作（then/options）也不得漏注册。
	var nested_missing: Array = []
	for def in minions:
		for effect in def.effects:
			if effect.trigger != "battlecry":
				continue
			_collect_nested_missing(def.id, effect.actions, registry, nested_missing)
			_collect_nested_missing(def.id, effect.else_actions, registry, nested_missing)
	a.equal(nested_missing.size(), 0, "战吼嵌套动作均有处理器（缺口：%s）" % str(nested_missing))


func _collect_action_types(actions: Array, into: Dictionary) -> void:
	for action in actions:
		if not action is Dictionary:
			continue
		into[str(action.get("type", ""))] = true
		_collect_action_types(action.get("then", []), into)
		for option in action.get("options", []):
			if option is Array:
				_collect_action_types(option, into)
			elif option is Dictionary:
				_collect_action_types([option], into)


func _collect_nested_missing(card_id: String, actions: Array, registry: YXActionRegistry, missing: Array) -> void:
	for action in actions:
		if not action is Dictionary:
			continue
		var action_type := str(action.get("type", ""))
		if not registry.has_handler(action_type):
			missing.append(card_id + ":" + action_type)
		_collect_nested_missing(card_id, action.get("then", []), registry, missing)
		for option in action.get("options", []):
			if option is Array:
				_collect_nested_missing(card_id, option, registry, missing)
			elif option is Dictionary:
				_collect_nested_missing(card_id, [option], registry, missing)


func _category_for(action_type: String) -> String:
	match action_type:
		"damage", "damage_random", "destroy":
			return "damage"
		"summon":
			return "summon"
		"discover", "discover_mirror":
			return "discover"
		"draw":
			return "draw"
		"buff", "heal", "gain_armor", "gain_keyword", "set_stat", "double_stats", "mark", "equip":
			return "buff"
		"choose_one", "choose_mode_upgrade", "repeat_first_choose_effect_this_turn":
			return "choose"
		_:
			return "other"


# ---------------------------------------------------------------------------
# 2. 发现战吼端到端（回归主问题）
# ---------------------------------------------------------------------------

func _test_discover_battlecry_end_to_end(a) -> void:
	var env := _make_controller(6201)
	var controller: YXMatchController = env["controller"]
	a.check(bool(env["ok"]), "发现战吼端到端对局启动成功")
	if not bool(env["ok"]):
		return
	_grant_coins(controller, 0, 10)
	var iid := _give_card(controller, "min_hamuleite")
	var hand_before := controller.state.players[0].hand.size()
	var played := controller.issue_command({
		"type": "play_card", "player": 0, "instance_id": iid, "slot": 0,
	})
	a.check(bool(played.get("ok", false)), "哈莫雷特打出成功：%s" % str(played.get("reason", "")))
	a.equal(controller.executor.errors.size(), 0, "哈莫雷特战吼执行无引擎错误")
	var view := controller.get_view(0)
	var pending: Dictionary = view.get("pending_interaction", {})
	a.equal(str(pending.get("kind", "")), "discover", "哈莫雷特战吼挂起发现交互")
	var candidates: Array = pending.get("candidates", [])
	a.check(candidates.size() > 0 and candidates.size() <= 3, "发现候选数量在 1~3 之间")
	var all_dragon_minions := true
	for candidate in candidates:
		if str(candidate.get("card_type", "")) != "minion" or str(candidate.get("tribe", "")) != "dragon":
			all_dragon_minions = false
	a.check(all_dragon_minions, "发现候选全部为龙族随从（来源正确）")
	a.equal(controller.state.players[0].hand.size(), hand_before - 1, "选牌前手牌为打出后数量（-1）")
	var picked := controller.issue_command({"type": "discover_pick", "player": 0, "index": 0})
	a.check(bool(picked.get("ok", false)), "发现候选选择成功")
	a.equal(controller.state.players[0].hand.size(), hand_before, "发现后手牌 +1")
	var gained = controller.state.players[0].hand[controller.state.players[0].hand.size() - 1]
	a.equal(gained.card_def.card_type, "minion", "发现的牌是随从牌")
	a.equal(gained.card_def.tribe, "dragon", "发现的牌来源种族为龙")
	a.equal(str(view.get("pending_interaction", {}).get("kind", "")), "discover", "视角层正确暴露发现交互")
	var settled := false
	for line in controller.machine.queue.log.lines:
		if line.contains("trigger_settled") and line.contains("battlecry"):
			settled = true
	a.check(settled, "发现战吼写入 trigger_settled 日志")


func _test_discover_pool_errors_are_not_silent(a) -> void:
	var env = _assemble(6202)
	var executor: YXEffectExecutor = env["executor"]
	var result: Dictionary = env["registry"].execute({
		"type": "discover",
		"pool": {"source": "collectible", "filter": {"tribe": "undead", "type": "minion", "cost": 99}},
		"send": "hand",
	}, {"owner_index": 0, "source_id": "test"})
	a.check(not bool(result.get("ok", true)), "候选池为空时发现动作返回失败")
	a.has_error_containing(executor.errors, "发现候选池为空", "候选池为空写入执行器错误，不静默吞掉")
	var logged := false
	for line in env["machine"].queue.log.lines:
		if line.contains("discover_empty"):
			logged = true
	a.check(logged, "候选池为空发出 discover_empty 事件")


func _test_discover_mirror_filter(a) -> void:
	var env = _assemble(6203)
	var state = env["state"]
	state.players[0].deck.clear()
	state.players[0].deck.append(state.make_card(db.get_card("min_shengzheyanlong"), 0, "deck"))
	state.players[0].deck.append(state.make_card(db.get_card("min_hamuleite"), 0, "deck"))
	state.players[0].deck.append(state.make_card(db.get_card("min_siwangzhiyi"), 0, "deck"))
	var result: Dictionary = _play(env, "min_dajisi", 0, 0)
	a.check(bool(result.get("ok", false)), "大祭司入场成功")
	var pending: Dictionary = env["executor"].pending_interaction
	a.equal(str(pending.get("kind", "")), "discover", "大祭司战吼挂起发现交互")
	var candidates: Array = pending.get("candidates", [])
	a.check(candidates.size() > 0, "大祭司发现候选非空")
	var all_within_cost := true
	for candidate in candidates:
		var def: YXCardDef = candidate if candidate is YXCardDef else null
		if def == null or def.cost > 3:
			all_within_cost = false
	a.check(all_within_cost, "大祭司发现候选均满足费用≤3的卡池过滤")
	a.equal(pending.get("cost_delta"), 1, "大祭司的镜像加费1")


# ---------------------------------------------------------------------------
# 3. 召唤 / 抽牌
# ---------------------------------------------------------------------------

func _test_summon_category(a) -> void:
	var env = _assemble(6301)
	_play(env, "min_yinhundeng", 0, 0)
	a.equal(_minions_of(env, 0).size(), 2, "引魂灯战吼后战场 +1（本体+魂种）")
	var hunzhong: YXMinionState = _find_minion(env, 0, "tok_hunzhong")
	a.not_null(hunzhong, "引魂灯召唤出魂种")
	a.equal(hunzhong.attack, 1, "魂种攻击为 1")
	a.equal(hunzhong.health, 1, "魂种生命为 1")

	_play(env, "min_yanghunren", 0, 2)
	_play(env, "min_hundengshouwangzhe", 0, 4)
	var taunt_token: YXMinionState = null
	for minion in _minions_of(env, 0):
		if minion.card_def.id == "tok_hunzhong" and minion.has_keyword("taunt"):
			taunt_token = minion
	a.not_null(taunt_token, "魂灯守望者召唤的魂种获得嘲讽")

	var env2 = _assemble(6302)
	env2["state"].players[0].choose_cards_played_this_turn = 1
	_play(env2, "min_baishouzhuwang", 0, 0)
	var wolves := 0
	var wolf_stats_ok := true
	for minion in _minions_of(env2, 0):
		if minion.card_def.id == "tok_lang_2_2":
			wolves += 1
			if minion.attack != 3 or minion.health != 3:
				wolf_stats_ok = false
	a.equal(wolves, 2, "百兽之王战吼召唤两只狼")
	a.check(wolf_stats_ok, "百兽之王在打出一张抉择牌后召唤两个3/3狼")


func _test_draw_category(a) -> void:
	var env = _assemble(6303)
	var hand_before: int = env["state"].players[0].hand.size()
	_play(env, "min_hunzhongpeiyuzhe", 0, 0)
	a.equal(env["state"].players[0].hand.size(), hand_before + 1, "魂种培育者战吼抽 1 张牌")
	a.equal(_minions_of(env, 0).size(), 2, "魂种培育者战吼同时召唤 1 个魂种")

	# 音龙安宇：抽到龙族牌时费用 -1。
	var env2 = _assemble(6304)
	var state2 = env2["state"]
	state2.players[0].deck.clear()
	state2.players[0].deck.append(state2.make_card(db.get_card("min_youlang"), 0, "deck"))
	state2.players[0].deck.append(state2.make_card(db.get_card("min_shengzheyanlong"), 0, "deck"))
	var hand2_before: int = state2.players[0].hand.size()
	_play(env2, "min_yinlonganyu", 0, 0)
	a.equal(state2.players[0].hand.size(), hand2_before + 1, "音龙安宇战吼抽 1 张牌")
	var drawn = state2.players[0].hand[state2.players[0].hand.size() - 1]
	a.equal(drawn.card_def.id, "min_shengzheyanlong", "音龙安宇抽到牌库顶的龙族牌")
	a.equal(drawn.card_def.tribe, "dragon", "抽到的牌种族为龙")
	a.equal(drawn.card_def.cost, 2, "抽到的龙族牌费用减少 1（3→2）")

	# 反面：抽到非龙族牌时不减费。
	var env3 = _assemble(6305)
	var state3 = env3["state"]
	state3.players[0].deck.clear()
	state3.players[0].deck.append(state3.make_card(db.get_card("min_shengzheyanlong"), 0, "deck"))
	state3.players[0].deck.append(state3.make_card(db.get_card("min_youlang"), 0, "deck"))
	_play(env3, "min_yinlonganyu", 0, 0)
	var non_dragon = state3.players[0].hand[state3.players[0].hand.size() - 1]
	a.equal(non_dragon.card_def.cost, 1, "抽到非龙族牌时费用不减少（幼狼 1 费）")


# ---------------------------------------------------------------------------
# 4. 伤害 / 增益
# ---------------------------------------------------------------------------

func _test_damage_category(a) -> void:
	var env = _assemble(6401)
	var enemy: YXMinionState = _play(env, "min_v2_grave_crawler", 1, 0)["minion"]
	var hp_before: int = enemy.health
	_play(env, "min_huoyanjingling", 0, 0, {"chosen": enemy})
	a.check(enemy.is_dead(), "火焰精灵战吼击杀 1 血随从（前 %d）" % hp_before)
	a.equal(_minions_of(env, 1).size(), 0, "被击杀的敌方随从离开战场")

	var env2 = _assemble(6402)
	var hero_before: int = env2["state"].players[0].health
	_play(env2, "min_shenyuanxiaogui", 0, 0)
	a.equal(env2["state"].players[0].health, hero_before - 1, "深渊小鬼战吼对己方英雄造成 1 点伤害")


func _test_buff_and_effect_target(a) -> void:
	var env = _assemble(6501)
	var other_dragon: YXMinionState = _play(env, "min_shengzheyanlong", 0, 1)["minion"]
	var atk_before: int = other_dragon.attack
	_play(env, "min_sandaihuolongwang", 0, 0)
	a.equal(other_dragon.attack, atk_before + 1, "三代火龙王战吼通过 effect_target 增益其他龙族 +1 攻击")
	var itself: YXMinionState = _find_minion(env, 0, "min_sandaihuolongwang")
	a.equal(itself.attack, 4, "三代火龙王不增益自己")

	var env2 = _assemble(6502)
	var friendly_dragon: YXMinionState = _play(env2, "min_shengzheyanlong", 0, 1)["minion"]
	var atk2_before: int = friendly_dragon.attack
	_play(env2, "min_fengyinlong", 0, 0, {"chosen": friendly_dragon})
	a.equal(friendly_dragon.attack, atk2_before + 1, "风吟龙战吼增益选定友方龙 +1 攻击")


# ---------------------------------------------------------------------------
# 5. 条件分支（正反两例）
# ---------------------------------------------------------------------------

func _test_condition_positive_and_negative(a) -> void:
	# 祭坛守卫：本回合未使用技能 / 已使用技能。
	var env_neg = _assemble(6601)
	var neg: YXMinionState = _play(env_neg, "min_jitanshouwei", 0, 0)["minion"]
	a.equal(neg.attack, 3, "祭坛守卫条件不满足：攻击保持 3")
	a.equal(neg.health, 5, "祭坛守卫条件不满足：生命保持 5")

	var env_pos = _assemble(6602)
	env_pos["state"].players[0].hero_power_used_this_turn = true
	var pos: YXMinionState = _play(env_pos, "min_jitanshouwei", 0, 0)["minion"]
	a.equal(pos.attack, 4, "祭坛守卫条件满足：攻击 +1")
	a.equal(pos.health, 6, "祭坛守卫条件满足：生命 +1")

	# 荒野幼狼：本回合未使用抉择牌 / 已使用抉择牌。
	var env_wolf_neg = _assemble(6603)
	var wolf_neg: YXMinionState = _play(env_wolf_neg, "min_huangyeyoulang", 0, 0)["minion"]
	a.equal(wolf_neg.attack, 1, "荒野幼狼条件不满足：攻击保持 1")
	a.equal(wolf_neg.health, 2, "荒野幼狼未看到抉择牌时保持2血")

	var env_wolf_pos = _assemble(6604)
	var wolf_pos: YXMinionState = _play(env_wolf_pos, "min_huangyeyoulang", 0, 0)["minion"]
	env_wolf_pos["executor"].minion_event("friendly_choice_played", 0)
	env_wolf_pos["executor"].minion_event("friendly_choice_played", 0)
	a.equal(wolf_pos.attack, 2, "荒野幼狼条件满足：攻击 +1")
	a.equal(wolf_pos.health, 3, "荒野幼狼每实例只成长一次")


# ---------------------------------------------------------------------------
# 6. 抉择
# ---------------------------------------------------------------------------

func _test_choose_one_category(a) -> void:
	var env = _assemble(6701)
	var result: Dictionary = _play(env, "min_shuangmianyouxia", 0, 0)
	a.check(bool(result.get("ok", false)), "双面游侠入场成功")
	var pending: Dictionary = env["executor"].pending_interaction
	a.equal(str(pending.get("kind", "")), "choice", "双面游侠战吼挂起抉择交互")
	a.equal(pending.get("options", []).size(), 2, "双面游侠提供两个抉择分支")
	var minion: YXMinionState = env["state"].players[0].battlefield[0]
	a.equal(minion.attack, 2, "抉择未选前属性不变（攻击 2）")
	a.equal(minion.health, 3, "抉择未选前保持3血")

	# 通过控制器完成一次真实选择。
	var ctrl_env := _make_controller(6702)
	var controller: YXMatchController = ctrl_env["controller"]
	_grant_coins(controller, 0, 10)
	var iid := _give_card(controller, "min_shuangmianyouxia")
	controller.issue_command({"type": "play_card", "player": 0, "instance_id": iid, "slot": 0})
	var view := controller.get_view(0)
	a.equal(str(view.get("pending_interaction", {}).get("kind", "")), "choice", "控制器视角暴露抉择交互")
	var pick := controller.issue_command({"type": "choice_pick", "player": 0, "index": 0})
	a.check(bool(pick.get("ok", false)), "抉择分支选择成功")
	var played_minion: YXMinionState = controller.state.players[0].battlefield[0]
	a.equal(played_minion.attack, 4, "攻击分支本回合+2攻")
	a.equal(played_minion.health, 3, "选择攻击分支后生命不变")
	a.check(played_minion.has_keyword("rush"), "攻击分支获得突袭")


# ---------------------------------------------------------------------------
# 7. 复合动作
# ---------------------------------------------------------------------------

func _test_composite_category(a) -> void:
	# 炎帝：造成 6 点伤害，每造成 1 点伤害获得 +1/+1。
	var env = _assemble(6801)
	var enemy_hero: YXPlayerState = env["state"].players[1]
	var hp_before: int = enemy_hero.health
	var emperor: YXMinionState = _play(env, "min_yandi", 0, 0, {"chosen": enemy_hero})["minion"]
	a.equal(enemy_hero.health, hp_before - 6, "炎帝战吼造成 6 点伤害")
	a.equal(emperor.attack, 12, "炎帝按造成伤害获得 +6 攻击（6→12）")
	a.equal(emperor.health, 12, "炎帝按造成伤害获得 +6 生命（6→12）")

	# 火焰领主：造成 4 点伤害，若击杀则获得 +2/+2。
	var env2 = _assemble(6802)
	var victim: YXMinionState = _play(env2, "min_youlang", 1, 0)["minion"]
	var lord: YXMinionState = _play(env2, "min_huoyanlingzhu", 0, 0, {"chosen": victim})["minion"]
	a.check(victim.is_dead(), "火焰领主战吼击杀 1 血随从")
	a.equal(lord.attack, 7, "火焰领主触发 if_kill：攻击 5→7")
	a.equal(lord.health, 8, "火焰领主触发 if_kill：生命 6→8")

	# 圣主：对所有敌方随从造成 2 点伤害，每消灭一个 +1/+1。
	var env3 = _assemble(6803)
	_play(env3, "min_v2_grave_crawler", 1, 0)
	_play(env3, "min_v2_grave_crawler", 1, 1)
	var saint: YXMinionState = _play(env3, "min_shengzhu", 0, 0)["minion"]
	a.equal(_minions_of(env3, 1).size(), 0, "圣主战吼消灭两个敌方随从")
	a.equal(saint.attack, 9, "圣主按击杀数获得 +2 攻击（7→9）")
	a.equal(saint.health, 9, "圣主按击杀数获得 +2 生命（7→9）")

	# 死亡之翼：消灭所有随从，弃掉己方手牌。
	var env4 = _assemble(6804)
	_play(env4, "min_youlang", 1, 0)
	env4["state"].players[0].hand.append(env4["state"].make_card(db.get_card("min_youlang"), 0, "hand"))
	env4["state"].players[0].hand.append(env4["state"].make_card(db.get_card("min_youlang"), 0, "hand"))
	_play(env4, "min_siwangzhiyi", 0, 0)
	a.equal(_minions_of(env4, 0).size(), 0, "死亡之翼战吼消灭己方全部随从（含自身）")
	a.equal(_minions_of(env4, 1).size(), 0, "死亡之翼战吼消灭敌方全部随从")
	a.equal(env4["state"].players[0].hand.size(), 0, "死亡之翼战吼弃掉己方手牌")
	a.check(env4["state"].players[0].discard.size() >= 2, "弃掉的手牌进入弃牌堆")


# ---------------------------------------------------------------------------
# 8. 其余战吼动作（关键词/标记/装备/软性修正）
# ---------------------------------------------------------------------------

func _test_extra_battlecry_effects(a) -> void:
	# 夜煞：场上有其他龙时获得潜行。
	var env = _assemble(6901)
	_play(env, "min_shengzheyanlong", 0, 1)
	var yesha: YXMinionState = _play(env, "min_yesha", 0, 0)["minion"]
	a.check(yesha.stealth, "夜煞满足条件后获得潜行标记")
	a.check(yesha.has_keyword("stealth"), "夜煞关键词包含 stealth")

	var env2 = _assemble(6902)
	var yesha_neg: YXMinionState = _play(env2, "min_yesha", 0, 0)["minion"]
	a.check(not yesha_neg.stealth, "夜煞无其他龙时条件不满足，不获得潜行")

	# 赏金发布员：标记所有其他随从。
	var env3 = _assemble(6903)
	var own_other: YXMinionState = _play(env3, "min_youlang", 0, 1)["minion"]
	var enemy: YXMinionState = _play(env3, "min_youlang", 1, 0)["minion"]
	var bounty: YXMinionState = _play(env3, "min_shangjinfabuyuan", 0, 0)["minion"]
	var marks: Dictionary = env3["state"].players[0].beast_bounties
	a.check(not marks.has(own_other.instance_id), "赏金发布员不标记友方随从")
	a.check(marks.has(enemy.instance_id), "赏金发布员标记敌方随从")
	a.check(not marks.has(bounty.instance_id), "赏金发布员不标记自己")

	# 均衡之主：友方随从属性对称（空场满足）时装备均衡之剪。
	var env4 = _assemble(6904)
	_play(env4, "min_youlang", 0, 1)
	_play(env4, "min_junhengzhusait", 0, 0)
	a.not_null(env4["state"].players[0].equipment, "均衡之主战吼装备均衡之剪")
	if env4["state"].players[0].equipment != null:
		a.equal(env4["state"].players[0].equipment.card_def.id, "equip_junhengzhijian", "装备来源为均衡之剪")

	# 火灵学徒 / 星祈侍从：下一技能修正。
	var env5 = _assemble(6905)
	env5["state"].players[0].spell_schools_this_turn["fire"] = true
	_play(env5, "min_huolingxuetu", 0, 0)
	a.equal(env5["state"].players[0].next_skill_damage_bonus, 1, "火灵学徒战吼使下一技能伤害 +1")
	_play(env5, "min_xingqishicong", 0, 1)
	a.equal(env5["state"].players[0].next_skill_cost_delta, -1, "星祈侍从战吼使下一技能费用 -1")

	# 荒野之主：抉择模式升级标记。
	var env6 = _assemble(6906)
	_play(env6, "min_huangyezhu", 0, 0)
	var modifier: Dictionary = env6["state"].players[0].choose_mode_modifier
	a.equal(str(modifier.get("mode", "")), "do_both_sequential", "荒野之主设置为先执行一项再执行另一项")
	a.equal(str(modifier.get("scope", "")), "this_game", "荒野之主的抉择升级持续整局")


# ---------------------------------------------------------------------------
# 9. 技能修正的真实消费 & 荒野祭司重复抉择
# ---------------------------------------------------------------------------

func _test_skill_modifier_consumption(a) -> void:
	# 火灵学徒 → 炎焱造成 2 点而非 1 点，并在结算后清空加成。
	var env := _make_controller(7001, "hero_xiaoyan", "hero_jisi")
	var controller: YXMatchController = env["controller"]
	_grant_coins(controller, 0, 10)
	controller.issue_command({"type": "play_card", "player": 0, "instance_id": _give_card(controller, "spl_huoxing"),
		"chosen": {"type": "hero", "player": 1}})
	var iid := _give_card(controller, "min_huolingxuetu")
	controller.issue_command({"type": "play_card", "player": 0, "instance_id": iid, "slot": 0})
	a.equal(controller.state.players[0].next_skill_damage_bonus, 1, "火灵学徒加成已挂起")
	var enemy_card = controller.state.make_card(db.get_card("min_shengzheyanlong"), 1, "battlefield")
	controller.board.summon(enemy_card, 0, {"owner_index": 1})
	var enemy_minion: YXMinionState = controller.state.players[1].battlefield[0]
	var hp_before: int = enemy_minion.health
	var used := controller.issue_command({"type": "hero_power", "player": 0, "chosen": null})
	a.check(bool(used.get("ok", false)), "火灵学徒在场时使用技能成功")
	a.equal(enemy_minion.health, hp_before - 2, "炎焱伤害由 1 提升为 2")
	a.equal(controller.state.players[0].next_skill_damage_bonus, 0, "下一技能伤害加成使用后清空")

	# 星祈侍从 → 技能费用 2→1。
	var env2 := _make_controller(7002, "hero_xiaoyan", "hero_jisi")
	var controller2: YXMatchController = env2["controller"]
	_grant_coins(controller2, 0, 10)
	var iid2 := _give_card(controller2, "min_xingqishicong")
	controller2.issue_command({"type": "play_card", "player": 0, "instance_id": iid2, "slot": 0})
	a.equal(controller2.get_view(0)["players"][0]["hero_power_cost"], 1, "星祈侍从使技能费用展示为 1")
	var used2 := controller2.issue_command({"type": "hero_power", "player": 0})
	a.check(bool(used2.get("ok", false)), "星祈侍从在场时使用技能成功")
	a.equal(int(used2.get("cost", -1)), 1, "技能实际支付 1 费")
	a.equal(controller2.state.players[0].next_skill_cost_delta, 0, "下一技能费用修正使用后清空")

	# 荒野之主 + 双面游侠：一次抉择执行两个分支；荒野祭司重复首个抉择。
	var env3 := _make_controller(7003)
	var controller3: YXMatchController = env3["controller"]
	_grant_coins(controller3, 0, 20)
	var iid3 := _give_card(controller3, "min_huangyezhu")
	controller3.issue_command({"type": "play_card", "player": 0, "instance_id": iid3, "slot": 0})
	var iid4 := _give_card(controller3, "min_shuangmianyouxia")
	controller3.issue_command({"type": "play_card", "player": 0, "instance_id": iid4, "slot": 1})
	controller3.issue_command({"type": "choice_pick", "player": 0, "index": 0})
	var ranger: YXMinionState = controller3.state.players[0].battlefield[1]
	a.equal(ranger.attack, 4, "荒野之主使抉择执行+2攻分支")
	a.equal(ranger.health, 5, "荒野之主使抉择执行+2血分支")
	var iid5 := _give_card(controller3, "min_huangyejisi")
	controller3.issue_command({"type": "play_card", "player": 0, "instance_id": iid5, "slot": 2})
	var priest: YXMinionState = controller3.state.players[0].battlefield[2]
	a.equal(priest.attack, 4, "重复原牌效果未改变祭司身材")
	a.equal(ranger.attack, 6, "荒野祭司只重复双面游侠先执行的+2攻分支")
	a.equal(ranger.health, 5, "荒野祭司不重复双选的第二个分支")
