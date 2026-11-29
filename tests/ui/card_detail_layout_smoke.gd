extends SceneTree

const Card = preload("res://scripts/ui/components/card_view.gd")
const Detail = preload("res://scripts/ui/components/detail_overlay.gd")

var _capture := false
var _failed := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_capture = "--capture-card-details" in OS.get_cmdline_user_args()
	var minion := {"card_id":"min_hunzhongpeiyuzhe", "name":"魂种培育者", "card_type":"minion", "cost":3, "attack":1, "health":3, "rarity":"epic"}
	var spell := {"card_id":"spl_hunhuo_dianran", "name":"魂火点燃", "card_type":"spell", "cost":1, "rarity":"basic"}
	var gear := {"name":"君衡之剑", "card_type":"equipment", "cost":2, "attack":3, "durability":2}
	var row := HBoxContainer.new()
	row.position = Vector2(90, 70)
	row.add_theme_constant_override("separation", 35)
	root.add_child(row)
	for data in [minion, spell, gear]:
		var card := Card.new()
		row.add_child(card)
		card.setup(data, false, Vector2(210, 285))
		var frame := card.get_node("QualityFrame") as TextureRect
		var kind: String = data["card_type"]
		_check(kind == "minion" or frame.texture.resource_path.ends_with(kind + "-frame.png"), "专属卡框 " + kind)
		_check(card.get_node("CardName").title == data["name"], "弧形卡名 " + kind)
		for child in card.get_children():
			if child is Label:
				_check(child.text not in ["法术", "装备"], "无冗余类型文案")
	await _settle()
	await _snapshot("curved-card-frames")
	var details := Detail.new()
	root.add_child(details)
	details.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var effect := "抉择：召唤一个1/1的魂种；或抽一张牌。"
	details.show_card(spell, "魂火点燃 · 1费\n职业：术士\n法术\n效果：" + effect, "hand:1")
	await _settle()
	var panel := details.get_node("DetailPanel") as Control
	var image := panel.find_child("DetailIllustration", true, false) as TextureRect
	var region := panel.find_child("DescriptionRegion", true, false) as Control
	var text := region.find_child("EffectText", true, false) as Label
	_check(image.stretch_mode == TextureRect.STRETCH_KEEP_ASPECT_CENTERED, "插画保持原比例")
	_check(region.get_global_rect().encloses(text.get_global_rect()), "效果文字位于滚动阅读区")
	_check(text.text == effect, "正文保留卡牌效果")
	_check(image.get_global_rect().end.x < region.get_global_rect().position.x, "插画与正文分栏")
	await _snapshot("redesigned-card-detail")
	(panel.find_child("CloseDetail", true, false) as Button).pressed.emit()
	_check(not details.visible, "关闭按钮可返回对局")
	print("卡框与详情检查失败：%d" % _failed)
	quit(0 if _failed == 0 else 1)


func _settle() -> void:
	await process_frame
	await process_frame
	if _capture:
		await RenderingServer.frame_post_draw


func _snapshot(filename: String) -> void:
	if _capture:
		_check(root.get_texture().get_image().save_png("res://.godot/" + filename + ".png") == OK, filename)


func _check(ok: bool, title: String) -> void:
	if not ok:
		_failed += 1
		push_error("[FAIL] " + title)
