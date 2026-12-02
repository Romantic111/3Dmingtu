extends SceneTree
## 任务 C+D 专项 UI 测试：真实手牌控件链路、详情浮层与攻击状态渲染。

const DatabaseScript = preload("res://scripts/data/card_database.gd")
const DeckConfigScript = preload("res://scripts/services/deck_config_service.gd")
const ControllerScript = preload("res://scripts/engine/match_controller.gd")
const BattleScreenScript = preload("res://scripts/ui/battle_screen.gd")
const HandAreaScript = preload("res://scripts/ui/components/hand_area.gd")
const CardViewScript = preload("res://scripts/ui/components/card_view.gd")
const AttackStatus = preload("res://scripts/ui/attack_status.gd")
const EffectFormatter = preload("res://scripts/ui/effect_formatter.gd")
const T = preload("res://scripts/ui/interaction_tuning.gd")

var _passed: int = 0
var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	print("《异学命途》任务 C+D UI 专项测试")
	var db = DatabaseScript.load_from_path("res://data/card_library_v0.1.2.json")
	var decks = DeckConfigScript.load_from_path("res://data/decks.json", db)
	var controller = ControllerScript.new(db)
	controller.start_match(
		["hero_huangquan", "hero_aoruilian"],
		[decks.get_cards(decks.get_decks_for_hero("hero_huangquan")[0]),
		 decks.get_cards(decks.get_decks_for_hero("hero_aoruilian")[0])],
		20250101, 0, false
	)
	var player: YXPlayerState = controller.state.players[0]
	player.hand.push_front(controller.state.make_card(db.get_card("min_shizhezhe"), 0, "hand"))
	var battle = BattleScreenScript.new()
	battle.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(battle)
	battle.setup(controller, db)
	await process_frame
	await create_timer(0.05).timeout
	await _test_hand_chain(battle, controller)
	await _capture("task_cd_hand.png")
	await _test_details(battle)
	_test_all_hero_descriptions(battle)
	_test_missing_description_report()
	await _test_fan_and_draw()
	await _test_attack_states(battle)
	battle.free()
	await process_frame
	await process_frame
	print("----------------------------------------")
	print("任务 C+D UI 断言通过：%d；失败：%d" % [_passed, _failures.size()])
	quit(0 if _failures.is_empty() else 1)


func _test_hand_chain(battle, controller) -> void:
	var hand = battle._hand_box
	var iid := _hand_id(battle, "拾荒者")
	_check(iid > 0, "测试手牌包含可拖拽随从")
	if iid < 0:
		return
	var card = hand.get_card(iid)
	var original_order: Array = hand._order.duplicate()
	var original_target: Vector2 = hand._targets[iid]["position"]
	var index := original_order.find(iid)
	var neighbor_id: int = original_order[mini(index + 1, original_order.size() - 1)]
	var neighbor_before: Vector2 = hand._targets[neighbor_id]["position"]
	card.mouse_entered.emit()
	await create_timer(T.HOVER_TWEEN_SECONDS + 0.04).timeout
	_check(hand._hovered_instance == iid and card.z_index == 100, "悬停手牌置顶")
	_check(card.scale.x >= T.HOVER_SCALE - 0.02 and card.position.y < original_target.y, "0.12秒内抬起并放大1.15倍")
	var tooltip = battle._hand_tooltip
	_check(tooltip != null and tooltip.visible and tooltip.visible_instance_id() == iid, "悬停手牌显示效果提示框")
	_check(tooltip != null and not tooltip._effect_label.text.strip_edges().is_empty(), "手牌效果提示框包含卡牌效果文本")
	if neighbor_id != iid:
		var neighbor_after: Vector2 = hand._targets[neighbor_id]["position"]
		_check(not is_equal_approx(neighbor_before.x, neighbor_after.x), "相邻手牌向两侧让位")
	var slot: Control = battle.get_node("BoardRow0/cell_0")
	var slot_center := slot.get_global_rect().get_center()
	hand.pointer_press(iid, card.global_position + card.size * 0.5)
	hand.pointer_move(slot_center)
	await create_timer(0.05).timeout
	hand._process(0.0)
	_check(tooltip != null and not tooltip.visible, "开始拖拽手牌时自动隐藏效果提示框")
	_check(hand.is_dragging() and hand.is_aiming(), "拖出手牌阈值后进入瞄准态")
	_check(absf(card.rotation_degrees) <= T.DRAG_MAX_TILT_DEGREES, "速度倾斜不超过22度")
	_check(card._aim.visible and card._sweep.material != null, "瞄准描边与斜向扫光已启用")
	var impacts_before: int = battle._impact.impact_count
	var hand_count := original_order.size()
	hand.pointer_release(slot_center)
	_check(hand.is_flying(iid), "成功打出的手牌沿弧线飞往槽位")
	var airborne := hand._flights.get(iid) as Control
	var departure := airborne.position if airborne != null else Vector2.ZERO
	await create_timer(T.PLAY_FLIGHT_SECONDS * 0.45).timeout
	_check(airborne != null and airborne.position.y < departure.y and hand.is_flying(iid), "飞行中牌面先抬升")
	_check(battle._impact.impact_count == impacts_before, "出牌先飞行，冲击在落地时发生")
	await create_timer(T.PLAY_FLIGHT_SECONDS * 0.60).timeout
	battle._impact._process(0.01)
	_check(controller.state.players[0].battlefield[0] != null, "拖到合法空格松手发出真实出牌指令")
	_check(battle._impact.impact_count > impacts_before, "随从落地触发震屏")
	_check(battle._camera.offset.length() <= T.CAMERA_SHAKE_AMPLITUDE_PIXELS + 0.01, "震屏Camera2D.offset幅度不超过4px")
	_check(battle._camera.offset != Vector2.ZERO, "震屏期间Camera2D.offset实际变化")
	_check(hand._order.size() == hand_count - 1, "出牌后扇形手牌数量即时重排")
	await create_timer(T.CAMERA_SHAKE_SECONDS).timeout
	_check(battle._camera.offset == Vector2.ZERO, "震屏结束恢复零偏移")
	var remaining: int = hand._order[0]
	var remaining_card = hand.get_card(remaining)
	hand.pointer_press(remaining, remaining_card.global_position + remaining_card.size * 0.5)
	hand.pointer_move(Vector2(1150, 260))
	await create_timer(0.02).timeout
	hand.pointer_release(Vector2(1150, 260))
	_check(hand._order.has(remaining), "非法区域松手保留手牌并执行回弹")
	_check(hand._return_ranks(remaining).size() == hand._order.size(), "回弹从松手牌向两侧生成0.04秒错峰顺序")


func _test_details(battle) -> void:
	var hand = battle._hand_box
	if hand._order.is_empty():
		_check(false, "详情测试仍有手牌")
		return
	var iid: int = hand._order[0]
	var card = hand.get_card(iid)
	hand.pointer_press(iid, card.global_position + card.size * 0.5)
	hand._process(T.LONG_PRESS_SECONDS + 0.01)
	_check(battle._detail_overlay.visible and battle._detail_overlay.body_text.length() > 0, "长按手牌0.4秒显示完整详情")
	_check(battle._detail_overlay.body_text.contains("效果：")
		and not battle._detail_overlay.body_text.contains("描述缺失")
		and not _has_structure_text(battle._detail_overlay.body_text), "C7 卡牌详情显示玩家文本且不显示 JSON")
	EffectFormatter.reset_missing_description_report()
	var fallback := EffectFormatter.card_details(null)
	_check(fallback == "描述缺失", "C7 缺文案时回退为描述缺失")
	_check(not fallback.contains("{") and not fallback.contains("effects"), "C7 缺文案不回退 JSON")
	EffectFormatter.reset_missing_description_report()
	hand.pointer_release(card.global_position + card.size * 0.5)
	_check(not battle._detail_overlay.visible, "长按详情松手关闭")
	battle._on_hand_detail_requested(iid, Vector2.ZERO, true)
	_check(battle._detail_overlay.visible and hand._detail_suspended_instance == iid, "右键详情只暂停该牌拖拽")
	hand.pointer_press(iid, Vector2.ZERO)
	_check(hand._pointer_instance < 0, "详情打开时被查看手牌不响应拖拽")
	battle._detail_overlay.close()
	_check(hand._detail_suspended_instance < 0, "详情关闭恢复该牌拖拽")
	var own_hero: Control = battle.get_node("HeroPanel0")
	_right_click(own_hero)
	_check(battle._detail_overlay.visible and battle._detail_overlay.body_text.contains("技能："), "右键己方英雄显示职业技能详情")
	await _capture("task_cd_hero_detail.png")
	var enemy_hero: Control = battle.get_node("HeroPanel1")
	_right_click(enemy_hero)
	_check(battle._detail_overlay.visible and battle._detail_overlay.body_text.contains("奥瑞利安"), "右键对手英雄同样显示公开详情")
	_right_click(enemy_hero)
	_check(not battle._detail_overlay.visible, "再次右键同一英雄关闭详情")
	var star_player: Dictionary = battle._view["players"][0].duplicate(true)
	star_player["hero_id"] = "hero_jisi"
	star_player["hero_name"] = "祭祀"
	star_player["hero_skill"] = battle._database.get_hero("hero_jisi").skill
	star_player["index"] = 0
	battle._hero_power_uses["0:hero_jisi"] = 2
	battle._on_hero_detail_requested(star_player, "hero:0", true)
	_check(battle._detail_overlay.body_text.contains("本局限3次，剩余1次"), "限次技能实时显示整局剩余次数")
	battle._detail_overlay.close()


func _test_all_hero_descriptions(battle) -> void:
	for hero_id in battle._database.heroes:
		var hero = battle._database.get_hero(str(hero_id))
		var player: Dictionary = battle._view["players"][0].duplicate(true)
		player["hero_id"] = hero.id
		player["hero_name"] = hero.name
		player["hero_skill"] = hero.skill
		player["index"] = 0
		battle._on_hero_detail_requested(player, "hero:0", true)
		var body: String = battle._detail_overlay.body_text
		_check(body.contains(str(hero.skill.get("text", ""))), "英雄弹层使用 skill.text：" + hero.id)
		_check(not _has_structure_text(body), "英雄弹层禁止结构化效果：" + hero.id)
		battle._detail_overlay.close()


func _test_missing_description_report() -> void:
	EffectFormatter.reset_missing_description_report()
	var def := YXCardDef.new()
	def.id = "test_missing_text"
	def.name = "缺文案测试卡"
	def.card_type = "minion"
	def.raw = {"effects": [{"trigger": "battlecry", "actions": [{"type": "draw"}]}]}
	var details := EffectFormatter.card_details(def)
	_check(details.contains("效果：描述缺失"), "缺文案显示描述缺失")
	_check(not _has_structure_text(details), "缺文案禁止回退显示 JSON")
	_check(EffectFormatter.missing_description_count == 1, "缺文案计数上报 REPORT")
	EffectFormatter.card_details(def)
	_check(EffectFormatter.missing_description_count == 1, "同一缺文案条目去重计数")
	EffectFormatter.reset_missing_description_report()


func _test_fan_and_draw() -> void:
	var fan = HandAreaScript.new()
	root.add_child(fan)
	fan.position = Vector2.ZERO
	fan.size = Vector2(980, 170)
	var blocked := _synthetic_card(890)
	blocked["playable"] = false
	fan.render_cards([blocked], -1, false, false)
	_check(not fan.get_card(890).disabled, "费用不足手牌仍可拖动并以红框提示")
	var cards: Array = []
	for index in 10:
		cards.append(_synthetic_card(900 + index))
	fan.render_cards(cards, -1, false, false)
	await create_timer(0.03).timeout
	_check(fan._order.size() == 10, "满编10张手牌进入扇形布局")
	var fits := true
	var readable_overlap := true
	for index in fan._order.size():
		var iid: int = fan._order[index]
		var card = fan.get_card(iid)
		var target: Vector2 = fan._targets[iid]["position"]
		fits = fits and target.x >= 0.0 and target.x + card.size.x <= fan.size.x + 0.01
		if index > 0:
			var previous_id: int = fan._order[index - 1]
			var previous: Vector2 = fan._targets[previous_id]["position"]
			var spacing := target.x - previous.x
			readable_overlap = readable_overlap and spacing >= card.size.x * 0.45 and spacing < card.size.x
	_check(fits, "10张牌全部位于手牌区内")
	_check(readable_overlap, "10张牌略微重叠并保留可选区域")
	var left: Vector2 = fan._targets[fan._order[0]]["position"]
	var middle: Vector2 = fan._targets[fan._order[4]]["position"]
	_check(middle.y < left.y, "扇形沿上凸弧线排列")
	fan.pointer_press(900, Vector2(40, 80))
	_check(fan._hovered_instance == 900, "触屏按住同样抬起手牌")
	fan.pointer_release(Vector2(40, 80), true)
	_check(fan._hovered_instance < 0, "触屏松开后手牌回落")
	fan.render_cards(cards.slice(0, 9), -1, false, false)
	await process_frame
	var landed: Array[int] = []
	var freeze_seen: Array[bool] = [false]
	fan.card_landed.connect(func(iid: int):
		landed.append(iid)
		freeze_seen[0] = fan._landing.has(iid))
	fan.render_cards(cards, -1, false, false, [909])
	var drawn = fan.get_card(909)
	_check(drawn.position.x > fan.size.x and drawn.position.y > fan.size.y, "新抽牌从屏幕右下牌库方向飞入")
	await create_timer(T.DRAW_FLIGHT_SECONDS + 0.03).timeout
	_check(landed.has(909) and freeze_seen[0], "抽牌落位触发0.07秒定格与落地信号")
	await create_timer(T.LANDING_FREEZE_SECONDS + 0.03).timeout
	_check(not fan._landing.has(909), "定格结束不锁后续输入")
	fan.free()


func _test_attack_states(battle) -> void:
	var view: Dictionary = battle._view.duplicate(true)
	var states: Array[Dictionary] = [
		{"state": AttackStatus.STATE_READY, "attack": 2, "sick": false, "frozen": false, "can": true},
		{"state": AttackStatus.STATE_EXHAUSTED, "attack": 2, "sick": false, "frozen": false, "can": false},
		{"state": AttackStatus.STATE_SUMMONING_SICK, "attack": 2, "sick": true, "frozen": false, "can": false},
		{"state": AttackStatus.STATE_FROZEN, "attack": 2, "sick": false, "frozen": true, "can": false},
		{"state": AttackStatus.STATE_ZERO_ATTACK, "attack": 0, "sick": false, "frozen": false, "can": false},
	]
	for index in states.size():
		var definition: Dictionary = states[index]
		var minion := _synthetic_minion(5000 + index)
		minion["attack"] = definition["attack"]
		minion["summoning_sick"] = definition["sick"]
		minion["frozen"] = definition["frozen"]
		minion["can_attack"] = definition["can"]
		view["players"][0]["battlefield"][index] = minion
	battle._refresh(view)
	for index in states.size():
		var cell: Control = battle.get_node("BoardRow0/cell_%d" % index)
		var expected: String = states[index]["state"]
		_check(cell.get_meta("attack_state", "") == expected, "渲染层收到状态标记：" + expected)
		var card = _latest_card(cell)
		_check(card != null and card.get_meta("attack_reason", "") == AttackStatus.reason(expected), "长按原因文案匹配：" + expected)
		if expected == AttackStatus.STATE_READY:
			_check(card._attack_frame.visible and cell.mouse_default_cursor_shape == Control.CURSOR_CROSS, "可攻击显示2px绿框与攻击指针")
		else:
			_check(card.modulate == Color(0.6, 0.6, 0.6, 1.0) and cell.mouse_default_cursor_shape == Control.CURSOR_FORBIDDEN,
				"不可攻击压暗0.6并显示禁止指针：" + expected)
	var sick_card = _latest_card(battle.get_node("BoardRow0/cell_2"))
	var frozen_card = _latest_card(battle.get_node("BoardRow0/cell_3"))
	_check(sick_card._sick_icon.visible, "召唤失调显示zzz图标")
	_check(frozen_card._freeze_icon.visible, "冻结显示骨白冰晶图标")
	var charge := _synthetic_minion(5999)
	charge["summoning_sick"] = true
	charge["can_attack"] = false
	charge["keywords"] = ["charge"]
	_check(bool(AttackStatus.minion_state(charge).get("can_attack", false)), "召唤失调但拥有冲锋时保持可攻击状态")
	await _capture("task_cd_attack_states.png")
	view["players"][0]["battlefield"][0]["frozen"] = true
	view["players"][0]["battlefield"][0]["can_attack"] = false
	battle._on_engine_event("state_changed", {"view": view, "logs": [], "command": "test"})
	var changed: Control = battle.get_node("BoardRow0/cell_0")
	_check(changed.get_meta("attack_state", "") == AttackStatus.STATE_FROZEN, "state_changed事件后全量重算可攻击状态")
	var equipped: Dictionary = view["players"][0].duplicate(true)
	equipped["equipment"] = {"name": "测试武器", "attack": 3, "durability": 2}
	equipped["temporary_attack"] = 1
	equipped["armor"] = 2
	view["players"][0] = equipped
	battle._refresh(view)
	var hero: Control = battle.get_node("HeroPanel0")
	_check(hero.get_meta("attack_state", "") == AttackStatus.STATE_READY, "装备且可攻击时英雄头像框收到绿色状态")
	var weapon := hero.get_node("WeaponLabel") as Label
	var armor := hero.get_node("ArmorLabel") as Label
	_check(weapon.text == "4" and armor.text == "2" and weapon.position.x < armor.position.x, "英雄装备与临时攻击合计在左下，护甲在右下")
	battle._on_hero_detail_requested(equipped, "hero:0", true)
	_check(battle._detail_overlay.body_text.contains("装备3+临时1"), "英雄详情显示装备与临时攻击力来源")
	battle._detail_overlay.close()


func _has_structure_text(text: String) -> bool:
	for fragment in ["\"动作\"", "\"候选池\"", "\"保留关键词\"", "\"trigger\"", "\"effects\"", "{", "}"]:
		if text.contains(fragment):
			return true
	return false


func _synthetic_card(iid: int) -> Dictionary:
	return {
		"instance_id": iid, "card_id": "min_youlang", "name": "幽狼", "card_type": "minion",
		"cost": 1, "attack": 2, "health": 2, "rarity": "basic", "keywords": [], "playable": true,
	}


func _synthetic_minion(iid: int) -> Dictionary:
	return {
		"instance_id": iid, "card_id": "min_youlang", "name": "幽狼", "attack": 2, "health": 3,
		"max_health": 3, "rarity": "basic", "keywords": [], "summoning_sick": false,
		"frozen": false, "stealth": false, "can_attack": true,
	}


func _hand_id(battle, card_name: String) -> int:
	var active: int = battle._view["active_index"]
	for card in battle._view["players"][active]["hand_cards"]:
		if str(card.get("name", "")) == card_name:
			return int(card["instance_id"])
	return -1


func _latest_card(cell: Node) -> Button:
	for index in range(cell.get_child_count() - 1, -1, -1):
		var child := cell.get_child(index)
		if child is Button and child.get_script() == CardViewScript and not child.is_queued_for_deletion():
			return child
	return null


func _right_click(control: Control) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_RIGHT
	event.pressed = true
	event.position = control.size * 0.5
	event.global_position = control.global_position + control.size * 0.5
	control.gui_input.emit(event)


func _capture(file_name: String) -> void:
	if DisplayServer.get_name() == "headless" or not "--capture" in OS.get_cmdline_user_args():
		return
	await process_frame
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute("res://shots")
	var result := root.get_texture().get_image().save_png("res://shots/" + file_name)
	_check(result == OK, "实际窗口截图：" + file_name)


func _check(condition: bool, test_name: String) -> void:
	if condition:
		_passed += 1
		print("[PASS] ", test_name)
	else:
		_failures.append(test_name)
		push_error("[FAIL] " + test_name)
