class_name YXRulingServicesTests
extends RefCounted
## 剩余五项裁定测试：战吼目标存活复检、limit 双模型、发现规则、
## 抉择禁用原因、星祈 X 运行时支付。


const DatabaseScript = preload("res://scripts/data/card_database.gd")
const RngScript = preload("res://scripts/services/rng_service.gd")
const GameStateScript = preload("res://scripts/engine/game_state.gd")
const ActionRegistryScript = preload("res://scripts/resolution/action_registry.gd")
const ActionSequenceScript = preload("res://scripts/resolution/action_sequence.gd")
const LimitScript = preload("res://scripts/resolution/limit_service.gd")
const DiscoverScript = preload("res://scripts/rules/discover_service.gd")
const ChoiceScript = preload("res://scripts/rules/choice_service.gd")
const ConditionScript = preload("res://scripts/resolution/condition_evaluator.gd")
const StarScript = preload("res://scripts/rules/star_prayer_service.gd")
const AssertScript = preload("res://tests/assert.gd")
const LIBRARY_PATH = "res://data/card_library_v0.1.2.json"

var db: YXCardDatabase


func run() -> int:
	var a = AssertScript.new()
	db = DatabaseScript.load_from_path(LIBRARY_PATH)
	a.check(db.valid, "裁定服务测试依赖数据层校验通过")
	if not db.valid:
		return a.finish()

	_test_battlecry_target_recheck(a)
	_test_limit_dual_model(a)
	_test_discover_rules(a)
	_test_choice_disabled_reasons(a)
	_test_star_prayer_payment(a)
	return a.finish()


func _make_state(seed: int = 4201) -> YXGameState:
	var rng = RngScript.new()
	rng.set_seed(seed)
	return GameStateScript.create([db.get_hero("hero_jisi"), db.get_hero("hero_xiaoyan")], rng)


func _test_battlecry_target_recheck(a) -> void:
	var state = _make_state()
	var registry = ActionRegistryScript.new()
	var chosen = YXMinionState.create(db.get_card("min_youlang"), 1, 0, 1)
	var calls: Array = []
	var damage_handler = func(action: Dictionary, context: Dictionary):
		calls.append("damage")
		var target = context["chosen"]
		target.take_damage(int(action.get("value", 0)))
		return {"ok": true, "damage": int(action.get("value", 0))}
	var mark_handler = func(_action: Dictionary, context: Dictionary):
		calls.append("self_mark")
		return {"ok": true, "target": context.get("target", "self")}
	registry.register("damage", damage_handler)
	registry.register("mark", mark_handler)
	var actions: Array = [
		{"type": "damage", "value": 99, "target": "chosen"},
		{"type": "mark", "target": "chosen"},
		{"type": "mark", "target": "self"},
	]
	var context: Dictionary = {"chosen": chosen, "source": chosen}
	var results = ActionSequenceScript.run(actions, registry, context)
	a.equal(calls, ["damage", "self_mark"], "目标死亡后指向动作跳过，非指向动作照常执行")
	a.check(results[1]["skipped"], "第二段指向死亡目标的动作标记为 skipped")
	a.check(not results[2]["skipped"], "非指向动作不跳过")
	a.check(chosen.is_dead(), "第一段伤害已击杀锁定目标")
	a.check(registry.errors.is_empty(), "目标复检序列无动作注册错误")


func _test_limit_dual_model(a) -> void:
	var independent = LimitScript.new()
	var turn_limit := {"per": "turn", "count": 1}
	a.check(independent.can_trigger("resonance", "entity_1", "同名", turn_limit), "实体 1 首次触发可用")
	a.equal(independent.consume("resonance", "entity_1", "同名", turn_limit), 1, "实体 1 消耗独立次数")
	a.check(not independent.can_trigger("resonance", "entity_1", "同名", turn_limit), "实体 1 第二次触发不可用")
	a.check(independent.can_trigger("resonance", "entity_2", "同名", turn_limit), "实体 2 独立计数不受实体 1 影响")
	a.equal(independent.consume("resonance", "entity_2", "同名", turn_limit), 1, "实体 2 消耗自己的次数")

	var shared = LimitScript.new()
	var shared_limit := {"per": "turn", "count": 1, "shared_by_name": true}
	a.check(shared.can_trigger("haizhige", "entity_1", "海之歌娜美", shared_limit), "同名共享首次触发可用")
	a.equal(shared.consume("haizhige", "entity_1", "海之歌娜美", shared_limit), 1, "第一个同名实体消耗共享次数")
	a.check(not shared.can_trigger("haizhige", "entity_2", "海之歌娜美", shared_limit), "第二个同名实体共享同一计数")
	a.equal(shared.consume("haizhige", "entity_2", "海之歌娜美", shared_limit), -1, "共享超限时不消耗")

	var game_limit := {"per": "game", "count": 1, "shared_by_name": true}
	a.check(shared.can_trigger("game_key", "entity_1", "实体", game_limit), "整局限次首次可用")
	shared.consume("game_key", "entity_1", "实体", game_limit)
	shared.reset_turn()
	a.check(not shared.can_trigger("game_key", "entity_2", "实体", game_limit), "整局限次不随回合重置清除")


func _test_discover_rules(a) -> void:
	var state = _make_state(4301)
	var service = DiscoverScript.new()
	var pool: Array = db.get_collectible_cards().slice(0, 5)
	pool.append(pool[0])
	pool.append(pool[1])
	var rng_a = RngScript.new()
	rng_a.set_seed(77)
	var candidates = service.build_candidates(pool, rng_a, 3)
	a.equal(candidates.size(), 3, "发现候选最多 3 个")
	var names: Array = []
	for candidate in candidates:
		names.append(candidate.name)
	a.equal(names.size(), 3, "候选数量正确")
	a.check(not names.has(""), "候选牌名非空")
	var unique_names: Dictionary = {}
	for name in names:
		unique_names[name] = true
	a.equal(unique_names.size(), names.size(), "候选按牌名去重")

	var small_pool: Array = [db.get_card("min_youlang"), db.get_card("min_shenyuanxiaogui")]
	var small_rng = RngScript.new()
	small_rng.set_seed(78)
	var small_candidates = service.build_candidates(small_pool, small_rng, 3)
	a.equal(small_candidates.size(), 2, "池不足 3 个时允许少于 3 个候选")
	a.check(service.build_candidates([], small_rng, 3).is_empty(), "空池返回空候选")

	var rng_b = RngScript.new()
	rng_b.set_seed(77)
	var candidates_b = service.build_candidates(pool, rng_b, 3)
	var ids_a: Array = []
	var ids_b: Array = []
	for card in candidates:
		ids_a.append(card.id)
	for card in candidates_b:
		ids_b.append(card.id)
	a.equal(ids_a, ids_b, "相同种子发现候选可复现")

	var hand_result = service.send_candidate(db.get_card("min_youlang"), state, 0, "hand", state.rng)
	a.check(hand_result["ok"], "发现结果可置入手牌")
	a.equal(hand_result["zone"], "hand", "发现结果区域为手牌")
	a.equal(state.players[0].hand.size(), 1, "手牌数量增加")
	var deck_result = service.send_candidate(db.get_card("min_shenyuanxiaogui"), state, 0, "own_deck", state.rng)
	a.check(deck_result["ok"], "发现结果可洗入牌库")
	a.equal(deck_result["zone"], "deck", "发现结果区域为牌库")
	a.equal(state.players[0].deck.size(), 1, "牌库数量增加")
	var invalid_result = service.send_candidate(db.get_card("min_youlang"), state, 0, "enemy_deck", state.rng)
	a.check(not invalid_result["ok"], "未知发现区域被拒绝")
	a.check(service.errors.is_empty(), "发现服务无错误")


func _test_choice_disabled_reasons(a) -> void:
	var state = _make_state()
	var service = ChoiceScript.new(ConditionScript.new())
	var action: Dictionary = {
		"type": "choose_one",
		"options": [
			{"type": "summon", "token": "wolf"},
			{
				"type": "summon", "token": "demon_5_5",
				"requires": {"type": "controls_tribe", "tribe": "demon"},
				"disabled_reason": "需要控制一个恶魔",
			},
		],
	}
	var options = service.build_options(action, state, 0)
	a.equal(options.size(), 2, "抉择分支数量为 2")
	a.check(options[0]["available"], "无要求分支始终可用")
	a.check(not options[1]["available"], "未控制恶魔时分支禁用")
	a.equal(options[1]["disabled_reason"], "需要控制一个恶魔", "禁用原因原样输出给 UI")
	var demon = YXMinionState.create(db.get_card("min_shenyuanxiaogui"), 0, 0, 10)
	state.players[0].battlefield[0] = demon
	options = service.build_options(action, state, 0)
	a.check(options[1]["available"], "控制恶魔后分支可用")
	a.equal(options[1]["disabled_reason"], "", "可用分支没有禁用原因")

	var array_action: Dictionary = {
		"type": "choose_one",
		"options": [
			[{"type": "discard", "value": 2}],
			[{"type": "reduce_coins", "value": 1}],
		],
	}
	var array_options = service.build_options(
		array_action, state, 0,
		{"option_requirements": {"1": {"condition": {"type": "controls_tribe", "tribe": "dragon"}, "reason": "需要控制一个龙"}}}
	)
	a.check(array_options[0]["available"], "数组分支无要求时可用")
	a.check(not array_options[1]["available"], "数组分支可由上下文禁用")
	a.equal(array_options[1]["disabled_reason"], "需要控制一个龙", "数组分支禁用原因正确")
	a.check(service.has_available(options), "存在可用分支")
	a.check(service.errors.is_empty(), "抉择服务无错误")


func _test_star_prayer_payment(a) -> void:
	var state = _make_state(4401)
	var discover = DiscoverScript.new()
	var star = StarScript.new(discover)
	var limit = LimitScript.new()
	state.players[0].current_coins = 5
	state.players[0].temp_coins = 0
	a.check(not star.validate_x(state, 0, 0)["ok"], "X=0 非法")
	a.check(not star.validate_x(state, 0, 6)["ok"], "X 超过当前已填充杀币数非法")
	a.check(not star.validate_x(state, 0, 13)["ok"], "X 超过 12 非法")
	a.check(star.validate_x(state, 0, 5)["ok"], "X=当前杀币数合法")
	state.players[1].deck.append(state.make_card(db.get_card("min_youlang"), 1, "deck"))
	state.players[1].deck.append(state.make_card(db.get_card("min_shenyuanxiaogui"), 1, "deck"))

	# 敌方牌库无费用 2 的牌：仍支付 2 枚杀币并消耗次数，仅不产生发现。
	var no_match = star.use(state, 0, 2, limit)
	a.check(no_match["ok"], "无匹配费用时星祈仍执行支付")
	a.equal(no_match["paid"], 2, "无匹配时支付 2 枚杀币")
	a.equal(no_match["candidates"].size(), 0, "无匹配时不产生发现候选")
	a.equal(no_match["remaining"], 2, "无匹配时仍消耗整局次数")
	a.equal(state.players[0].available_coins(), 3, "支付后剩余 3 枚杀币")

	var matched = star.use(state, 0, 1, limit)
	a.check(matched["ok"], "有匹配费用时星祈执行成功")
	a.equal(matched["paid"], 1, "有匹配时支付 1 枚杀币")
	a.equal(matched["candidates"].size(), 2, "敌方牌库仅剩 2 个不同牌名时候选少于 3 个")
	a.equal(state.players[0].available_coins(), 2, "第二次支付后剩余 2 枚杀币")

	var third = star.use(state, 0, 1, limit)
	a.check(third["ok"], "第三次星祈仍可用")
	a.equal(third["remaining"], 0, "第三次后整局次数耗尽")
	state.players[0].current_coins = 12
	var fourth = star.use(state, 0, 1, limit)
	a.check(not fourth["ok"], "一局第四次星祈被拒绝")
	a.equal(fourth["reason"], "星祈整局次数已用完", "拒绝原因是整局限次")
	a.equal(state.players[0].available_coins(), 12, "限次拒绝时不支付杀币")
	a.check(star.errors.is_empty(), "星祈服务无错误")
