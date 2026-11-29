extends SceneTree
## 数值测试基准：测量 AI 对局单局耗时与基本统计。
## 用法：godot --headless --path <项目> --script res://tests/balance/bench.gd

const DatabaseScript = preload("res://scripts/data/card_database.gd")
const DeckConfigScript = preload("res://scripts/services/deck_config_service.gd")
const ControllerScript = preload("res://scripts/engine/match_controller.gd")
const AiStrategy = preload("res://scripts/ai/ai_strategy.gd")

const LIBRARY_PATH := "res://data/card_library_v0.1.2.json"
const DECKS_PATH := "res://data/decks.json"
const MAX_TURNS := 200
const MAX_COMMANDS := 40000


func _initialize() -> void:
	var started_at := Time.get_ticks_msec()
	var db = DatabaseScript.load_from_path(LIBRARY_PATH)
	var decks = DeckConfigScript.load_from_path(DECKS_PATH, db)
	if not db.valid or not decks.valid:
		print("LOAD_FAIL ", db.errors, decks.errors)
		quit(1)
		return
	print("DB_OK ", db.startup_summary())
	var deck_ids: Array = []
	for entry in decks.list_decks():
		deck_ids.append(str(entry["id"]))
	deck_ids.sort()
	print("DECK_IDS ", deck_ids)

	var pairs := [
		["deck_jisi", "deck_jisi"],
		["deck_jisi", "deck_leikesa"],
		["deck_xiaoyan", "deck_huangquan"],
	]
	for pair in pairs:
		var t0 := Time.get_ticks_msec()
		var n := 40
		var turns_total := 0
		var p0_wins := 0
		var errors := 0
		for i in n:
			var seed := 1000 + i
			var r := _run_match(db, decks, "hero_jisi", str(pair[0]), str(pair[1]), seed)
			turns_total += int(r["turns"])
			if bool(r["p0_win"]):
				p0_wins += 1
			if not bool(r["ok"]):
				errors += 1
		var dt := Time.get_ticks_msec() - t0
		print("BENCH %s vs %s n=%d total_ms=%d per_match_ms=%.2f avg_turns=%.1f p0_win=%d errors=%d" % [
			pair[0], pair[1], n, dt, float(dt) / n, float(turns_total) / n, p0_wins, errors])
	print("TOTAL_MS ", Time.get_ticks_msec() - started_at)
	quit(0)


func _run_match(db: YXCardDatabase, decks: YXDeckConfigService, hero_id: String, deck_a: String, deck_b: String, seed: int) -> Dictionary:
	var ca: Array = decks.get_cards(deck_a)
	var cb: Array = decks.get_cards(deck_b)
	var controller = ControllerScript.new(db)
	if not controller.start_match([hero_id, hero_id], [ca, cb], seed, 0):
		return {"ok": false, "turns": 0, "p0_win": false}
	var strategies := [AiStrategy.new(0, db), AiStrategy.new(1, db)]
	var commands := 0
	var ok := true
	while not controller.state.game_over and controller.state.turn_number <= MAX_TURNS:
		if bool(controller.get_view(0).get("handoff_pending", false)):
			var ack: Dictionary = controller.issue_command({"type": "acknowledge_handoff"})
			if not bool(ack.get("ok", false)):
				ok = false
				break
			continue
		var active: int = controller.state.active_index
		var view: Dictionary = controller.get_view(active)
		var strategy = strategies[active]
		var command: Dictionary = strategy.next_command(view)
		if command.is_empty():
			command = {"type": "end_turn", "player": active}
		var result: Dictionary = controller.issue_command(command)
		commands += 1
		if not bool(result.get("ok", false)):
			if not _printed_error:
				_printed_error = true
				print("CMD_FAIL turn=%d cmd=%s reason=%s" % [int(controller.state.turn_number), str(command), str(result.get("reason", ""))])
			ok = false
			break
		if commands > MAX_COMMANDS:
			ok = false
			break
	var p0_win: bool = controller.state.game_over and not controller.state.is_draw and int(controller.state.winner_index) == 0
	return {"ok": ok, "turns": int(controller.state.turn_number), "p0_win": p0_win}
