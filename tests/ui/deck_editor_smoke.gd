extends Node
## 任务 B：真实控件路径的组卡、存档、读取、开局与首回合出牌冒烟测试。

const DatabaseScript = preload("res://scripts/data/card_database.gd")
const DeckConfigScript = preload("res://scripts/services/deck_config_service.gd")
const ControllerScript = preload("res://scripts/engine/match_controller.gd")
const DeckEditorScene = preload("res://scenes/deck_editor.tscn")
const MainScene = preload("res://scenes/main.tscn")
const EffectFormatter = preload("res://scripts/ui/effect_formatter.gd")

const TEST_SAVE_PATH := "user://deck_editor_smoke.json"
const TARGET_CARD := "min_shizhezhe"

var auto_quit := true
var _passed := 0
var _failures: Array[String] = []


func _ready() -> void:
	if auto_quit:
		call_deferred("_run_standalone")


func _run_standalone() -> void:
	var result: Dictionary = await run()
	print("----------------------------------------")
	print("任务 B UI 断言通过：%d；失败：%d" % [result["passed"], result["failures"].size()])
	get_tree().quit(0 if result["failures"].is_empty() else 1)


func run() -> Dictionary:
	print("《异学命途》任务 B 卡组编辑器冒烟测试")
	_cleanup_test_save()
	var db = DatabaseScript.load_from_path("res://data/card_library_v0.1.2.json")
	var prebuilt = DeckConfigScript.load_from_path("res://data/decks.json", db)
	_check(db.valid and prebuilt.valid, "任务B依赖冻结数据与预组")
	var editor = DeckEditorScene.instantiate()
	get_tree().root.add_child(editor)
	editor.setup(db, TEST_SAVE_PATH)
	await get_tree().process_frame
	_check(editor._class_buttons.size() == 10, "编辑器提供十名英雄职业入口")
	editor._choose_hero("hero_huangquan")
	_check(editor._pool_buttons.has("spl_liangbai_jushang"), "多职业卡包含本职业即进入卡池")
	_check(_pool_is_sorted(editor), "卡池按费用排序")
	_click(editor._pool_buttons[TARGET_CARD])
	var description := editor._pool_buttons[TARGET_CARD].get_node("CatalogDescription") as Label
	_check(description.text.contains("战吼"), "卡牌详情显示卡库玩家文本")
	_check(not description.text.contains("描述缺失"), "有文案的卡不再回退占位")
	_check(not _has_structure_text(description.text), "卡组编辑器禁止显示结构化效果")
	EffectFormatter.reset_missing_description_report()
	var fallback := EffectFormatter.skill_text({}, "test_missing")
	_check(fallback == "描述缺失", "缺文案时回退为描述缺失")
	_check(not fallback.contains("{") and not fallback.contains("effects"), "缺文案不回退为结构化 JSON")
	_check(EffectFormatter.missing_description_count == 1, "缺文案计入 REPORT 上报计数")
	EffectFormatter.reset_missing_description_report()
	_click(editor._pool_buttons[TARGET_CARD])
	_check(editor._pool_buttons[TARGET_CARD].disabled, "同名两张后卡池卡置灰")
	_check(editor._deck_buttons[TARGET_CARD].text.contains("x2"), "右侧同名卡堆叠显示x2")
	_click(editor._deck_buttons[TARGET_CARD])
	_check(editor._cards.size() == 1 and editor._validation_label.text.contains("当前1张"), "点右侧移除一张并红字提示张数")
	_click(editor._pool_buttons[TARGET_CARD])
	var deck_ids: Array[String] = [TARGET_CARD]
	for card_id in prebuilt.get_cards("deck_huangquan"):
		if not deck_ids.has(card_id):
			deck_ids.append(card_id)
		if deck_ids.size() == 15:
			break
	for card_id in deck_ids:
		if card_id == TARGET_CARD:
			continue
		_click(editor._pool_buttons[card_id])
		_click(editor._pool_buttons[card_id])
	_check(editor._cards.size() == 30 and editor._validate_current().is_empty(), "真实点击组成合法30张卡组")
	_check_validation_negatives(editor, db)
	editor._name_input.text = "冒烟测试卡组"
	await _capture("task_b_deck_editor.png")
	_click(editor._save_button)
	await get_tree().process_frame
	_check(FileAccess.file_exists(TEST_SAVE_PATH), "组卡后保存外部JSON")
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(TEST_SAVE_PATH))
	var raw_deck: Dictionary = parsed.get("decks", [{}])[0]
	_check(str(raw_deck.get("hero_class", "")) == "warlock" and str(raw_deck.get("hero_id", "")) == "hero_huangquan",
		"存档同时写入职业与英雄字段")
	var loaded = DeckConfigScript.load_from_path(TEST_SAVE_PATH, db)
	_check(loaded.valid and loaded.get_cards("user_deck_1").size() == 30, "冻结服务重新读取并校验自组卡组")
	_test_deck_path_constants()
	editor._name_input.text = "冒烟测试卡组·修改"
	_click(editor._save_button)
	loaded = DeckConfigScript.load_from_path(TEST_SAVE_PATH, db)
	_check(str(loaded.get_deck("user_deck_1").get("name", "")) == "冒烟测试卡组·修改", "保存修改覆盖原卡组")
	_check(editor._saved_option.item_count == 1, "保存后“读取/修改”列表出现一条自组卡组")
	var option_text := ""
	if editor._saved_option.item_count > 0:
		option_text = editor._saved_option.get_item_text(editor._saved_option.selected)
	_check(option_text.contains("冒烟测试卡组·修改") and option_text.contains("术士") and option_text.contains("30张"),
		"读取列表显示名称/职业/张数")
	_click(_find_child(editor, "LoadDeckButton"))
	_check(editor._name_input.text == "冒烟测试卡组·修改" and editor._cards.size() == 30, "读取按钮恢复卡组与名称")
	_check_filters(editor, db)
	var seed := _find_opening_hand_seed(db, prebuilt, loaded.get_cards("user_deck_1"))
	_check(seed > 0, "固定种子首回合抽到自组目标卡")
	var main = MainScene.instantiate()
	main.user_decks_path = TEST_SAVE_PATH
	main._seed = seed
	get_tree().root.add_child(main)
	await get_tree().process_frame
	_click(_find_child(main._start_screen, "DeckEditorButton"))
	await get_tree().process_frame
	_check(main._deck_editor != null and main._battle_screen == null, "主菜单独立进入卡组编辑器")
	_click(_find_child(main._deck_editor, "EditorReturnButton"))
	await get_tree().process_frame
	_check(main._start_screen != null, "编辑器独立返回开局流程")
	main._start_screen._choose_hero("hero_huangquan")
	_check(main._start_screen._deck_buttons.size() == 12, "开局并列一套自组与十一套预组")
	_check(str(main._start_screen._deck_buttons["user:user_deck_1"].text).contains("【自组】"),
		"开局列表标注自组来源")
	_check(main._start_screen._deck_buttons["deck_xiaoyan"].disabled, "非本职业预组置灰不可选")
	_check(not main._start_screen._deck_buttons["user:user_deck_1"].disabled, "本职业自组卡组可选择")
	_click(main._start_screen._deck_buttons["user:user_deck_1"])
	await _capture("task_b_start_screen.png")
	_click(_find_child(main._start_screen, "StartBattleButton"))
	await get_tree().process_frame
	await get_tree().process_frame
	_check(main._battle_screen != null and main._controller != null, "选用自组卡组成功开战")
	var battle = main._battle_screen
	for _seat in 2:
		main._controller.issue_command({"type": "mulligan", "instance_ids": []})
		main._controller.issue_command({"type": "acknowledge_handoff"})
	var target_iid := _hand_id(battle, TARGET_CARD)
	_check(target_iid > 0, "第一回合手牌包含自组目标卡")
	_click(_hand_button(battle, target_iid))
	_click(battle.get_node("BoardRow0/cell_0"))
	await get_tree().process_frame
	var played := false
	for minion in main._controller.get_view(0)["players"][0]["battlefield"]:
		if minion is Dictionary and str(minion.get("card_id", "")) == TARGET_CARD:
			played = true
	_check(played, "第一回合通过真实UI打出该自组卡")
	Input.set_custom_mouse_cursor(null)
	main.free()
	_click(_find_child(editor, "DeleteDeckButton"))
	parsed = JSON.parse_string(FileAccess.get_file_as_string(TEST_SAVE_PATH))
	_check((parsed.get("decks", []) as Array).is_empty(), "删除卡组并写回空存档")
	editor.free()
	_cleanup_test_save()
	return {"passed": _passed, "failures": _failures}


func _test_deck_path_constants() -> void:
	## 导出后 res:// 只读，自组卡组必须统一存到 user://。
	var editor_script = load("res://scripts/ui/deck_editor.gd")
	var editor_consts: Dictionary = editor_script.get_script_constant_map()
	_check(str(editor_consts.get("DEFAULT_SAVE_PATH", "")).begins_with("user://"),
		"编辑器默认存档路径为 user://")
	var main_script = load("res://scripts/ui/main.gd")
	var main_consts: Dictionary = main_script.get_script_constant_map()
	_check(str(main_consts.get("USER_DECKS_PATH", "")) == "user://user_decks.json",
		"主程序从 user://user_decks.json 读取自组卡组")


func _capture(file_name: String) -> void:
	if DisplayServer.get_name() == "headless" or not "--capture-deck-editor" in OS.get_cmdline_user_args():
		return
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute("res://shots")
	get_viewport().get_texture().get_image().save_png("res://shots/" + file_name)
	print("[SCREENSHOT] res://shots/" + file_name)


func _check_validation_negatives(editor, db) -> void:
	editor._cards.append(TARGET_CARD)
	_check(_has_error(editor._validate_current(), "同名超过2张"), "实时校验同名超过两张")
	editor._cards.pop_back()
	editor._choose_hero("hero_xiaoyan")
	_check(_has_error(editor._validate_current(), "非本职业卡"), "实时校验非本职业卡")
	editor._choose_hero("hero_huangquan")
	var legendary_ids: Array[String] = []
	for def in db.get_collectible_cards():
		if def.rarity == "legendary" and def.supports_class("warlock"):
			legendary_ids.append(def.id)
		if legendary_ids.size() == 2:
			break
	for card_id in legendary_ids:
		editor._cards.append(card_id)
	_check(legendary_ids.size() == 2 and not _has_error(editor._validate_current(), "传说"),
		"不同名传说各一张不触发传说限制")
	editor._cards.append(legendary_ids[0])
	_check(_has_error(editor._validate_current(), "同名传说卡只能带1张"), "实时校验同名传说超过一张")
	editor._cards.erase(legendary_ids[0])
	for card_id in legendary_ids:
		editor._cards.erase(card_id)
	editor._refresh_all()


func _check_filters(editor, db) -> void:
	# 默认无筛选：卡池计数与 chip 文案一致。
	var deck_snapshot: Array = editor._cards.duplicate()
	_check(editor._pool_ids.size() > 0 and editor._cards.size() == 30, "筛选测试前卡池与已选卡组就绪")
	var minion_expected := 0
	for def in db.get_collectible_cards():
		if def.supports_class(db.get_hero(editor._selected_hero).hero_class) and def.card_type == "minion":
			minion_expected += 1
	_check(_chip_count(editor._type_buttons["minion"]) == minion_expected,
		"类型 chip 显示该类可用卡数（随从 %d）" % minion_expected)

	# 类型互斥单选 + 法术时第二行切换为派系。
	_click(editor._type_buttons["spell"])
	var only_spells := true
	for card_id in editor._pool_ids:
		if db.get_card(card_id).card_type != "spell":
			only_spells = false
	_check(only_spells, "类型筛选=法术时卡池只含法术")
	_check(_chip_count(editor._type_buttons["spell"]) == editor._pool_ids.size(),
		"法术 chip 计数与实际卡池一致")
	_check(editor._school_row.visible and not editor._tribe_row.visible,
		"类型=法术时第二行切换为派系筛选")
	_check(editor._cards == deck_snapshot, "切换类型筛选保持已选卡组不变")

	# 派系多选：火焰 + 暗影 取并集。
	var hero_class: String = db.get_hero(editor._selected_hero).hero_class
	var fire_expected := 0
	for def in db.get_collectible_cards():
		if def.supports_class(hero_class) and def.card_type == "spell" and def.school == "fire":
			fire_expected += 1
	_check(_chip_count(editor._school_buttons["fire"]) == fire_expected,
		"派系 chip 显示火焰法术数（%d）" % fire_expected)
	_click(editor._school_buttons["fire"])
	var only_fire := true
	for card_id in editor._pool_ids:
		var fire_def = db.get_card(card_id)
		if fire_def.card_type != "spell" or fire_def.school != "fire":
			only_fire = false
	_check(only_fire, "派系筛选=火焰时卡池只含火焰法术")
	_check(_chip_count(editor._school_buttons["fire"]) == editor._pool_ids.size(),
		"火焰 chip 计数与实际卡池一致")
	_click(editor._school_buttons["shadow"])
	var fire_or_shadow := true
	for card_id in editor._pool_ids:
		var union_def = db.get_card(card_id)
		if union_def.card_type != "spell" or (union_def.school != "fire" and union_def.school != "shadow"):
			fire_or_shadow = false
	_check(fire_or_shadow, "派系多选（火焰+暗影）取并集")
	_click(editor._school_buttons["all"])

	# 种族多选 + 费用段叠加。
	_click(editor._type_buttons["minion"])
	_check(editor._tribe_row.visible and not editor._school_row.visible,
		"类型=随从时第二行切回种族筛选")
	_click(editor._tribe_buttons["dragon"])
	var only_dragons := true
	for card_id in editor._pool_ids:
		var def = db.get_card(card_id)
		if def.card_type != "minion" or def.tribe != "dragon":
			only_dragons = false
	_check(only_dragons, "种族筛选=龙时卡池只含龙族随从")
	_click(editor._tribe_buttons["undead"])
	var dragon_or_undead := true
	for card_id in editor._pool_ids:
		var def2 = db.get_card(card_id)
		if def2.card_type != "minion" or (def2.tribe != "dragon" and def2.tribe != "undead"):
			dragon_or_undead = false
	_check(dragon_or_undead, "种族多选（龙+亡灵）取并集")
	_click(editor._cost_buttons["3-4"])
	var cost_ok := true
	for card_id in editor._pool_ids:
		var def3 = db.get_card(card_id)
		if def3.cost < 3 or def3.cost > 4:
			cost_ok = false
	_check(cost_ok, "费用段筛选=3-4费与种族筛选叠加生效")
	_check(_pool_is_sorted(editor), "筛选后卡池仍按费用排序")
	_check(editor._cards == deck_snapshot, "种族/费用筛选保持已选卡组不变")

	# 与职业过滤叠加：换英雄后卡池仍受职业限制。
	# 费用段仍为 3-4 费，种族 chip 计数按“切到该种族后”的口径统计同费用段。
	editor._choose_hero("hero_xiaoyan")
	var hero = db.get_hero("hero_xiaoyan")
	var class_ok := true
	for card_id in editor._pool_ids:
		var def4 = db.get_card(card_id)
		if not def4.supports_class(hero.hero_class) or def4.cost < 3 or def4.cost > 4:
			class_ok = false
		if def4.card_type != "minion" or (def4.tribe != "dragon" and def4.tribe != "undead"):
			class_ok = false
	_check(class_ok, "分类筛选与职业过滤叠加生效")
	var dragon_expected := 0
	for def5 in db.get_collectible_cards():
		if def5.supports_class(hero.hero_class) and def5.card_type == "minion" and def5.tribe == "dragon" \
			and def5.cost >= 3 and def5.cost <= 4:
			dragon_expected += 1
	_check(_chip_count(editor._tribe_buttons["dragon"]) == dragon_expected,
		"换职业后种族 chip 计数随可用卡池更新（3-4费龙 %d）" % dragon_expected)

	# 装备类型 → 第二行职业筛选，与费用段叠加。
	_click(editor._cost_buttons["all"])
	_click(editor._type_buttons["equipment"])
	_check(editor._profession_row.visible and not editor._tribe_row.visible and not editor._school_row.visible,
		"类型=装备时第二行切换为职业筛选")
	var equip_expected := 0
	for def6 in db.get_collectible_cards():
		if def6.supports_class(hero.hero_class) and def6.card_type == "equipment":
			equip_expected += 1
	_check(_chip_count(editor._profession_buttons["all"]) == equip_expected,
		"装备 chip 计数（%d）" % equip_expected)
	_click(editor._profession_buttons["own"])
	var own_ok := true
	for card_id in editor._pool_ids:
		var def7 = db.get_card(card_id)
		if def7.card_type != "equipment" or def7.classes.has("neutral") or not def7.classes.has(hero.hero_class):
			own_ok = false
	_check(own_ok, "装备·本职业筛选只含本职业装备")
	_click(editor._profession_buttons["neutral"])
	var neutral_ok := true
	for card_id in editor._pool_ids:
		var def8 = db.get_card(card_id)
		if def8.card_type != "equipment" or not def8.classes.has("neutral"):
			neutral_ok = false
	_check(neutral_ok, "装备·中立筛选只含中立装备")
	_click(editor._profession_buttons["all"])
	_check(editor._cards == deck_snapshot, "装备/派系筛选过程未改变已选卡组")

	# 重置全部筛选，恢复后续冒烟流程。
	_click(editor._type_buttons["all"])
	_click(editor._tribe_buttons["all"])
	_click(editor._cost_buttons["all"])
	_check(not editor._tribe_row.visible and not editor._school_row.visible and not editor._profession_row.visible,
		"类型=全部时隐藏第二行筛选")
	editor._choose_hero("hero_huangquan")
	_check(editor._cards == deck_snapshot, "筛选全过程未改变已选卡组")
	_check(editor._pool_ids.size() > minion_expected, "重置筛选后卡池恢复全部类型")


func _chip_count(button: Button) -> int:
	## chip 文案形如“随从 34”；解析末尾数字。
	var parts := button.text.split(" ")
	if parts.size() < 2:
		return -1
	return int(parts[parts.size() - 1])


func _pool_is_sorted(editor) -> bool:
	var previous := -1
	for card_id in editor._pool_ids:
		var cost: int = editor._db.get_card(card_id).cost
		if cost < previous:
			return false
		previous = cost
	return true


func _has_error(errors: Array[String], fragment: String) -> bool:
	for error in errors:
		if error.contains(fragment):
			return true
	return false


func _find_opening_hand_seed(db, prebuilt, cards: Array) -> int:
	for seed in range(1, 100):
		var controller = ControllerScript.new(db)
		controller.start_match(
			["hero_huangquan", "hero_aoruilian"],
			[cards, prebuilt.get_cards("deck_aoruilian")], seed, 0, false)
		for card in controller.get_view(0)["players"][0]["hand_cards"]:
			if str(card.get("card_id", "")) == TARGET_CARD:
				return seed
	return -1


func _hand_id(battle, card_id: String) -> int:
	for card in battle._view["players"][0]["hand_cards"]:
		if str(card.get("card_id", "")) == card_id:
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


func _cleanup_test_save() -> void:
	if FileAccess.file_exists(TEST_SAVE_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE_PATH))


func _has_structure_text(text: String) -> bool:
	for fragment in ["\"动作\"", "\"候选池\"", "\"保留关键词\"", "\"trigger\"", "\"effects\"", "{", "}"]:
		if text.contains(fragment):
			return true
	return false


func _check(condition: bool, test_name: String) -> void:
	if condition:
		_passed += 1
		print("[PASS] ", test_name)
	else:
		_failures.append(test_name)
		push_error("[FAIL] " + test_name)
