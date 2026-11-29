extends Node
## 阶段三独立 UI 自测场景；不修改冻结测试。

const DatabaseScript = preload("res://scripts/data/card_database.gd")
const DeckConfigScript = preload("res://scripts/services/deck_config_service.gd")
const ControllerScript = preload("res://scripts/engine/match_controller.gd")
const StartScreenScene = preload("res://scenes/start_screen.tscn")
const BattleScreenScene = preload("res://scenes/battle_screen.tscn")
const Factory = preload("res://scripts/ui/ui_factory.gd")
const A = preload("res://scripts/ui/asset_registry.gd")
const P = preload("res://scripts/ui/px_theme.gd")
const LogLocalization = preload("res://scripts/ui/log_localization.gd")
const CombatLogView = preload("res://scripts/ui/components/combat_log.gd")
const T = preload("res://scripts/ui/interaction_tuning.gd")
const DeckEditorSmoke = preload("res://tests/ui/deck_editor_smoke.gd")
const AiVsAiTests = preload("res://tests/test_ai_vs_ai.gd")

var _passed := 0
var _failures: Array[String] = []
var _state_events := 0


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	print("《异学命途》阶段三 UI 自测")
	_check_assets()
	var db = DatabaseScript.load_from_path("res://data/card_library_v0.1.2.json")
	var decks = DeckConfigScript.load_from_path("res://data/decks.json", db)
	_check(db.valid and decks.valid, "冻结数据层与预组加载")
	_check_log_localization(db)
	var start = StartScreenScene.instantiate()
	get_tree().root.add_child(start)
	start.setup(db, decks)
	_check(start._hero_buttons.size() == 9, "开局显示九名英雄")
	start._choose_hero("hero_huangquan")
	_check(start._deck_buttons.size() > 0, "英雄选择联动预组列表")
	print("[SCENE] 开局：2列×4行英雄卡；右侧预组；底部熔金开始按钮。")
	start.free()

	var controller = ControllerScript.new(db)
	controller.start_match(
		["hero_huangquan", "hero_aoruilian"],
		[decks.get_cards(decks.get_decks_for_hero("hero_huangquan")[0]),
		 decks.get_cards(decks.get_decks_for_hero("hero_aoruilian")[0])],
		20250101, 0, false
	)
	controller.subscribe(func(event: String, _payload: Dictionary):
		if event == "state_changed":
			_state_events += 1)
	var battle = BattleScreenScene.instantiate()
	Factory.set_anchors(battle, 0, 0, 1, 1)
	get_tree().root.add_child(battle)
	battle.setup(controller)
	await get_tree().process_frame
	_check(battle.get_node_or_null("HolopixBackground") != null, "对战背景使用 v2 牌桌")
	var iid := _hand_id(battle, "拾荒者")
	_check(iid > 0, "固定种子找到测试随从")
	var hand_button := _hand_button(battle, iid)
	_check(hand_button != null and hand_button.get_theme_stylebox("normal") is StyleBoxTexture,
		"手牌使用 StyleBoxTexture 九宫外框")
	var quality_frame: Node = hand_button.get_node_or_null("QualityFrame") if hand_button != null else null
	_check(quality_frame is TextureRect and str((quality_frame as TextureRect).texture.resource_path).contains("holopix/cards/"),
		"手牌使用 v2 品质卡框")
	_click(hand_button)
	_click(battle.get_node("BoardRow0/cell_0"))
	_check(controller.state.players[0].battlefield[0] != null, "UI 出牌完成选位召唤")
	print("[SCENE] 对战：对手上、我方下；七槽暗石框；手牌费用/攻血/品质框；右侧日志。")
	var attacker = controller.state.players[0].battlefield[0]
	attacker.summoning_sick = false
	battle._refresh(controller.get_active_view())
	var hp_before: int = controller.state.players[1].health
	_click(battle.get_node("BoardRow0/cell_0"))
	_click(battle.get_node("HeroPanel1"))
	_check(controller.state.players[1].health == hp_before - attacker.attack, "UI 攻击指令与伤害刷新")
	_check(battle._status_label.text.contains("主要阶段"), "顶部阶段状态显示中文")
	_check(battle._untranslated_label.text == "未翻译 0", "日志区右上角显示零未翻译计数")
	var untranslated: Array = []
	for log_entry in controller.get_log_entries():
		var localized = LogLocalization.localize_entry(
			log_entry, battle._log_catalog, ["黄泉", "奥瑞利安·索尔"],
			LogLocalization.build_name_index(controller.get_log_entries(), battle._log_catalog)
		)
		untranslated.append_array(localized["untranslated"])
	_check(untranslated.is_empty(), "真实开局、出牌与攻击日志全部中文化：" + ", ".join(untranslated))
	var has_damage_text := false
	for child in battle._log_box.get_children():
		if child is Label and child.text.contains("造成") and child.text.contains("点伤害"):
			has_damage_text = true
	_check(has_damage_text, "日志面板嵌入中文伤害数值")
	if DisplayServer.get_name() != "headless" and "--capture-log" in OS.get_cmdline_user_args():
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		DirAccess.make_dir_recursive_absolute("res://shots")
		var image := get_viewport().get_texture().get_image()
		image.save_png("res://shots/task_a_combat_log.png")
		print("[SCREENSHOT] res://shots/task_a_combat_log.png")
	_click(_find_child(battle, "EndTurnButton"))
	_click(_find_child(battle, "AcknowledgeButton"))
	await get_tree().process_frame
	_check(controller.state.active_index == 1, "结束回合与交接完成")
	_check(_state_events >= 2, "事件→订阅→刷新链路连续")
	_check(_hero_has_text(battle.get_node("HeroPanel0"), "奥瑞利安·索尔"), "交接后下方英雄同步轮换")
	print("[SCENE] 交接：全屏压暗隐藏手牌；确认后奥瑞利安移至下方，黄泉及随从移至上方。")
	battle.free()
	await _check_hand_fan_geometry()
	var deck_smoke := DeckEditorSmoke.new()
	deck_smoke.auto_quit = false
	get_tree().root.add_child(deck_smoke)
	var deck_result: Dictionary = await deck_smoke.run()
	_passed += int(deck_result["passed"])
	_failures.append_array(deck_result["failures"])
	deck_smoke.free()
	var ai_result: Dictionary = AiVsAiTests.new().run()
	_passed += int(ai_result["passed"])
	_failures.append_array(ai_result["failures"])
	print("----------------------------------------")
	print("阶段三 UI 断言通过：%d；失败：%d" % [_passed, _failures.size()])
	get_tree().quit(0 if _failures.is_empty() else 1)


func _check_hand_fan_geometry() -> void:
	## 真扇形：弧心在手牌区下方，九张牌应呈现上凸弧与两侧内倾。
	var hand = preload("res://scripts/ui/components/hand_area.gd").new()
	hand.size = Vector2(940, 200)
	get_tree().root.add_child(hand)
	await get_tree().process_frame
	var cards: Array = []
	for index in 9:
		cards.append({
			"instance_id": 900 + index, "card_id": "min_shizhezhe", "name": "拾荒者",
			"card_type": "minion", "cost": 2, "attack": 2, "health": 3, "playable": true,
		})
	hand.render_cards(cards, -1, false, false)
	await get_tree().process_frame
	var centers: Array[Vector2] = []
	var rotations: Array[float] = []
	for iid in hand._order:
		var target: Dictionary = hand._targets[iid]
		var card_size: Vector2 = hand._cards[iid].size
		centers.append(Vector2(target["position"]) + card_size * 0.5)
		rotations.append(float(target["rotation"]))
	_check(centers.size() == 9, "满编九张手牌全部进入扇形布局")
	var middle_drop := centers[0].y - centers[4].y
	_check(middle_drop > 20.0 and centers[8].y > centers[4].y,
		"手牌弧线上凸：中间比两侧高 %.1fpx" % middle_drop)
	_check(absf(rotations[4]) < 1.0 and rotations[0] > 3.0 and rotations[8] < -3.0,
		"中间近乎直立、两侧向弧心内倾")
	var radius := _circumradius(centers[0], centers[4], centers[8])
	var expected_radius: float = maxf(T.FAN_ARC_MIN_RADIUS, 720.0 * T.FAN_ARC_RADIUS_SCREEN_RATIO)
	_check(absf(radius - expected_radius) < expected_radius * 0.05,
		"弧半径约等于屏高×%.2f（实际 %.0f）" % [T.FAN_ARC_RADIUS_SCREEN_RATIO, radius])
	_check(absf((centers[0].x + centers[8].x) * 0.5 - 470.0) < 2.0, "扇形以手牌区中心对称")

	hand.render_cards(cards.slice(0, 8), -1, false, false)
	await get_tree().process_frame
	var centers8: Array[Vector2] = []
	for iid in hand._order:
		var target8: Dictionary = hand._targets[iid]
		centers8.append(Vector2(target8["position"]) + hand._cards[iid].size * 0.5)
	_check(centers8.size() == 8 and (centers8[0].x + centers8[7].x) * 0.5 > 465.0
		and (centers8[0].x + centers8[7].x) * 0.5 < 475.0, "减少一张后弧线连续重排并保持居中")
	var hover_iid: int = hand._order[3]
	hand._hovered_instance = hover_iid
	hand._layout_cards(false)
	var hover_target: Dictionary = hand._targets[hover_iid]
	_check(is_zero_approx(float(hover_target["rotation"]))
		and float(hover_target["scale"].x) > 1.0, "悬停抬起与新扇形坐标兼容")
	hand.free()


func _circumradius(a: Vector2, b: Vector2, c: Vector2) -> float:
	var ab: float = a.distance_to(b)
	var bc: float = b.distance_to(c)
	var ca: float = c.distance_to(a)
	var area := absf((b.x - a.x) * (c.y - a.y) - (c.x - a.x) * (b.y - a.y)) * 0.5
	if area < 0.001:
		return 0.0
	return ab * bc * ca / (4.0 * area)


func _check_log_localization(db) -> void:
	var catalog: Dictionary = LogLocalization.catalog_from_database(db)
	var phases := {
		"ready": "准备阶段", "start": "开始阶段", "draw": "抽牌阶段",
		"main": "主要阶段", "end": "结束阶段", "cleanup": "清除阶段",
	}
	for key in phases:
		_check(LogLocalization.phase_name(key) == phases[key], "阶段翻译：" + key)
	var keywords := {
		"charge": "冲锋", "taunt": "嘲讽", "rush": "突袭", "stealth": "潜行",
		"flying": "飞行", "frozen": "冻结", "reborn": "复生",
		"deathrattle": "亡语", "battlecry": "战吼",
	}
	for key in keywords:
		_check(LogLocalization.keyword_name(key) == keywords[key], "关键词翻译：" + key)
	var classes := {"neutral": "中立", "druid": "德鲁伊", "hunter": "猎人", "mage": "法师", "rogue": "潜行者", "warlock": "术士"}
	for key in classes:
		_check(LogLocalization.hero_class_name(key) == classes[key], "职业翻译：" + key)
	var samples := [
		["damage", {"value": 3}, "造成3点伤害"],
		["heal", {"value": 4}, "恢复4点生命"],
		["buff", {"attack": 2, "health": 1}, "获得+2/+1"],
		["summon", {"card_id": "min_shizhezhe"}, "召唤【拾荒者】"],
		["draw", {"card_id": "min_shizhezhe"}, "抽一张牌"],
		["discard", {"card_id": "min_shizhezhe"}, "弃掉【拾荒者】"],
		["destroy", {"card_id": "min_shizhezhe"}, "消灭【拾荒者】"],
		["freeze", {}, "冻结"],
		["gain_coin", {"value": 2, "kind": "temp"}, "获得2枚杀币（临时）"],
		["gain_armor", {"value": 5}, "获得5点护甲"],
		["equip", {"card_id": "min_shizhezhe"}, "使用装备牌【拾荒者】"],
		["mark", {}, "标记"],
		["choose_one", {}, "抉择"],
		["discover", {}, "发现"],
		["revive", {}, "复活"],
	]
	for sample in samples:
		var entry := {
			"phase": "main", "event": "hero_damaged", "source_id": "hero_huangquan",
			"action": sample[0], "targets": [1], "data": sample[1],
		}
		var localized: Dictionary = LogLocalization.localize_entry(entry, catalog, ["黄泉", "奥瑞利安·索尔"])
		_check(localized["text"].contains(sample[2]) and localized["untranslated"].is_empty(),
			"动作翻译与数值：" + sample[0])
		_check(localized["text"].contains("黄泉") and localized["text"].contains("奥瑞利安·索尔"),
			"来源与目标使用中文名：" + sample[0])
	var unknown := {
		"phase": "future_phase", "event": "future_event", "source_id": "system",
		"action": "future_action", "targets": [], "data": {},
	}
	var log_view := CombatLogView.new()
	get_tree().root.add_child(log_view)
	log_view.render_entries([unknown], catalog, ["黄泉", "奥瑞利安·索尔"])
	var unknown_text := str(log_view.get_child(0).text)
	_check(unknown_text.contains("future_phase") and unknown_text.contains("future_event")
		and unknown_text.contains("future_action"), "未命中键保留原值且不留白")
	_check(log_view.untranslated_count == 3, "未命中键计入未翻译计数")
	log_view.free()


func _check_assets() -> void:
	for rarity in ["basic", "common", "rare", "epic", "legendary"]:
		_check(A.quality_border(rarity) != null, "%s 品质边框可加载" % rarity)
		_check(A.card_frame(rarity) != null, "%s v2 卡框可加载" % rarity)
	_check(A.is_precolored(A.card_frame("common")), "v2 卡框标记为自带配色")
	for state in ["normal", "hover", "pressed", "disabled"]:
		_check(A.button_texture(state) != null, "v2 按钮 %s 可加载" % state)
	for kind in ["portrait", "attack", "armor", "health_slot", "health_fill"]:
		_check(A.hero_art(kind) != null, "v2 英雄部件 %s 可加载" % kind)
	_check(A.background("battle") != null and A.background("menu") != null, "v2 战场/主菜单背景可加载")
	for kind in ["kill_coin", "title_strip", "results_banner", "progress"]:
		_check(A.decor(kind) != null, "v2 装饰件 %s 可加载" % kind)
	_check(A.token_texture("魂种") != null and A.token_texture("狼") != null and A.token_texture("小鬼") != null, "v2 衍生物贴图可加载")
	_check(A.panel_texture("normal") != null, "九宫格面板可加载")
	_check(A.panel_texture("dialog") != null, "弹窗面板可加载")
	_check(A.card_back() != null, "卡背图集区域可加载")
	_check(A.icon("attack") != null and A.icon("health") != null and A.icon("coin") != null, "攻血费用图标可加载")
	_check(A.texture(A.CURSOR) != null, "PC 光标可加载")
	_check(ResourceLoader.exists(P.FONT_CJK) and ResourceLoader.exists(P.FONT_TITLE) and ResourceLoader.exists(P.FONT_NUMBER), "三类字体可加载")
	_check(A.audio("res://assets/audio/cards/card-place-1.ogg") != null, "出牌音效可加载")


func _hand_id(battle, card_name: String) -> int:
	for card in battle._view["players"][0]["hand_cards"]:
		if str(card.get("name", "")) == card_name:
			return int(card["instance_id"])
	return -1


func _hand_button(battle, iid: int) -> Button:
	for child in battle._hand_box.get_children():
		if child is Button and int(child.get_meta("instance_id", -1)) == iid:
			return child
	return null


func _find_child(node: Node, child_name: String) -> Node:
	if node == null:
		return null
	for child in node.get_children():
		if child.name == child_name:
			return child
		var found := _find_child(child, child_name)
		if found != null:
			return found
	return null


func _hero_has_text(panel: Panel, text: String) -> bool:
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


func _check(condition: bool, test_name: String) -> void:
	if condition:
		_passed += 1
		print("[PASS] ", test_name)
	else:
		_failures.append(test_name)
		push_error("[FAIL] " + test_name)
