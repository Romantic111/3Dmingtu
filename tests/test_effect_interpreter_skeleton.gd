class_name YXEffectInterpreterSkeletonTests
extends RefCounted
## 效果解释器骨架测试：条件求值器、动作注册表、trigger 分发与战吼/亡语延迟标记。


const DatabaseScript = preload("res://scripts/data/card_database.gd")
const RngScript = preload("res://scripts/services/rng_service.gd")
const GameStateScript = preload("res://scripts/engine/game_state.gd")
const EventQueueScript = preload("res://scripts/resolution/event_queue.gd")
const ConditionScript = preload("res://scripts/resolution/condition_evaluator.gd")
const ActionRegistryScript = preload("res://scripts/resolution/action_registry.gd")
const TriggerScript = preload("res://scripts/resolution/trigger_dispatcher.gd")
const EffectBlockScript = preload("res://scripts/data/effect_block.gd")
const AssertScript = preload("res://tests/assert.gd")
const LIBRARY_PATH = "res://data/card_library_v0.1.2.json"

var db: YXCardDatabase


func run() -> int:
	var a = AssertScript.new()
	db = DatabaseScript.load_from_path(LIBRARY_PATH)
	a.check(db.valid, "效果解释器骨架测试依赖数据层校验通过")
	if not db.valid:
		return a.finish()

	_test_condition_evaluator(a)
	_test_action_registry(a)
	_test_trigger_dispatch_order(a)
	_test_nested_dispatch_context_isolation(a)
	_test_battlecry_and_deathrattle_execute(a)
	return a.finish()


func _make_state() -> YXGameState:
	var rng = RngScript.new()
	rng.set_seed(4101)
	return GameStateScript.create([db.get_hero("hero_jisi"), db.get_hero("hero_xiaoyan")], rng)


func _make_dispatcher(state: YXGameState) -> YXTriggerDispatcher:
	var queue = EventQueueScript.new(state)
	var evaluator = ConditionScript.new()
	var registry = ActionRegistryScript.new()
	registry.register_builtin_primitives()
	return TriggerScript.new(state, queue, evaluator, registry)


func _test_condition_evaluator(a) -> void:
	var state = _make_state()
	var evaluator = ConditionScript.new()
	a.check(evaluator.evaluate(null, state, 0), "无条件时视为满足")
	state.players[0].hero_power_used_this_turn = true
	a.check(
		evaluator.evaluate({"type": "used_hero_power_this_turn"}, state, 0),
		"本回合已用英雄技能条件满足"
	)
	state.players[0].minions_played_this_turn = 2
	a.check(
		evaluator.evaluate({"type": "minions_played_this_turn", ">=": 2}, state, 0),
		"本回合随从入场数达到 2"
	)
	a.check(
		not evaluator.evaluate({"type": "minions_played_this_turn", ">=": 3}, state, 0),
		"本回合随从入场数不足 3 时不满足"
	)
	state.players[0].health = 15
	a.check(
		evaluator.evaluate({"type": "own_hero_health", "<=": 15}, state, 0),
		"英雄生命小于等于 15 时满足"
	)
	state.players[0].played_choose_card_this_turn = true
	a.check(
		evaluator.evaluate({"type": "played_choose_card_this_turn"}, state, 0),
		"本回合已打出抉择牌条件满足"
	)
	state.players[0].dealt_spell_damage_this_turn = true
	a.check(
		evaluator.evaluate({"type": "dealt_spell_damage_this_turn"}, state, 0),
		"本回合已造成法术伤害条件满足"
	)

	var beast = YXMinionState.create(db.get_card("min_youlang"), 0, 0, 1)
	state.players[0].battlefield[0] = beast
	a.check(
		evaluator.evaluate({"type": "controls_tribe", "tribe": "beast"}, state, 0),
		"控制野兽条件满足"
	)
	a.check(
		not evaluator.evaluate({"type": "controls_tribe", "tribe": "demon"}, state, 0),
		"未控制恶魔时不满足"
	)

	var dragon_a = YXMinionState.create(db.get_card("min_fengyinlong"), 0, 1, 2)
	var dragon_b = YXMinionState.create(db.get_card("min_sandaihuolongwang"), 0, 2, 3)
	state.players[0].battlefield[1] = dragon_a
	state.players[0].battlefield[2] = dragon_b
	a.check(
		evaluator.evaluate({"type": "other_dragon_on_board"}, state, 0, dragon_a),
		"来源随从之外存在其他龙"
	)
	state.players[0].battlefield[1] = null
	a.check(
		not evaluator.evaluate({"type": "other_dragon_on_board"}, state, 0, dragon_b),
		"仅剩来源随从自身时不满足"
	)
	state.players[0].battlefield[1] = dragon_a

	a.check(
		not evaluator.evaluate({"type": "all_friendly_minions_symmetric"}, state, 0),
		"非对称随从存在时对称条件不满足"
	)
	state.players[0].battlefield.clear()
	state.players[0].battlefield.resize(YXPlayerState.BATTLEFIELD_SLOTS)
	a.check(
		evaluator.evaluate({"type": "all_friendly_minions_symmetric"}, state, 0),
		"空场满足对称条件"
	)
	a.check(
		evaluator.evaluate({"type": "chosen_in_center"}, state, 0, null, {"chosen_slot": 4}),
		"左侧中心位条件满足"
	)
	a.check(evaluator.evaluate({"type": "chosen_in_center"}, state, 0, null, {"chosen_slot": 5}), "右侧中心位条件满足")
	a.check(not evaluator.evaluate({"type": "chosen_in_center"}, state, 0, null, {"chosen_slot": 3}), "中央两格之外不再算中心")
	a.check(
		evaluator.evaluate({"type": "x_range"}, state, 0, null, {"x": 5}),
		"X 落在范围内满足"
	)
	a.check(
		not evaluator.evaluate({"type": "made_up_condition"}, state, 0),
		"未知条件不满足"
	)
	a.check(
		evaluator.errors.any(func(message): return message.contains("made_up_condition")),
		"未知条件写入错误"
	)


func _test_action_registry(a) -> void:
	var registry = ActionRegistryScript.new()
	registry.register_builtin_primitives()
	a.check(registry.has_handler("pay_coins"), "pay_coins 已注册")
	a.check(not registry.register("made_up_action", Callable()), "未知 action.type 不能注册")
	var duplicate = ActionRegistryScript.new()
	duplicate.register("damage", Callable())
	a.check(not duplicate.register("damage", Callable()), "动作处理器不能重复注册")
	var unknown = registry.execute({"type": "made_up_action"}, {})
	a.check(not unknown["ok"], "未知动作执行失败")
	var unregistered = registry.execute({"type": "damage"}, {})
	a.check(not unregistered["ok"], "未注册动作执行失败")

	var state = _make_state()
	var player = state.players[0]
	player.current_coins = 5
	var paid = registry.execute({"type": "pay_coins", "value": 3}, {"player": player})
	a.check(paid["ok"], "pay_coins 支付成功")
	a.equal(player.available_coins(), 2, "支付后剩余 2 枚杀币")
	var failed = registry.execute({"type": "pay_coins", "value": 3}, {"player": player})
	a.check(not failed["ok"], "杀币不足时支付失败")
	a.equal(registry.executed.size(), 2, "动作注册表记录执行次数")


func _test_trigger_dispatch_order(a) -> void:
	var state = _make_state()
	var dispatcher = _make_dispatcher(state)
	var calls: Array = []
	var handler = func(_action: Dictionary, _context: Dictionary):
		calls.append(_context["source_id"])
		return {"ok": true}
	dispatcher.actions.register("mark", handler)
	var first = EffectBlockScript.from_dict(
		{"trigger": "after_play_minion", "actions": [{"type": "mark"}]},
		"test_source_1", "minion"
	)
	var second = EffectBlockScript.from_dict(
		{"trigger": "after_play_minion", "actions": [{"type": "mark"}]},
		"test_source_2", "minion"
	)
	a.check(dispatcher.register_effect("test_source_2", second, 2), "后入场监听注册成功")
	a.check(dispatcher.register_effect("test_source_1", first, 1), "先入场监听注册成功")
	a.check(dispatcher.dispatch("after_play_minion", {"owner_index": 0}), "after_play_minion 分发成功")
	a.equal(calls, ["test_source_1", "test_source_2"], "trigger 监听按入场顺序旧到新执行")
	a.check(dispatcher.errors.is_empty(), "trigger 分发器无错误")

	var passive = EffectBlockScript.from_dict(
		{
			"trigger": "passive",
			"condition": {"type": "used_hero_power_this_turn"},
			"actions": [{"type": "mark"}],
		},
		"test_source_3", "minion"
	)
	dispatcher.register_effect("test_source_3", passive, 3)
	calls.clear()
	dispatcher.dispatch("passive", {"owner_index": 0})
	a.equal(calls, [], "条件不满足时不执行动作")
	a.check(dispatcher.dispatch("on_attack_minion", {"owner_index": 0}), "on_attack_minion 分发成功")
	a.check(not dispatcher.dispatch("made_up_trigger", {}), "未知 trigger 分发失败")
	a.check(
		dispatcher.errors.any(func(message): return message.contains("made_up_trigger")),
		"未知 trigger 写入错误"
	)


func _test_nested_dispatch_context_isolation(a) -> void:
	## 嵌套分发不污染：外层 owner=0 的事件在处理中触发 owner=1 的嵌套事件，
	## 外层后续监听必须仍读到 owner=0，嵌套监听读到 owner=1。
	var state = _make_state()
	var dispatcher = _make_dispatcher(state)
	var seen: Array = []
	var nested_started: Array = []  # 用引用容器，避免 lambda 按值捕获布尔导致赋值不写回
	var owner2_health_before = state.players[1].health

	var handler = func(_action: Dictionary, context: Dictionary):
		var source_id := str(context.get("source_id", ""))
		var owner_index := int(context.get("owner_index", -1))
		seen.append([source_id, owner_index])
		# 第一个监听在 owner=0 时触发一次 owner=1 的嵌套分发。
		if source_id == "outer_first" and owner_index == 0 and nested_started.is_empty():
			nested_started.append(true)
			dispatcher.dispatch("after_play_minion", {"owner_index": 1}, "nested_source")
		return {"ok": true}
	dispatcher.actions.register("mark", handler)

	var outer_first = EffectBlockScript.from_dict(
		{"trigger": "after_play_minion", "actions": [{"type": "mark"}]},
		"outer_first", "minion"
	)
	var outer_second = EffectBlockScript.from_dict(
		{"trigger": "after_play_minion", "actions": [{"type": "mark"}]},
		"outer_second", "minion"
	)
	dispatcher.register_effect("outer_first", outer_first, 1)
	dispatcher.register_effect("outer_second", outer_second, 2)

	var dispatched := dispatcher.dispatch("after_play_minion", {"owner_index": 0}, "top")
	a.check(dispatched, "外层分发成功")
	a.check(not nested_started.is_empty(), "嵌套分发被触发")
	# 事件携带式上下文：每个事件独立，外层两个监听 owner=0，嵌套两个监听 owner=1。
	a.equal(seen, [
		["outer_first", 0], ["outer_second", 0],
		["outer_first", 1], ["outer_second", 1],
	], "嵌套分发不污染外层上下文（事件携带式隔离）")
	a.equal(dispatcher.nested_depth(), 0, "嵌套结束后栈深度归零")
	a.check(dispatcher.current_context().is_empty(), "无活动帧时当前上下文为空")
	a.check(dispatcher.errors.is_empty(), "嵌套分发无错误")
	a.equal(owner2_health_before, state.players[1].health, "嵌套分发未产生意外副作用")


func _test_battlecry_and_deathrattle_execute(a) -> void:
	## 里程碑 3：战吼/亡语从“仅登记延迟”转为真实执行——接动作注册表。
	var state = _make_state()
	var dispatcher = _make_dispatcher(state)
	var calls: Array = []
	var handler = func(_action: Dictionary, _context: Dictionary):
		calls.append(str(_context.get("source_id", "")))
		return {"ok": true}
	dispatcher.actions.register("damage", handler)
	var battlecry = EffectBlockScript.from_dict(
		{"trigger": "battlecry", "actions": [{"type": "damage", "value": 1}]},
		"test_battlecry", "minion"
	)
	var deathrattle = EffectBlockScript.from_dict(
		{"trigger": "deathrattle", "actions": [{"type": "damage", "value": 1}]},
		"test_deathrattle", "minion"
	)
	dispatcher.register_effect("test_battlecry", battlecry, 1)
	dispatcher.register_effect("test_deathrattle", deathrattle, 2)
	a.check(dispatcher.dispatch("battlecry", {"owner_index": 0}), "battlecry 事件可分发")
	a.check(dispatcher.dispatch("deathrattle", {"owner_index": 0}), "deathrattle 事件可分发")
	a.equal(calls, ["test_battlecry", "test_deathrattle"], "战吼/亡语动作被真实执行")
	a.check(dispatcher.errors.is_empty(), "真实执行后分发器无错误")
	var has_settled_log = false
	for line in dispatcher.queue.log.lines:
		if line.contains("trigger_settled"):
			has_settled_log = true
	a.check(has_settled_log, "真实执行写入 trigger_settled 统一日志")
