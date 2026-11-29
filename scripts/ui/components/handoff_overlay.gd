extends Control
## 热座交接、AI 行动提示和胜负结算遮罩。

signal acknowledged
signal return_requested

const Factory = preload("res://scripts/ui/ui_factory.gd")
const A = preload("res://scripts/ui/asset_registry.gd")
const P = preload("res://scripts/ui/px_theme.gd")
const VIGNETTE_SHADER = preload("res://scripts/ui/shaders/result_vignette.gdshader")


func render_overlay(
	view: Dictionary,
	handoff: bool,
	over: bool,
	ai_turn: bool = false,
	ai_name: String = "",
	ai_slots: Array = []
) -> void:
	Factory.clear_children(self)
	visible = handoff or over or ai_turn
	if not visible:
		return
	var shade := Factory.color_rect(Color(0, 0, 0, 0.30 if ai_turn else 0.88))
	Factory.set_anchors(shade, 0, 0, 1, 1)
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(shade)
	if over:
		var vignette := ColorRect.new()
		vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var material := ShaderMaterial.new()
		material.shader = VIGNETTE_SHADER
		material.set_shader_parameter("shadow_color", Color(0.25, 0.025, 0.025, 0.30))
		vignette.material = material
		Factory.set_anchors(vignette, 0, 0, 1, 1)
		add_child(vignette)
	if ai_turn:
		_render_ai_banner(ai_name)
		return
	var center := CenterContainer.new()
	Factory.set_anchors(center, 0, 0, 1, 1)
	add_child(center)
	var panel := Factory.menu_panel()
	panel.custom_minimum_size = Vector2(480, 240)
	panel.clip_contents = true
	center.add_child(panel)
	if over:
		var banner := Factory.stretch_texture(A.decor("results_banner"))
		Factory.set_anchors(banner, 0.25, 0.065, 0.75, 0.33)
		panel.add_child(banner)
	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 24)
	Factory.set_anchors(box, 0.08, 0.36 if over else 0.12, 0.92, 0.94)
	panel.add_child(box)
	if over:
		var winner := int(view.get("winner_index", -1))
		var text := "平 局" if bool(view.get("is_draw", false)) else "玩家 %d 获胜" % winner
		if not bool(view.get("is_draw", false)):
			if ai_slots.has(winner):
				text = "AI 获 胜"
			elif not ai_slots.is_empty():
				text = "你 获 胜"
		var title := Factory.cjk_label(text, P.CJK_36, P.C_GOLD)
		title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(title)
		var button := Factory.menu_button("返回主界面", Vector2(240, 48))
		button.name = "ReturnButton"
		button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		button.pressed.connect(func(): return_requested.emit())
		box.add_child(button)
	else:
		var next := int(view.get("handoff_player", view.get("active_index", 0)))
		var title := Factory.cjk_label("请将设备交给玩家 %d" % next, P.CJK_24, P.C_BONE)
		title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(title)
		var button := Factory.menu_button("我已就位", Vector2(240, 48))
		button.name = "AcknowledgeButton"
		button.pressed.connect(func(): acknowledged.emit())
		box.add_child(button)


func _render_ai_banner(ai_name: String) -> void:
	## 不遮死战场：顶部提示 + 半透明压暗，玩家可看到 AI 的出牌/攻击演出。
	var banner := CenterContainer.new()
	banner.name = "AiTurnBanner"
	Factory.set_anchors(banner, 0, 0.015, 1, 0.135)
	add_child(banner)
	var panel := Factory.pixel_panel("normal", 12, P.TINT_PANEL)
	panel.custom_minimum_size = Vector2(420, 72)
	banner.add_child(panel)
	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 4)
	Factory.set_anchors(box, 0.06, 0.10, 0.94, 0.90)
	panel.add_child(box)
	var title := Factory.cjk_label("对 手 行 动 中 …", P.CJK_24, P.C_GOLD)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	if not ai_name.is_empty():
		var subtitle := Factory.cjk_label("AI · " + ai_name, P.CJK_12, P.C_BONE_DIM)
		subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(subtitle)