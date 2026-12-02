extends SceneTree
## 里程碑 4 修复版 · UI 集成测试：真实实例化开局与对战界面，
## 驱动完整回合及真实控件信号（出牌 + 战吼目标 + 攻击 + 技能 + 交接 + 结算返回）。
## 用法：godot --headless --path . --script res://tests/test_ui_integration.gd

const DatabaseScript = preload("res://scripts/data/card_database.gd")
const DeckConfigScript = preload("res://scripts/services/deck_config_service.gd")
const ControllerScript = preload("res://scripts/engine/match_controller.gd")
const StartScreenScript = preload("res://scripts/ui/start_screen.gd")
const BattleScreenScript = preload("res://scripts/ui/battle_screen.gd")
const MainScript = preload("res://scripts/ui/main.gd")

const LIBRARY_PATH := "res://data/card_library_v0.1.2.json"
const DECKS_PATH := "res://data/decks.json"

var _passed := 0
var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	print("《异学命途》UI 集成冒烟测试")
	var db = DatabaseScript.load_from_path(LIBRARY_PATH)
	_check(db.valid, "数据层加载成功")
	var decks = DeckConfigScript.load_from_path(DECKS_PATH, db)
	_check(decks.valid, "卡组配置加载成功")

	# 实例化开局界面并挂载到场景树根。
	var root := Node.new()
	root.name = "SmokeRoot"
	self.root.add_child(root)

	var start_screen = StartScreenScript.new()
	root.add_child(start_screen)
	start_screen.setup(db, decks)
	_check(start_screen != null and start_screen.get_parent() == root, "开局界面实例化并挂载")
	_check(start_screen.get_child_count() > 0, "开局界面渲染出子控件（8英雄+卡组+按钮）")

	# 实例化 MatchController 与对战界面。
	var hero_ids: Array = []
	for hid in db.heroes:
		hero_ids.append(str(hid))
	hero_ids.sort()
	var controller = ControllerScript.new(db)
	var ok = controller.start_match(
		[hero_ids[0], hero_ids[1]],
		[decks.get_cards(decks.get_decks_for_hero(hero_ids[0])[0]),
		 decks.get_cards(decks.get_decks_for_hero(hero_ids[1])[0])],
		4242, 0, false
	)
	_check(ok, "控制器启动对局成功：" + controller.last_error)

	var battle = BattleScreenScript.new()
	root.add_child(battle)
	battle.setup(controller)
	_check(battle != null and battle.get_parent() == root, "对战界面实例化并挂载")
	_check(battle.get_child_count() > 0, "对战界面渲染出子控件")

	# 驱动一次完整回合循环：出牌 → 攻击 → 结束回合 → 交接确认。
	_drive_full_turn(controller)
	_check(controller.state.active_index == 1, "回合循环后切换到玩家1")
	_check(controller.get_active_view()["players"][1]["hand_cards"].size() > 0,
		"玩家1 视角可见手牌（视角过滤正常）")

	await _test_real_control_signals(db, decks, root)
	await _test_game_over_return(root)
	await _test_ai_mode(db, decks, root)
	root.free()
	_print_result()


func _test_real_control_signals(db, decks, root: Node) -> void:
	var controller := ControllerScript.new(db)
	var cards := [
		decks.get_cards(decks.get_decks_for_hero("hero_huangquan")[0]),
		decks.get_cards(decks.get_decks_for_hero("hero_aoruilian")[0]),
	]
	var started := controller.start_match(["hero_huangquan", "hero_aoruilian"], cards, 20250101, 0, false)
	_check(started, "点击交互测试可用新版预组开局")
	if not started:
		return
	var player := controller.state.players[0]
	player.hand.clear()
	for id in ["min_shizhezhe", "min_yanlongshou"]:
		player.hand.append(controller.state.make_card(db.get_card(id), 0, "hand"))
	var battle = BattleScreenScript.new()
	root.add_child(battle)
	battle.setup(controller)
	await process_frame

	var normal_iid := _hand_instance_id(battle, "拾荒者")
	var targeted_iid := _hand_instance_id(battle, "炎龙兽")
	_check(normal_iid > 0 and targeted_iid > 0, "交互夹具包含普通与指向战吼随从")
	if normal_iid < 0 or targeted_iid < 0:
		battle.free()
		return

	_click(_hand_button(battle, normal_iid))
	_check(battle._selected_hand_instance == normal_iid, "点击手牌后选择状态保持")
	_click(battle.get_node("BoardRow0/cell_0"))
	_check(controller.state.players[0].battlefield[0] != null, "点击空战场格完成普通随从部署")

	_click(_hand_button(battle, targeted_iid))
	_click(battle.get_node("BoardRow0/cell_1"))
	_check(battle._selected_hand_instance == targeted_iid and battle._pending_play_slot == 1,
		"指向战吼先保留手牌并记录部署槽位")
	var hp_before: int = controller.state.players[1].health
	_click(battle.get_node("HeroPanel1"))
	_check(controller.state.players[0].battlefield[1] != null, "选择英雄目标后完成指向战吼随从部署")
	_check(controller.state.players[1].health == hp_before - 1, "指向战吼通过真实英雄点击结算伤害")

	var attacker = controller.state.players[0].battlefield[0]
	attacker.summoning_sick = false
	battle._refresh(controller.get_active_view())
	hp_before = controller.state.players[1].health
	_click(battle.get_node("BoardRow0/cell_0"))
	_check(battle._selected_attacker_instance == attacker.instance_id, "点击随从后攻击者选择状态保持")
	_click(battle.get_node("HeroPanel1"))
	_check(controller.state.players[1].health == hp_before - attacker.attack, "点击敌方英雄完成随从攻击")

	controller.state.players[0].current_coins = 2
	battle._refresh(controller.get_active_view())
	var hand_before: int = controller.state.players[0].hand.size()
	_click(_find_child_by_name(battle, "SkillButton"))
	_check(controller._pending_interaction.get("kind", "") == "discover", "点击黄泉技能弹出发现交互")
	var discover_button := _first_button(battle._pending_box)
	_check(discover_button != null, "发现候选以真实按钮显示")
	if discover_button != null:
		_click(discover_button)
	_check(controller.state.players[0].hand.size() == hand_before + 1, "点击发现候选后镜像进入手牌")

	_click(_find_child_by_name(battle, "EndTurnButton"))
	_check(bool(controller.get_active_view()["handoff_pending"]), "结束回合按钮打开交接遮罩")
	_click(_find_child_by_name(battle, "AcknowledgeButton"))
	await process_frame
	_check(controller.state.active_index == 1, "我已就位按钮切换到玩家1")
	_check(_hero_panel_has_text(battle.get_node("HeroPanel0"), "奥瑞利安·索尔"),
		"交接后下方英雄同步轮换为当前玩家")

	_click(_find_child_by_name(battle, "SkillButton"))
	_check(battle._hero_power_selecting, "点击奥瑞利安技能进入目标选择")
	hp_before = controller.state.players[0].health
	_click(battle.get_node("HeroPanel1"))
	_check(controller.state.players[0].health == hp_before - 1, "点击英雄目标完成奥瑞利安技能")

	var returned := [false]
	battle.return_requested.connect(func(): returned[0] = true)
	_click(_find_child_by_name(battle, "SurrenderButton"))
	var return_button := _find_child_by_name(battle, "ReturnButton")
	_check(return_button != null, "投降结算页提供返回主界面按钮")
	if return_button != null:
		_click(return_button)
	_check(returned[0], "结算返回按钮发出界面切换信号")
	battle.free()


func _test_game_over_return(root: Node) -> void:
	var main = MainScript.new()
	root.add_child(main)
	var deck_id: String = main._deck_service.get_decks_for_hero("hero_huangquan")[0]
	main._on_start_requested("hero_huangquan", deck_id)
	var battle = main._battle_screen
	_click(_find_child_by_name(battle, "SurrenderButton"))
	_click(_find_child_by_name(battle, "ReturnButton"))
	await process_frame
	_check(main._battle_screen == null and main._start_screen != null, "结算返回按钮实际恢复开局界面")
	main.free()


func _test_ai_mode(db, decks, root: Node) -> void:
	var start = StartScreenScript.new()
	root.add_child(start)
	start.setup(db, decks)
	_check(start._mode == "matchmaking", "默认联机模式为匹配对战")
	start._set_mode("room")
	_check(start._online_panel.visible and start._room_join_row.visible, "开房间：服务器配置与房间号输入区可见")
	start._set_mode("ai")
	_check(start._ai_panel.visible, "人机：AI 对手选择区可见")
	_check(start._ai_hero_select.item_count == 11, "人机：AI 英雄下拉含随机和十名英雄")
	start._choose_hero("hero_huangquan")
	var player_deck: String = ""
	for deck_id in start._deck_buttons:
		if not start._deck_buttons[deck_id].disabled:
			player_deck = str(deck_id)
			break
	_check(not player_deck.is_empty(), "人机：存在与所选英雄职业匹配的卡组")
	start._choose_deck(player_deck)
	var ai_hero_index := -1
	for index in start._ai_hero_select.item_count:
		if str(start._ai_hero_select.get_item_metadata(index)) == "hero_aoruilian":
			ai_hero_index = index
			break
	_check(ai_hero_index >= 0, "人机：可选择指定 AI 英雄")
	start._ai_hero_select.select(ai_hero_index)
	start._on_ai_hero_selected(ai_hero_index)
	var ai_deck_ok: bool = start._ai_deck_select.item_count > 1
	_check(ai_deck_ok, "人机：AI 卡组下拉按英雄职业过滤")
	if start._ai_deck_select.item_count > 1:
		start._ai_deck_select.select(1)
	var captured: Array = []
	start.ai_start_requested.connect(
		func(p_hero: String, _p_deck: String, a_hero: String, _a_deck: String):
			captured.append([p_hero, a_hero])
	)
	start._on_confirm()
	_check(captured.size() == 1 and captured[0][0] == "hero_huangquan" and captured[0][1] == "hero_aoruilian",
		"人机：开始信号携带玩家与 AI 英雄")
	start.free()

	var main = MainScript.new()
	main.ai_action_delay = 0.0
	root.add_child(main)
	var player_deck_id: String = main._deck_service.get_decks_for_hero("hero_huangquan")[0]
	var ai_deck_id: String = main._deck_service.get_decks_for_hero("hero_aoruilian")[0]
	main._on_ai_start_requested("hero_huangquan", player_deck_id, "hero_aoruilian", ai_deck_id)
	var battle = main._battle_screen
	_check(battle != null and battle._ai_slots.has(1), "人机：对战界面注册 AI 座位")
	_check(main._controller.state.active_index == 0, "人机：玩家优先行动")

	main._controller.issue_command({"type": "mulligan", "instance_ids": []})
	for frame in 150:
		await process_frame
		if main._controller.get_active_view()["phase"] == "main" and not battle._ai_running:
			break

	var ai_view: Dictionary = main._controller.get_view(1)
	battle._render_hand(ai_view["players"], 1, false, false)
	_check(battle._hand_box._order.is_empty(), "人机：AI 手牌对玩家不可见")
	battle._refresh(main._controller.get_active_view())
	battle._overlay.render_overlay(main._controller.get_view(1), false, false, true, "奥瑞利安·索尔", [1])
	_check(battle._overlay.visible and _find_child_by_name(battle._overlay, "AiTurnBanner") != null,
		"人机：AI 回合显示“对手行动中”提示")
	_check(_find_child_by_name(battle._overlay, "AcknowledgeButton") == null,
		"人机：AI 回合提示不要求玩家确认")
	battle._refresh(main._controller.get_active_view())

	_click(_find_child_by_name(battle, "EndTurnButton"))
	var returned := false
	for _frame in 900:
		await process_frame
		if main._controller.state.active_index == 0 and main._controller.state.turn_number >= 3 \
			and not battle._ai_running:
			returned = true
			break
	_check(returned, "人机：AI 自动完成回合并交回玩家")
	_check(not bool(main._controller.get_active_view().get("handoff_pending", false)),
		"人机：AI 回合结束后自动确认交接")
	_check(not battle._hand_box._order.is_empty(), "人机：玩家回合手牌恢复显示")
	main.free()


func _hand_instance_id(battle, card_name: String) -> int:
	var active: int = battle._view["active_index"]
	for card in battle._view["players"][active]["hand_cards"]:
		if str(card.get("name", "")) == card_name:
			return int(card["instance_id"])
	return -1


func _hand_button(battle, instance_id: int) -> Button:
	for child in battle._hand_box.get_children():
		if child is Button and int(child.get_meta("instance_id", -1)) == instance_id:
			return child
	return null


func _first_button(node: Node) -> Button:
	for child in node.get_children():
		if child is Button:
			return child
		var found := _first_button(child)
		if found != null:
			return found
	return null


func _find_child_by_name(node: Node, child_name: String) -> Node:
	if node == null:
		return null
	for child in node.get_children():
		if child.name == child_name:
			return child
		var found := _find_child_by_name(child, child_name)
		if found != null:
			return found
	return null


func _hero_panel_has_text(panel: Panel, text: String) -> bool:
	for child in panel.get_children():
		if child is Label and child.text.contains(text):
			return true
	return false


func _click(control: Control) -> void:
	if control == null:
		return
	if control is Button:
		control.pressed.emit()
		return
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	control.gui_input.emit(event)


func _drive_full_turn(controller) -> void:
	var state = controller.state
	# 用测试卡替换手牌以走真实指令路径。
	var hand: Array = state.players[0].hand
	hand.clear()
	var card = state.make_card(db_get_minion(), 0, "hand")
	hand.append(card)
	state.players[0].current_coins = 10

	var played = controller.issue_command({
		"type": "play_card", "player": 0,
		"instance_id": card.instance_id, "slot": 2,
	})
	_check(bool(played.get("ok", false)), "UI 层调用出牌指令成功")

	var attacker = state.players[0].battlefield[2]
	if attacker != null:
		attacker.summoning_sick = false
		var atk = controller.issue_command({
			"type": "attack", "player": 0,
			"attacker_instance": attacker.instance_id,
			"target_type": "hero", "target_index": -1,
		})
		_check(bool(atk.get("ok", false)), "UI 层调用攻击指令成功")

	var ended = controller.issue_command({"type": "end_turn", "player": 0})
	_check(bool(ended.get("ok", false)), "UI 层调用结束回合成功")
	var ack = controller.issue_command({"type": "acknowledge_handoff"})
	_check(bool(ack.get("ok", false)), "UI 层确认交接成功")


var _tmp_db = null
func db_get_minion():
	var Database = preload("res://scripts/data/card_database.gd")
	if _tmp_db == null:
		_tmp_db = Database.load_from_path(LIBRARY_PATH)
	return _tmp_db.get_card("min_youlang")


func _check(cond: bool, name: String) -> void:
	if cond:
		_passed += 1
		print("[PASS] ", name)
	else:
		_failures.append(name)
		push_error("[FAIL] " + name)


func _print_result() -> void:
	print("----------------------------------------")
	print("UI 集成断言通过：%d；失败：%d" % [_passed, _failures.size()])
	quit(0 if _failures.is_empty() else 1)
