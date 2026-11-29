extends SceneTree

const Catalog = preload("res://scripts/ui/components/catalog_card.gd")
const Modal = preload("res://scripts/ui/components/pending_modal.gd")
const Detail = preload("res://scripts/ui/components/detail_overlay.gd")
const Handoff = preload("res://scripts/ui/components/handoff_overlay.gd")
const EditorScene = preload("res://scenes/deck_editor.tscn")

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var db := YXCardDatabase.load_from_path("res://data/card_library_v0.1.2.json")
	var editor = EditorScene.instantiate()
	root.add_child(editor)
	editor.setup(db, "res://.godot/catalog-ui-smoke.json")
	editor._choose_hero("hero_aoruilian")
	editor._show_workspace()
	await _settle()
	_check(editor._pool_grid.columns == 5 and editor._pool_grid.get_child_count() > 5, "构筑界面展示五列卡面")
	var first_card: Button = editor._pool_grid.get_child(0)
	_check(first_card is Catalog and first_card.get_node("CatalogDescription").text.length() > 0, "卡框内显示规则文案")
	_check(editor._pool_grid.size.x <= editor._pool_scroll.size.x, "构筑卡牌网格保持在左栏内")
	await _shot("catalog-builder")
	editor._open_catalog()
	await _settle()
	_check(editor._pool_buttons.has("min_fengbao_yuansu"), "图鉴可查看当前没有对应英雄的职业卡")
	_check(editor._deck_panel.visible == false, "图鉴进入只读查看状态")
	editor._toggle_filter("rarity", "legendary")
	await _settle()
	_check(editor._pool_ids.all(func(id): return db.get_card(id).rarity == "legendary"), "传说筛选只显示传说牌")
	await _shot("catalog-legendary")
	editor._show_card_details(editor._pool_ids[0])
	await _settle()
	_check(editor._card_detail.visible and editor._card_detail.find_child("ExpandedCatalogCard", true, false) is Catalog, "放大预览使用同一图鉴卡框")
	var close_card := editor._card_detail.find_child("CloseCatalogCardDetails", true, false) as Button
	_check(close_card != null and close_card.position.y + close_card.size.y <= editor._card_detail.size.y, "图鉴详情关闭按钮位于弹窗内")
	close_card.pressed.emit()
	editor._show_collection()
	_check(editor._workspace_title.text == "卡组构筑", "离开图鉴恢复构筑标题")
	editor.queue_free()

	var modal := Modal.new()
	root.add_child(modal)
	modal.position = Vector2(310, 180)
	modal.size = Vector2(660, 360)
	var soul := db.get_card("spl_huohuo_dianran")
	if soul == null:
		for definition in db.cards.values():
			if definition.name == "魂火点燃":
				soul = definition
				break
	var options := YXChoiceService.new(YXConditionEvaluator.new()).build_options(soul.effects[0].actions[0], null, 0)
	modal.render_interaction({"kind": "choice", "options": options}, false, 0)
	await _settle()
	var second := modal.find_child("ChoiceEffect1", true, false) as Button
	_check(second.tooltip_text == "抽一张牌", "抉择显示卡库真实效果")
	_check(modal.get_global_rect().encloses(second.get_global_rect()), "抉择按钮位于边框内")
	await _shot("choice")
	var long_options: Array = []
	for index in 14:
		long_options.append({"label": "目标 %d · 一项足够长的效果描述" % index, "available": true})
	modal.size = Vector2(410, 230)
	modal.render_interaction({"kind": "choice", "options": long_options}, false, 0)
	await _settle()
	var scroll := modal.find_child("PendingScroll", true, false) as ScrollContainer
	_check(scroll.get_v_scroll_bar().visible, "长目标列表能在边框内滚动")
	scroll.scroll_vertical = int(scroll.get_v_scroll_bar().max_value)
	await _settle()
	_check(modal.get_global_rect().encloses((modal.find_child("ChoiceEffect13", true, false) as Button).get_global_rect()), "列表最后一个目标可完整滚动到边框内")

	modal.size = Vector2(660, 360)
	modal.render_interaction({}, true, 12)
	await _settle()
	_check(_all_buttons_inside(modal, scroll), "星祈的十二个按钮都在框内")
	var cards: Array = []
	for index in 3:
		cards.append({"name": "奥术冲击", "card_id": "spl_aoshu_chongji", "card_type": "spell", "cost": 1, "instance_id": index})
	modal.render_interaction({"kind": "discover", "candidates": cards}, false, 0)
	await _settle()
	_check(_all_buttons_inside(modal, scroll), "发现的卡牌都在框内")
	var bonus := {"name": "哈气", "card_id": "sys_haqi", "card_type": "spell", "cost": 0, "instance_id": 99}
	modal.render_interaction({"kind": "mulligan", "cards": cards, "retained_system_cards": [bonus]}, false, 0)
	await _settle()
	_check(_all_buttons_inside(modal, scroll), "调度卡面与确认按钮都在框内")
	var retained := modal.find_child("RetainedSystemCard", true, false) as Button
	_check(retained != null and retained.mouse_filter == Control.MOUSE_FILTER_IGNORE, "调度展示不可勾选的哈气")
	modal.queue_free()

	var detail := Detail.new()
	root.add_child(detail)
	detail.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	detail.show_card(cards[0], "奥术冲击 · 1费\n效果：%s" % "这是一段用于测试滚动与长文换行的描述。".repeat(30), "smoke")
	await _settle()
	var effect_text := detail.find_child("EffectText", true, false) as Label
	var reader := detail.find_child("DescriptionRegion", true, false) as Control
	_check(effect_text != null and detail._panel.get_global_rect().encloses(reader.get_global_rect()), "详情长文的阅读区域位于框内")
	detail.queue_free()

	var handoff := Handoff.new()
	root.add_child(handoff)
	handoff.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	handoff.render_overlay({"winner_index": 0}, false, true)
	await _settle()
	var button := handoff.find_child("ReturnButton", true, false) as Button
	var panel := button.get_parent().get_parent() as Control
	_check(panel.get_global_rect().encloses(button.get_global_rect()), "胜负返回按钮位于结算框内")
	handoff.render_overlay({"handoff_player": 1}, true, false)
	await _settle()
	button = handoff.find_child("AcknowledgeButton", true, false) as Button
	panel = button.get_parent().get_parent() as Control
	_check(panel.get_global_rect().encloses(button.get_global_rect()), "交接确认按钮位于框内")
	quit(1 if failures else 0)


func _all_buttons_inside(modal: Control, scroll: ScrollContainer, horizontal: bool = true) -> bool:
	for button: Button in modal.find_children("*", "Button", true, false):
		var rect := button.get_global_rect()
		var parent := button.get_parent()
		if parent is Control and parent.get_parent() is ScrollContainer and parent.get_parent() != scroll:
			rect = rect.intersection(parent.get_parent().get_global_rect())
		if horizontal and rect.has_area() and not modal.get_global_rect().encloses(rect):
			return false
		if rect.has_area() and rect.end.y > modal.get_global_rect().end.y:
			if not scroll.get_v_scroll_bar().visible:
				return false
	return true


func _settle() -> void:
	for _index in 4:
		await process_frame


func _shot(file_name: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	var capture := root.get_texture().get_image()
	capture.save_png("res://.godot/" + file_name + ".png")


func _check(ok: bool, message: String) -> void:
	if ok:
		print("[PASS] " + message)
	else:
		failures += 1
		push_error("[FAIL] " + message)
