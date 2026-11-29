class_name YXMatchControllerTests
extends RefCounted
## 里程碑 4 · 任务 22：MatchController 分层契约与视角过滤测试（无 UI）。
## 验证：
## - UI 只能通过 issue_command / subscribe / get_view 交互；
## - get_view 返回纯 Dictionary/Array 只读快照，不暴露任何 RefCounted 引擎对象；
## - 指令覆盖 出牌 / 攻击 / 技能 / 结束回合 / 投降；
## - 热座交接遮罩屏蔽私有手牌；发现候选只给当前玩家；
## - 权威种子注入下起手可复现。

const DatabaseScript = preload("res://scripts/data/card_database.gd")
const ControllerScript = preload("res://scripts/engine/match_controller.gd")
const AssertScript = preload("res://tests/assert.gd")
const LIBRARY_PATH = "res://data/card_library_v0.1.2.json"

var db: YXCardDatabase


func run() -> int:
	var a = AssertScript.new()
	db = DatabaseScript.load_from_path(LIBRARY_PATH)
	a.check(db.valid, "门面测试依赖数据层校验通过")
	if not db.valid:
		return a.finish()

	_test_contract_and_snapshot_isolation(a)
	_test_full_command_loop(a)
	_test_hotseat_handoff_and_view_filtering(a)
	_test_discover_candidates_only_for_owner(a)
	_test_seed_reproducible(a)
	return a.finish()


func _deck(card_id: String, count: int) -> Array:
	var result: Array = []
	for _i in count:
		result.append(card_id)
	return result


func _make_controller(seed: int) -> YXMatchController:
	var controller = ControllerScript.new(db)
	var decks: Array = [
		_deck("min_youlang", 30),
		_deck("min_youlang", 30),
	]
	controller.start_match(
		["hero_xiaoyan", "hero_jisi"], decks, seed, 0, false
	)
	return controller


func _has_refcounted(value: Variant) -> bool:
	## 递归检查快照里是否混入了引擎 RefCounted/Resource 对象。
	if value is RefCounted or value is Resource:
		return true
	if value is Dictionary:
		for key in value.keys():
			if _has_refcounted(value[key]):
				return true
	elif value is Array:
		for item in value:
			if _has_refcounted(item):
				return true
	return false


func _test_contract_and_snapshot_isolation(a) -> void:
	var controller = _make_controller(6101)
	a.check(controller.started, "start_match 成功启动对局")
	a.check(controller.state.active_index == 0, "先手强制为玩家0")
	a.check(controller.state.phase == "main", "控制器把先手推进到主体阶段")

	var view := controller.get_view(0)
	a.check(view is Dictionary, "get_view 返回 Dictionary")
	a.check(not _has_refcounted(view), "快照中不含任何 RefCounted/Resource 引擎对象")
	# 修改快照不影响引擎状态。
	view["players"][0]["health"] = -999
	view["players"][0]["hand_cards"].clear()
	a.check(controller.state.players[0].health > 0, "UI 改快照不会改英雄生命")
	a.check(controller.state.players[0].hand.size() > 0, "UI 改快照不会改手牌")

	# 订阅者收到 match_started 事件。
	var seen: Array = []
	controller.subscribe(func(event: String, _payload: Dictionary): seen.append(event))
	a.check(seen.size() == 0, "订阅只在之后事件触发")
	a.check(controller.issue_command({"type": "surrender", "player": 0})["ok"], "投降指令成功")
	a.check(seen.has("game_over"), "订阅者收到 game_over 事件")
	a.check(controller.state.game_over, "投降后对局结束")


func _test_full_command_loop(a) -> void:
	var controller: YXMatchController = _make_controller(6102)
	var state: YXGameState = controller.state
	# 直接把手牌替换为测试卡，走真实 issue_command 出牌路径。
	var c0: Array = state.players[0].hand
	c0.clear()
	var minion_instance: YXCardInstance = state.make_card(db.get_card("min_youlang"), 0, "hand")
	c0.append(minion_instance)
	state.players[0].current_coins = 10

	var result = controller.issue_command({
		"type": "play_card", "player": 0,
		"instance_id": minion_instance.instance_id, "slot": 3,
	})
	a.check(result["ok"], "issue_command 出牌成功：" + str(result.get("reason", "")))
	a.not_null(state.players[0].battlefield[3], "随从召唤到指定 3 号位")
	a.equal(state.players[0].current_coins, 9, "出牌扣除 1 点杀币")

	# 让随从可攻击，然后对敌方英雄发起一次攻击。
	var attacker: YXMinionState = state.players[0].battlefield[3]
	attacker.summoning_sick = false
	var hp_before: int = state.players[1].health
	var atk = controller.issue_command({
		"type": "attack", "player": 0,
		"attacker_instance": attacker.instance_id,
		"target_type": "hero", "target_index": -1,
	})
	a.check(atk["ok"], "issue_command 攻击成功：" + str(atk.get("reason", "")))
	a.equal(state.players[1].health, hp_before - attacker.attack, "敌方英雄按攻击力掉血")

	# 结束回合：推进到对方主体并进入交接遮罩。
	var end = controller.issue_command({"type": "end_turn", "player": 0})
	a.check(end["ok"], "issue_command 结束回合成功")
	a.equal(state.active_index, 1, "行动方切换到玩家1")
	a.check(state.phase == "main", "对方自动推进到主体阶段")
	a.check(bool(controller.get_view(1)["handoff_pending"]), "换手后交接遮罩置位")

	# 交接确认后新玩家才能看到自己的手牌。
	var ack = controller.issue_command({"type": "acknowledge_handoff"})
	a.check(ack["ok"], "交接确认成功")
	var view1 := controller.get_view(1)
	a.check(not bool(view1["handoff_pending"]), "确认后交接遮罩解除")
	a.check(view1["players"][1]["hand_cards"].size() > 0, "确认后新玩家可见自己手牌")
	a.check(view1["players"][0]["hand_cards"].is_empty(), "对手手牌始终不可见")


func _test_hotseat_handoff_and_view_filtering(a) -> void:
	var controller = _make_controller(6103)
	# 交接未确认时，即便轮到玩家0，私有手牌也应被屏蔽（模拟换手过渡）。
	controller._handoff_pending = true
	controller._handoff_player = 0
	var view := controller.get_view(0)
	a.check(bool(view["handoff_pending"]), "遮罩置位时快照标记 handoff_pending")
	a.check(view["players"][0]["hand_cards"].is_empty(), "遮罩未确认时屏蔽私有手牌")
	a.check(view["players"][0]["hand_count"] > 0, "仅公开手牌数量")

	# 遮罩期间禁止出牌指令。
	var blocked = controller.issue_command({
		"type": "play_card", "player": 0, "instance_id": -1, "slot": 0,
	})
	a.check(not bool(blocked["ok"]), "遮罩期间指令被拒绝")
	a.check(blocked["reason"].contains("交接"), "拒绝原因说明等待交接")

	# 错误座位的指令被拒绝。
	controller._handoff_pending = false
	var wrong = controller.issue_command({"type": "end_turn", "player": 1})
	a.check(not bool(wrong["ok"]), "非当前玩家不能发指令")
	a.check(wrong["reason"].contains("当前不是该玩家回合"), "拒绝原因说明回合归属")


func _test_discover_candidates_only_for_owner(a) -> void:
	var controller = _make_controller(6104)
	controller._pending_interaction = {
		"kind": "discover", "owner": 0,
		"candidates": [db.get_card("min_youlang")],
		"send": "hand", "source": "test",
	}
	controller._handoff_pending = false
	var view0 := controller.get_view(0)
	a.check(bool(view0["pending_interaction"]["active"]), "归属玩家看到发现交互")
	a.check(view0["pending_interaction"]["candidates"].size() == 1, "归属玩家看到候选详情")

	var view1 := controller.get_view(1)
	a.check(view1["pending_interaction"].get("hidden", false), "对手只看到有交互，候选被隐藏")
	a.check(not view1["pending_interaction"].has("candidates"), "对手快照不含候选详情")
	a.check(not _has_refcounted(view0), "发现候选快照也不含引擎对象")


func _test_seed_reproducible(a) -> void:
	var c1 = _make_controller(777)
	var c2 = _make_controller(777)
	var h1: Array = []
	var h2: Array = []
	for card in c1.state.players[0].hand:
		h1.append(card.get_id())
	for card in c2.state.players[0].hand:
		h2.append(card.get_id())
	a.equal(h1, h2, "相同种子起手牌序一致（权威 RNG 可复现）")
	a.equal(c1.state.rng.current_step(), c2.state.rng.current_step(), "相同种子 RNG 步数一致")
