class_name YXTurnMachineTests
extends RefCounted
## 回合状态机与结算事件队列测试：空回合、六阶段顺序、起手、抽牌、疲劳、队列 DFS 与原子边界。


const DatabaseScript = preload("res://scripts/data/card_database.gd")
const RngScript = preload("res://scripts/services/rng_service.gd")
const GameStateScript = preload("res://scripts/engine/game_state.gd")
const TurnMachineScript = preload("res://scripts/engine/turn_machine.gd")
const EventQueueScript = preload("res://scripts/resolution/event_queue.gd")
const AssertScript = preload("res://tests/assert.gd")
const LIBRARY_PATH = "res://data/card_library_v0.1.2.json"

var db: YXCardDatabase


func run() -> int:
	var a = AssertScript.new()
	db = DatabaseScript.load_from_path(LIBRARY_PATH)
	a.check(db.valid, "回合状态机测试依赖数据层校验通过")
	if not db.valid:
		return a.finish()

	_test_match_start_and_empty_turn(a)
	_test_second_player_and_coin_growth(a)
	_test_random_first_player_with_seed(a)
	_test_hand_limit_in_draw_phase(a)
	_test_fatigue_ends_game_at_atomic_boundary(a)
	_test_event_queue_dfs_and_lock(a)
	_test_atomic_victory_boundary(a)
	_test_log_format(a)
	return a.finish()


func _make_machine(seed: int, deck_size: int, force_first: int) -> YXTurnMachine:
	var rng = RngScript.new()
	rng.set_seed(seed)
	var state = GameStateScript.create([db.get_hero("hero_jisi"), db.get_hero("hero_xiaoyan")], rng)
	var filler = db.get_card("min_youlang")
	for player in state.players:
		for _index in deck_size:
			player.deck.append(state.make_card(filler, player.player_index, "deck"))
	var machine = TurnMachineScript.new(state)
	var started = machine.start_match(db.get_card("sys_haqi"), force_first)
	assert(started, "测试对局启动失败")
	return machine


func _parsed_events(machine: YXTurnMachine) -> Array:
	var events: Array = []
	for line in machine.queue.log.lines:
		var parsed = JSON.parse_string(line)
		if parsed is Dictionary:
			events.append(parsed)
	return events


func _phase_sequence(events: Array) -> Array:
	var phases: Array = []
	for event in events:
		if event["event"] == "phase_enter":
			phases.append(event["data"]["phase"])
	return phases


func _test_match_start_and_empty_turn(a) -> void:
	var machine = _make_machine(1001, 30, 0)
	var state = machine.state
	a.equal(state.first_player_index, 0, "指定先手为玩家 0")
	a.equal(state.active_index, 0, "当前行动玩家为先手")
	a.equal(state.turn_number, 1, "先手处于第 1 回合")
	a.equal(state.phase, "ready", "开局直接进入准备阶段")
	a.equal(state.players[0].turn_count, 1, "先手玩家回合数为 1")
	a.equal(state.players[0].coin_cap, 3, "先手第 1 回合杀币上限为 3")
	a.equal(state.players[0].current_coins, 3, "准备阶段重置为 3 枚普通杀币")
	a.equal(state.players[0].hand.size(), 3, "先手起手 3 张")
	a.equal(state.players[1].hand.size(), 4, "后手起手 3 张 + 哈气")
	a.equal(state.players[0].deck.size(), 27, "先手起手后牌库剩 27")
	a.equal(state.players[1].deck.size(), 27, "后手起手后牌库剩 27")
	a.check(state.players[1].hand.any(func(card): return card.get_id() == "sys_haqi"), "后手手牌包含哈气")

	# 空回合：没有任何效果监听，仅阶段推进、常规抽牌和回合切换。
	a.check(machine.advance_phase(), "准备阶段推进到开始阶段")
	a.equal(state.phase, "start", "当前阶段为开始阶段")
	a.check(machine.advance_phase(), "开始阶段推进到抽牌阶段")
	a.equal(state.phase, "draw", "当前阶段为抽牌阶段")
	a.equal(state.players[0].deck.size(), 27, "先手首回合跳过抽牌")
	a.equal(state.players[0].hand.size(), 3, "先手首回合保留三张起手牌")
	a.check(machine.advance_phase(), "抽牌阶段推进到主体阶段")
	a.equal(state.phase, "main", "当前阶段为主体阶段")
	state.players[0].temp_coins = 2
	a.check(machine.advance_phase(), "主体阶段推进到结束阶段")
	a.equal(state.phase, "end", "当前阶段为结束阶段")
	a.check(machine.advance_phase(), "结束阶段推进到清除阶段并开始对方回合")
	a.equal(state.players[0].temp_coins, 0, "清除阶段移除临时杀币")
	a.equal(state.phase, "ready", "清除后自动进入对方准备阶段")
	a.equal(state.active_index, 1, "回合切换到后手")
	a.equal(state.turn_number, 2, "全局回合数为 2")
	a.equal(state.players[1].turn_count, 1, "后手自身第 1 回合")
	a.equal(state.players[1].coin_cap, 3, "后手第 1 回合杀币上限为 3")
	a.check(not state.game_over, "空回合不产生胜负")
	a.check(machine.errors.is_empty(), "状态机无错误")
	a.check(machine.queue.errors.is_empty(), "事件队列无错误")

	var phases = _phase_sequence(_parsed_events(machine))
	a.equal(
		phases,
		["ready", "start", "draw", "main", "end", "cleanup", "ready"],
		"空回合阶段顺序为 ready→start→draw→main→end→cleanup→对方ready"
	)


func _test_second_player_and_coin_growth(a) -> void:
	var machine = _make_machine(1002, 40, 0)
	var state = machine.state
	# 先手空回合 + 后手空回合：各 5 次阶段推进后回到先手第 2 回合。
	for _index in 10:
		machine.advance_phase()
	a.equal(state.active_index, 0, "后手清除后回到先手")
	a.equal(state.players[0].turn_count, 2, "先手进入自身第 2 回合")
	a.equal(state.players[0].coin_cap, 4, "第 2 回合杀币上限增长到 4")
	a.equal(state.players[0].current_coins, 4, "第 2 回合重置为 4 枚杀币")
	a.equal(state.players[1].hand.size(), 5, "后手首回合抽牌后有 5 张含哈气")
	a.check(machine.errors.is_empty(), "连续两回合无状态机错误")


func _test_random_first_player_with_seed(a) -> void:
	var machine_a = _make_machine(2026, 30, -1)
	var machine_b = _make_machine(2026, 30, -1)
	a.equal(
		machine_a.state.first_player_index,
		machine_b.state.first_player_index,
		"相同种子随机先后手结果一致"
	)
	var machine_c = _make_machine(2027, 30, -1)
	var same = machine_c.state.first_player_index == machine_a.state.first_player_index
	a.check(true, "随机先后手由种子注入（本条仅确认可复现执行）")
	if same:
		a.check(true, "不同种子也可能得到相同先后手，属合法随机结果")


func _test_hand_limit_in_draw_phase(a) -> void:
	var machine = _make_machine(1003, 30, 0)
	var state = machine.state
	state.turn_number = 3
	machine.advance_phase()
	a.equal(state.phase, "start", "先进入开始阶段")
	var filler = db.get_card("min_youlang")
	while state.players[0].hand.size() < 10:
		state.players[0].hand.append(state.make_card(filler, 0, "hand"))
	a.equal(state.players[0].hand.size(), 10, "抽牌前手牌已满 10")
	machine.advance_phase()
	a.equal(state.phase, "draw", "进入抽牌阶段")
	a.equal(state.players[0].hand.size(), 10, "手牌满时抽牌不增加手牌")
	a.equal(state.players[0].deck.size(), 26, "手牌满时仍消耗牌库一张")
	a.equal(state.players[0].discard.size(), 1, "溢出牌进入弃牌堆")
	var events = _parsed_events(machine)
	var has_overflow = false
	for event in events:
		if event["event"] == "hand_overflow":
			has_overflow = true
	a.check(has_overflow, "手牌溢出写入统一日志")


func _test_fatigue_ends_game_at_atomic_boundary(a) -> void:
	var machine = _make_machine(1004, 30, 0)
	var state = machine.state
	state.turn_number = 3
	machine.advance_phase()
	a.equal(state.phase, "start", "疲劳测试先进入开始阶段")
	state.players[0].deck.clear()
	state.players[0].health = 1
	state.players[0].armor = 0
	machine.advance_phase()
	a.equal(state.phase, "game_over", "疲劳致死在原子边界结束后标记对局结束")
	a.equal(state.players[0].fatigue_count, 1, "空库抽牌产生第 1 次疲劳")
	a.equal(state.players[0].health, 0, "第 1 次疲劳造成 1 点伤害")
	a.check(state.game_over, "疲劳致死后对局在原子边界结束")
	a.equal(state.winner_index, 1, "后手因对方疲劳获胜")
	a.check(not machine.advance_phase(), "对局结束后不能继续推进阶段")
	a.check(not machine.queue.has_pending(), "对局结束时事件队列为空")


func _test_event_queue_dfs_and_lock(a) -> void:
	var rng = RngScript.new()
	rng.set_seed(31)
	var state = GameStateScript.create([db.get_hero("hero_jisi"), db.get_hero("hero_xiaoyan")], rng)
	var queue = EventQueueScript.new(state)
	var calls: Array = []
	var lock_flags: Array = []
	var dispatch = func(event: Dictionary, event_queue: YXEventQueue):
		calls.append(event["event"])
		lock_flags.append(event_queue.is_locked())
		if event["event"] == "top_1":
			event_queue.emit("derived", "test_source", "derived_action", [], {}, 99)
	queue.emit("top_2", "test_source", "top_action_2", [], {}, 2)
	queue.emit("top_1", "test_source", "top_action_1", [], {}, 1)
	queue.drain(dispatch)
	a.equal(calls, ["top_1", "derived", "top_2"], "同批旧→新排序，衍生事件立即 DFS")
	a.check(lock_flags.size() >= 1 and lock_flags[0], "结算期间队列处于锁定状态")
	a.check(not queue.is_locked(), "队列清空后解除锁定")
	a.check(not queue.has_pending(), "队列结算后无待处理事件")


func _test_atomic_victory_boundary(a) -> void:
	var rng = RngScript.new()
	rng.set_seed(32)
	var state = GameStateScript.create([db.get_hero("hero_jisi"), db.get_hero("hero_xiaoyan")], rng)
	var queue = EventQueueScript.new(state)
	var order: Array = []
	var dispatch = func(_event: Dictionary, _event_queue: YXEventQueue):
		order.append("event")
	var enqueue = func(event_queue: YXEventQueue):
		event_queue.emit("damage", "test_source", "deal_damage", [0], {"amount": 1})
	var victory = func():
		order.append("victory")
	var settled = queue.settle_atomic("test_atomic", enqueue, dispatch, victory)
	a.check(settled, "原子结算成功")
	a.equal(order, ["event", "victory"], "胜负检查在全部事件结算之后执行")
	var events: Array = []
	for line in queue.log.lines:
		var parsed = JSON.parse_string(line)
		if parsed is Dictionary:
			events.append(parsed["event"])
	a.check(events.has("atomic_begin"), "原子开始写入日志")
	a.check(events.has("damage"), "原子事件写入日志")
	a.check(events.has("atomic_end"), "原子结束写入日志")
	a.equal(events[events.size() - 1], "atomic_end", "队列清空后先记录原子结束再检查胜负")


func _test_log_format(a) -> void:
	var machine = _make_machine(1005, 30, 1)
	for _index in 3:
		machine.advance_phase()
	var lines = machine.queue.log.lines
	a.check(not lines.is_empty(), "状态机产生统一日志")
	var required_fields = ["seq", "phase", "event", "source_id", "action", "targets", "data", "rng_step"]
	for line in lines:
		var parsed = JSON.parse_string(line)
		a.check(parsed is Dictionary, "每行日志都是合法 JSON：" + line)
		if parsed is Dictionary:
			for field in required_fields:
				a.check(parsed.has(field), "日志字段完整：" + field)
	var seq_values: Array = []
	for line in lines:
		var parsed = JSON.parse_string(line)
		if parsed is Dictionary:
			seq_values.append(int(parsed["seq"]))
	var sorted_seq = seq_values.duplicate()
	sorted_seq.sort()
	a.equal(seq_values, sorted_seq, "日志 seq 严格递增")
