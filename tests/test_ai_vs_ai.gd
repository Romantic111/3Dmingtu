class_name YXAiVsAiTests
extends RefCounted
## 人机对战回归：双 AI 座位完整对局仿真。
## 断言：10 局均在 200 回合内结束；所有 issue_command 合法；无空指令/死循环。
## 用法：由 tests/ui/visual_smoke.gd（scenes/test_runner.tscn）常驻调用。

const DatabaseScript = preload("res://scripts/data/card_database.gd")
const DeckConfigScript = preload("res://scripts/services/deck_config_service.gd")
const ControllerScript = preload("res://scripts/engine/match_controller.gd")
const AiStrategy = preload("res://scripts/ai/ai_strategy.gd")

const LIBRARY_PATH := "res://data/card_library_v0.1.2.json"
const DECKS_PATH := "res://data/decks.json"
const MATCH_SEEDS: Array[int] = [1101, 2202, 3303, 4404, 5505, 6606, 7707, 8808, 9909, 10110]
const MAX_TURNS := 200
const MAX_COMMANDS_PER_MATCH := 40000

var _passed := 0
var _failures: Array[String] = []
var _matches: Array[Dictionary] = []


func run() -> Dictionary:
	print("[AI] 双 AI 全对局仿真开始：%d 局，上限 %d 回合" % [MATCH_SEEDS.size(), MAX_TURNS])
	var db = DatabaseScript.load_from_path(LIBRARY_PATH)
	var decks = DeckConfigScript.load_from_path(DECKS_PATH, db)
	_check(db.valid, "AI 仿真：卡库加载成功")
	_check(decks.valid, "AI 仿真：预组加载成功")
	if not db.valid or not decks.valid:
		return _result()
	for seed in MATCH_SEEDS:
		_run_match(seed, db, decks)
	print("[AI] 双 AI 仿真完成：%d 局" % _matches.size())
	for match_summary in _matches:
		print("[AI] seed=%d p0=%s p1=%s winner=%s turns=%d commands=%d" % [
			int(match_summary["seed"]), str(match_summary["p0"]), str(match_summary["p1"]),
			str(match_summary["winner"]), int(match_summary["turns"]), int(match_summary["commands"]),
		])
	return _result()


func _run_match(seed: int, db: YXCardDatabase, decks: YXDeckConfigService) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var hero_ids: Array = []
	for hero_id in db.heroes:
		hero_ids.append(str(hero_id))
	hero_ids.sort()
	var p0_hero := str(hero_ids[rng.randi_range(0, hero_ids.size() - 1)])
	var p1_hero := str(hero_ids[rng.randi_range(0, hero_ids.size() - 1)])
	var p0_deck := _pick_deck(decks, p0_hero, rng)
	var p1_deck := _pick_deck(decks, p1_hero, rng)
	_check(not p0_deck.is_empty() and not p1_deck.is_empty(), "seed=%d 双方卡组可读取" % seed)

	var controller = ControllerScript.new(db)
	var started: bool = controller.start_match([p0_hero, p1_hero], [p0_deck, p1_deck], seed, 0, false)
	_check(started, "seed=%d 对局启动" % seed)
	if not started:
		return

	var strategies := [AiStrategy.new(0, db), AiStrategy.new(1, db)]
	var failed: Array[String] = []
	var commands := 0
	var turns := int(controller.state.turn_number)

	while not controller.state.game_over and controller.state.turn_number <= MAX_TURNS:
		turns = int(controller.state.turn_number)
		if bool(controller.get_view(0).get("handoff_pending", false)):
			var ack: Dictionary = controller.issue_command({"type": "acknowledge_handoff"})
			if not bool(ack.get("ok", false)):
				failed.append("交接确认失败：" + str(ack.get("reason", "")))
				break
			continue
		var active: int = controller.state.active_index
		var view: Dictionary = controller.get_view(active)
		var pending: Dictionary = view.get("pending_interaction", {})
		var choice_owner := int(pending.get("owner", active))
		var command: Dictionary
		if bool(pending.get("public", false)) and choice_owner != active:
			command = {"type": "choice_pick", "player": choice_owner, "index": 0}
		else:
			command = strategies[active].next_command(view)
		if command.is_empty():
			command = {"type": "end_turn", "player": active}
		var result: Dictionary = controller.issue_command(command)
		commands += 1
		if not bool(result.get("ok", false)):
			failed.append("指令 %s 失败：%s" % [str(command.get("type", "")), str(result.get("reason", ""))])
			break
		if commands > MAX_COMMANDS_PER_MATCH:
			failed.append("指令数超过安全上限，疑似死循环")
			break
	turns = int(controller.state.turn_number)

	var ended: bool = bool(controller.state.game_over)
	var winner_text := "平局"
	if ended and not controller.state.is_draw:
		var winner_index: int = int(controller.state.winner_index)
		winner_text = str(db.heroes[str(controller.state.players[winner_index].hero_def.id)].name)
	var summary := {
		"seed": seed,
		"p0": str(db.get_hero(p0_hero).name),
		"p1": str(db.get_hero(p1_hero).name),
		"winner": winner_text,
		"turns": turns,
		"commands": commands,
	}
	_matches.append(summary)

	_check(ended, "seed=%d 对局在 %d 回合内结束" % [seed, MAX_TURNS])
	_check(turns <= MAX_TURNS, "seed=%d 回合数 %d ≤ %d" % [seed, turns, MAX_TURNS])
	_check(failed.is_empty(), "seed=%d 全部指令合法%s" % [
		seed, "" if failed.is_empty() else "（" + "；".join(failed) + "）"])
	_check(commands > 0, "seed=%d 产生有效指令" % seed)
	_check(ended and (controller.state.is_draw or controller.state.winner_index >= 0),
		"seed=%d 胜负或平局结果明确" % seed)


func _pick_deck(decks: YXDeckConfigService, hero_id: String, rng: RandomNumberGenerator) -> Array:
	var candidates: Array = decks.get_decks_for_hero(hero_id)
	if candidates.is_empty():
		return []
	var deck_id := str(candidates[rng.randi_range(0, candidates.size() - 1)])
	return decks.get_cards(deck_id)


func _check(condition: bool, test_name: String) -> void:
	if condition:
		_passed += 1
		print("[PASS] ", test_name)
	else:
		_failures.append(test_name)
		push_error("[FAIL] " + test_name)


func _result() -> Dictionary:
	return {
		"passed": _passed,
		"failures": _failures.duplicate(),
		"matches": _matches.duplicate(true),
	}
