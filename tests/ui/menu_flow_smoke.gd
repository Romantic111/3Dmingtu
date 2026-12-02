extends SceneTree
## 主菜单真实按钮流程与布局回归。

const MainScene = preload("res://scenes/main.tscn")
const TEST_DECKS := "user://menu_flow_decks.json"

var _failures := 0
var _passes := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var game = MainScene.instantiate()
	game.user_decks_path = TEST_DECKS
	root.add_child(game)
	await process_frame
	await process_frame
	var start = game._start_screen
	await _capture("main-menu")
	_check(start._landing.visible and not start._modes.visible and not start._setup_layer.visible, "先显示主菜单")
	_click(start, "PlayButton")
	_check(start._modes.visible and not start._landing.visible, "开始游戏进入模式选择")
	await _capture("mode-selection")
	_click(start, "ModeBackButton")
	_check(start._landing.visible, "模式页可以返回主菜单")
	_click(start, "PlayButton")
	_click(start, "AiModeButton")
	_check(start._setup_layer.visible and start._ai_panel.visible and start._confirm.disabled, "进入人机配置，尚未允许开战")
	var regions := {}
	for hero_button in start._hero_buttons.values():
		var portrait := hero_button.get_node("HeroPortrait") as TextureRect
		var art := portrait.texture
		if art is AtlasTexture:
			regions[art.atlas.resource_path + str(art.region)] = true
		elif art != null:
			regions[art.resource_path] = true
	_check(regions.size() == 10, "十名英雄使用独立头像")
	start._hero_buttons["hero_feitong"].pressed.emit()
	var holy_deck: Button = start._deck_buttons.get("deck_feitong")
	var shadow_deck: Button = start._deck_buttons.get("deck_feitong_shadow")
	_check(holy_deck != null and not holy_deck.disabled, "绯瞳可选择神圣牧师预组")
	_check(shadow_deck != null and not shadow_deck.disabled, "绯瞳可选择暗牧预组")
	start._hero_buttons["hero_sylvan_ranger"].pressed.emit()
	start._deck_buttons["deck_sylvan_ranger"].pressed.emit()
	_check(not start._confirm.disabled, "选择西尔凡游侠和月林守望后允许开战")
	start._hero_buttons["hero_huangquan"].pressed.emit()
	_check(start._deck_buttons["deck_xiaoyan"].disabled, "卡组入口按英雄职业校验")
	start._deck_buttons["deck_huangquan"].pressed.emit()
	_check(not start._confirm.disabled, "选择兼容卡组后允许开战")
	await _capture("battle-setup")
	_click(start, "BattleCollectionButton")
	_check(start._ai_hero_select.get_popup().has_theme_stylebox_override("panel") and start._ai_deck_select.get_popup().has_theme_stylebox_override("panel"), "人机下拉弹出菜单使用游戏主题")
	var editor = game._deck_editor
	_check(editor._collection.visible and not editor._workspace.visible, "收藏先显示已存卡组与创建入口")
	await _capture("collection")
	_click(editor, "Copy_deck_huangquan")
	_check(editor._workspace.visible and editor._cards.size() == 30 and editor._editing_id.is_empty(), "预组复制为未保存的独立草稿")
	_click(editor, "BackToCollection")
	var discard := editor.get_node("DiscardDeckChanges") as PopupPanel
	_check(discard.visible and editor._workspace.visible, "离开未保存草稿前询问")
	await process_frame
	_check(discard.size.y <= 200, "放弃确认保持紧凑高度")
	await _capture("discard-deck")
	var keep := discard.find_child("KeepDeckChanges", true, false) as Button
	var accept := discard.find_child("ConfirmDiscardDeckChanges", true, false) as Button
	_check(discard.has_theme_stylebox_override("panel") and keep != null and accept != null, "放弃确认使用主题和游戏内按钮")
	keep.pressed.emit()
	_check(not discard.visible and editor._workspace.visible and editor._cards.size() == 30, "继续编辑保留草稿")
	_click(editor, "BackToCollection")
	accept.pressed.emit()
	_check(not discard.visible and editor._collection.visible, "确认放弃返回收藏")
	_click(editor, "NewDeck_hero_huangquan")
	_check(editor._workspace.visible and editor._selected_hero == "hero_huangquan", "选英雄后开始构筑")
	await _capture("deck-editor")
	editor._name_input.text = "流程测试卡组"
	for id in game._deck_service.get_cards("deck_huangquan"):
		editor._cards.append(str(id))
	var old_validation_path := ProjectSettings.globalize_path("%s.%d.validation.json" % [TEST_DECKS, editor.get_instance_id()])
	_check(DirAccess.make_dir_absolute(old_validation_path) == OK, "模拟旧临时校验路径不可写")
	editor._save_button.pressed.emit()
	_check(editor._saved_decks.size() == 1, "旧临时校验路径不可写时仍可正常保存卡组")
	DirAccess.remove_absolute(old_validation_path)
	editor._name_input.text = "流程测试卡组改名"
	editor._save_button.pressed.emit()
	_check(editor._saved_decks.get("user_deck_1", {}).get("name") == "流程测试卡组改名", "覆盖保存成功")
	_click(editor, "BackToCollection")
	_click(editor, "Edit_user_deck_1")
	_check(editor._workspace.visible and editor._cards.size() == 30, "收藏列表可重新打开保存的卡组")
	_click(editor, "BackToCollection")
	_click(editor, "EditorReturnButton")
	_check(start.visible and start._setup_layer.visible and start._selected_deck == "deck_huangquan", "返回原对战配置并保留卡组选择")
	_check(start._deck_buttons.has("user:user_deck_1"), "新卡组即时出现在对战选择中")
	_click(start, "BattleSetupBack")
	_click(start, "MatchmakingModeButton")
	_check(not start._ai_panel.visible and start._online_panel.visible and not start._room_join_row.visible, "匹配对战显示服务器配置并隐藏人机与房间号区")
	_check(start._confirm.text == "开始匹配", "匹配对战按钮文案为开始匹配")
	_click(start, "BattleSetupBack")
	_click(start, "RoomModeButton")
	_check(not start._ai_panel.visible and start._online_panel.visible and start._room_join_row.visible, "开房间模式显示房间号加入区")
	_check(start._confirm.text == "创建房间" and start._join_room_button.disabled, "未输入房间号时禁用加入房间")
	start._room_code_input.text = "AB12CD"
	start._room_code_input.text_changed.emit("AB12CD")
	_check(not start._join_room_button.disabled, "输入房间号且选好卡组后允许加入房间")
	_click(start, "BattleSetupBack")
	_click(start, "AiModeButton")
	_click(start, "StartBattleButton")
	_check(game._battle_screen != null and not game._controller.get_active_view().is_empty(), "人机对战可通过新流程开战")
	game.queue_free()
	await process_frame
	game = MainScene.instantiate()
	game.user_decks_path = TEST_DECKS
	root.add_child(game)
	await process_frame
	_check(game._user_deck_service != null and game._user_deck_service.get_deck("user_deck_1").get("name") == "流程测试卡组改名", "重启后的新实例可读取已覆盖保存的卡组")
	var directory := DirAccess.open(TEST_DECKS.get_base_dir())
	var temporary_prefix := TEST_DECKS.get_file() + "."
	_check(directory != null and not Array(directory.get_files()).any(func(file): return file.begins_with(temporary_prefix)), "保存完成后存档目录不残留临时校验或写入文件")
	game.queue_free()
	await process_frame
	var broken := FileAccess.open(TEST_DECKS, FileAccess.WRITE)
	var malformed := '{"decks":"invalid"}'
	broken.store_string(malformed)
	broken.close()
	game = MainScene.instantiate()
	game.user_decks_path = TEST_DECKS
	root.add_child(game)
	_click(game._start_screen, "DeckEditorButton")
	editor = game._deck_editor
	_click(editor, "Copy_deck_huangquan")
	editor._save_button.pressed.emit()
	_check(FileAccess.get_file_as_string(TEST_DECKS) == malformed, "拒绝覆盖无法解析的已有存档")
	game.queue_free()
	await process_frame
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_DECKS))
	print("菜单流程断言通过：%d；失败：%d" % [_passes, _failures])
	quit(0 if _failures == 0 else 1)


func _capture(page: String) -> void:
	if DisplayServer.get_name() == "headless" or "--capture-menu" not in OS.get_cmdline_user_args():
		return
	await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	_check(image.save_png("res://.godot/menu-flow-" + page + ".png") == OK, "保存预览 " + page)


func _click(screen: Node, button_name: String) -> void:
	var button := screen.find_child(button_name, true, false) as Button
	if button == null or not button.is_visible_in_tree() or button.disabled:
		_check(false, "可点击 " + button_name)
		return
	button.pressed.emit()


func _check(condition: bool, description: String) -> void:
	if condition:
		_passes += 1
		print("[PASS] ", description)
	else:
		_failures += 1
		push_error("[FAIL] " + description)
