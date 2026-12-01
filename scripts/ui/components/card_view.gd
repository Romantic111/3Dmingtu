extends Button
## 手牌与候选使用原卡框，场上随从切换为插画六边形。

const Factory = preload("res://scripts/ui/ui_factory.gd")
const A = preload("res://scripts/ui/asset_registry.gd")
const P = preload("res://scripts/ui/px_theme.gd")
const EMBER_SHADER = preload("res://scripts/ui/shaders/ember_glow.gdshader")
const SOUL_SHADER = preload("res://scripts/ui/shaders/soul_glow.gdshader")
const SWEEP_SHADER = preload("res://scripts/ui/shaders/card_sweep.gdshader")
const T = preload("res://scripts/ui/interaction_tuning.gd")
const AttackStatus = preload("res://scripts/ui/attack_status.gd")
const AttackOutline = preload("res://scripts/ui/components/attack_outline.gd")
const CurvedCardName := preload("res://scripts/ui/components/curved_card_name.gd")
const NAMEPLATE_CENTER := {"basic": 0.809, "common": 0.799, "rare": 0.812, "epic": 0.804, "legendary": 0.778}

var _card: Dictionary = {}
var _selection: Panel = null
var _target: Panel = null
var _aim: Panel = null
var _attack_frame: Control = null
var _freeze_icon: TextureRect = null
var _sick_icon: Label = null
var _sweep: ColorRect = null
var _sweep_tween: Tween = null
var _playable: bool = true
var _attack_status: Dictionary = {}
var _hex_outline: Line2D
var _hex_selected := false
var _hex_targeted := false



func setup(card: Dictionary, compact: bool = false, min_size: Vector2 = Vector2.ZERO) -> void:
	_card = card.duplicate(true)
	Factory.clear_children(self)
	custom_minimum_size = min_size if min_size != Vector2.ZERO else (Vector2(104, 112) if compact else Vector2(112, 152))
	focus_mode = Control.FOCUS_NONE
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	add_theme_stylebox_override("normal", Factory.pixel_style(A.panel_texture("brown"), 12, P.TINT_PANEL))
	add_theme_stylebox_override("hover", Factory.pixel_style(A.button_texture("hover"), 12, Color(0.68, 0.61, 0.52, 1.0)))
	add_theme_stylebox_override("pressed", Factory.pixel_style(A.button_texture("pressed"), 12, P.TINT_PANEL))
	add_theme_stylebox_override("disabled", Factory.pixel_style(A.panel_texture("inlay"), 12, P.TINT_PANEL))

	var art_kind := _card_type()
	var illustration := A.card_illustration(str(_card.get("card_id", "")))
	var art: Texture2D = illustration
	if art == null and art_kind == "minion":
		art = A.minion_portrait(_card)
	if art == null:
		art = A.icon(art_kind)
	var tint := Color.WHITE if illustration != null or art_kind == "minion" else P.C_MENU_SUBTLE
	var art_rect := Factory.art_rect(art, Vector2.ZERO, tint)
	art_rect.name = "CardIllustration"
	add_child(art_rect)
	if illustration != null:
		art_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		Factory.set_anchors(art_rect, 0.085, 0.16, 0.915, 0.79)
	else:
		Factory.set_anchors(art_rect, 0.23, 0.22, 0.77, 0.65)

	_add_quality_frame()
	var stats_scrim := Factory.color_rect(Color(0, 0, 0, 0.18))
	stats_scrim.name = "StatsScrim"
	Factory.set_anchors(stats_scrim, 0.07, 0.86, 0.93, 0.965)
	add_child(stats_scrim)

	var coin := Factory.art_rect(A.decor("kill_coin"), Vector2(26, 26), Color.WHITE)
	coin.position = Vector2(3, 3)
	add_child(coin)
	var cost := Factory.number_label(str(int(_card.get("cost", 0))), P.CJK_12, P.C_BONE)
	cost.position = Vector2(3, 4)
	cost.size = Vector2(26, 22)
	cost.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(cost)

	var name_label := CurvedCardName.new()
	name_label.name = "CardName"
	add_child(name_label)
	var rarity := str(_card.get("rarity", "basic"))
	var center := 0.809 if art_kind in ["spell", "equipment"] else float(NAMEPLATE_CENTER.get(rarity, NAMEPLATE_CENTER["basic"]))
	var left := 0.205 if art_kind in ["spell", "equipment"] else 0.22
	Factory.set_anchors(name_label, left, center - 0.05, 1.0 - left, center + 0.05)
	name_label.setup(str(_card.get("name", "")))

	if art_kind in ["minion", "equipment"]:
		var attack_icon := Factory.icon("attack", Vector2(20, 20), P.C_BONE_DIM)
		Factory.set_anchors(attack_icon, 0.04, 0.86, 0.22, 0.99)
		add_child(attack_icon)
		var attack := Factory.cjk_label(str(int(_card.get("attack", 0))), P.CJK_12, P.C_BONE)
		attack.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		Factory.set_anchors(attack, 0.05, 0.86, 0.24, 0.99)
		add_child(attack)
		var health_icon := Factory.icon("armor" if art_kind == "equipment" else "health", Vector2(20, 20), P.C_MENU_SUBTLE if art_kind == "equipment" else P.C_BLOOD)
		Factory.set_anchors(health_icon, 0.75, 0.86, 0.93, 0.99)
		add_child(health_icon)
		var right_stat := "durability" if art_kind == "equipment" else "health"
		var health := Factory.cjk_label(str(int(_card.get(right_stat, 0))), P.CJK_12, P.C_BONE)
		health.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		Factory.set_anchors(health, 0.77, 0.86, 0.96, 0.99)
		add_child(health)
	_add_keywords()
	_selection = _overlay_frame(P.C_GOLD, 12)
	_selection.name = "SelectionFrame"
	_selection.visible = false
	add_child(_selection)
	_target = _overlay_frame(P.C_BLOOD, 12)
	_target.name = "TargetFrame"
	_target.visible = false
	add_child(_target)
	_aim = _overlay_frame(P.C_ATTACK_READY, 12)
	_aim.name = "AimFrame"
	_aim.visible = false
	add_child(_aim)
	_attack_frame = AttackOutline.new()
	_attack_frame.name = "AttackReadyFrame"
	Factory.set_anchors(_attack_frame, 0, 0, 1, 1)
	add_child(_attack_frame)
	_freeze_icon = Factory.icon("freeze", Vector2(20, 20), P.C_ICE)
	_freeze_icon.name = "FrozenIcon"
	Factory.set_anchors(_freeze_icon, 0.76, 0.02, 0.96, 0.18)
	_freeze_icon.visible = false
	add_child(_freeze_icon)
	_sick_icon = Factory.cjk_label("zzz", 16, P.C_BONE)
	_sick_icon.name = "SummoningSickIcon"
	Factory.set_anchors(_sick_icon, 0.72, 0.01, 0.98, 0.18)
	_sick_icon.visible = false
	add_child(_sick_icon)
	_sweep = Factory.color_rect(Color.WHITE)
	_sweep.name = "DragSweep"
	Factory.set_anchors(_sweep, 0, 0, 1, 1)
	var sweep_material := ShaderMaterial.new()
	sweep_material.shader = SWEEP_SHADER
	sweep_material.set_shader_parameter("sweep_color", P.C_BONE)
	_sweep.material = sweep_material
	add_child(_sweep)
	_update_modulate()


func setup_battlefield(card: Dictionary, selected: bool, targeted: bool, attack_status: Dictionary) -> void:
	_card = card.duplicate(true)
	_hex_selected = selected
	_hex_targeted = targeted
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	focus_mode = Control.FOCUS_NONE
	for style_name in ["normal", "hover", "pressed", "disabled", "focus"]:
		add_theme_stylebox_override(style_name, StyleBoxEmpty.new())
	var vertices := PackedVector2Array([
		Vector2(12, 5), Vector2(77, 5), Vector2(87, 42),
		Vector2(77, 79), Vector2(12, 79), Vector2(2, 42),
	])
	var art := Polygon2D.new()
	art.name = "HexIllustration"
	art.polygon = vertices
	art.color = P.C_MENU_SURFACE
	var texture := A.minion_portrait(card)
	if texture == null:
		texture = A.icon("minion")
	if texture != null:
		var region := Rect2(Vector2.ZERO, texture.get_size())
		if texture is AtlasTexture:
			region = texture.region
			texture = texture.atlas
		art.texture = texture
		art.color = Color.WHITE
		var uv := PackedVector2Array()
		for vertex in vertices:
			var unit := (vertex - Vector2(2, 5)) / Vector2(85, 74)
			uv.append(region.position + unit * region.size)
		art.uv = uv
	add_child(art)
	_hex_outline = Line2D.new()
	_hex_outline.points = vertices
	_hex_outline.closed = true
	_hex_outline.width = 3
	add_child(_hex_outline)
	_attack_frame = Control.new()
	_attack_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_attack_frame)
	_stat_badge("CostBadge", int(card.get("cost", 0)), Vector2(0, 0), P.C_MANA)
	_stat_badge("AttackBadge", int(card.get("attack", 0)), Vector2(0, 61), P.C_MENU_LINE)
	_stat_badge("HealthBadge", int(card.get("health", 0)), Vector2(65, 61), P.C_BLOOD)
	if bool(card.get("bounty_marked", false)):
		var bounty := Factory.cjk_label("赏", P.CJK_12, P.C_MENU_GOLD)
		bounty.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bounty.position = Vector2(38, 63)
		bounty.add_theme_color_override("font_outline_color", P.C_BG_DARK)
		bounty.add_theme_constant_override("outline_size", 4)
		add_child(bounty)
	_freeze_icon = Factory.icon("freeze", Vector2(18, 18), P.C_ICE)
	_freeze_icon.position = Vector2(69, 1)
	add_child(_freeze_icon)
	_sick_icon = Factory.cjk_label("zzz", P.CJK_12, P.C_BONE)
	_sick_icon.position = Vector2(66, 2)
	_sick_icon.add_theme_color_override("font_outline_color", P.C_BG_DARK)
	_sick_icon.add_theme_constant_override("outline_size", 4)
	add_child(_sick_icon)
	set_attack_status(attack_status)


func _stat_badge(badge_name: String, value: int, at: Vector2, border: Color) -> void:
	var badge := Factory.panel(P.C_BG_DARK, border)
	badge.name = badge_name
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.position = at
	badge.size = Vector2(25, 25)
	add_child(badge)
	var digits := Factory.cjk_label(str(value), P.CJK_24, P.C_BONE)
	digits.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	digits.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	badge.add_child(digits)
	digits.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _add_keywords() -> void:
	var keywords: Array = _card.get("keywords", [])
	for index in mini(keywords.size(), 3):
		var kind := str(keywords[index])
		var icon := Factory.icon(kind, Vector2(16, 16), P.C_BONE_DIM)
		icon.position = Vector2(6 + index * 20, 0)
		Factory.set_anchors(icon, 0.04 + index * 0.17, 0.62, 0.20 + index * 0.17, 0.735)
		add_child(icon)


func _add_quality_frame() -> void:
	var rarity := str(_card.get("rarity", "basic"))
	var frame_art := A.card_frame(rarity, _card_type())
	if frame_art != null:
		# v2 卡框自带品质配色与中心透明区，整体拉伸贴合卡面。
		var frame := TextureRect.new()
		frame.name = "QualityFrame"
		frame.texture = frame_art
		frame.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		frame.stretch_mode = TextureRect.STRETCH_SCALE
		frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
		frame.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		Factory.set_anchors(frame, 0, 0, 1, 1)
		add_child(frame)
		# 边框压在插画上，数值与铭牌文字在边框上方。
		return
	var margin := 16 if rarity in ["rare", "legendary"] else 12
	var panel := Panel.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := Factory.pixel_style(A.quality_border(rarity), margin, P.quality_color(rarity))
	panel.add_theme_stylebox_override("panel", style)
	Factory.set_anchors(panel, 0, 0, 1, 1)
	add_child(panel)
	if rarity == "epic" or rarity == "legendary":
		var glow := Panel.new()
		glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
		glow.add_theme_stylebox_override("panel", Factory.pixel_style(A.quality_border(rarity), margin, Color.WHITE))
		var material := ShaderMaterial.new()
		material.shader = EMBER_SHADER if rarity == "legendary" else SOUL_SHADER
		material.set_shader_parameter("glow_color", P.quality_glow(rarity))
		glow.material = material
		Factory.set_anchors(glow, 0, 0, 1, 1)
		add_child(glow)


func _overlay_frame(color: Color, margin: int) -> Panel:
	var frame := Panel.new()
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_theme_stylebox_override("panel", Factory.pixel_style(A.quality_border("common"), margin, color))
	Factory.set_anchors(frame, 0, 0, 1, 1)
	return frame


func set_selected(value: bool) -> void:
	if _selection != null:
		_selection.visible = value


func set_legal_target(value: bool) -> void:
	if _target != null:
		_target.visible = value


func set_playable(value: bool) -> void:
	_playable = value
	disabled = not value
	_update_modulate()


func set_aiming(aiming: bool, legal: bool) -> void:
	if _aim == null:
		return
	_aim.visible = aiming
	if aiming:
		_aim.add_theme_stylebox_override("panel", Factory.pixel_style(
			A.quality_border("common"), 12, P.C_ATTACK_READY if legal else P.C_BLOOD))


func set_attack_status(status: Dictionary) -> void:
	_attack_status = status.duplicate(true)
	var state := str(status.get("state", ""))
	set_meta("attack_state", state)
	set_meta("attack_reason", str(status.get("reason", "")))
	tooltip_text = str(status.get("reason", ""))
	if _hex_outline != null:
		var ready := state == AttackStatus.STATE_READY
		_attack_frame.visible = ready
		_hex_outline.default_color = P.C_MENU_LINE
		if _hex_targeted:
			_hex_outline.default_color = P.C_MENU_DANGER
		elif _hex_selected:
			_hex_outline.default_color = P.C_MENU_GOLD
		elif ready:
			_hex_outline.default_color = P.C_ATTACK_READY
	elif _attack_frame != null:
		_attack_frame.set_ready(state == AttackStatus.STATE_READY)
	if _freeze_icon != null:
		_freeze_icon.visible = state == AttackStatus.STATE_FROZEN
	if _sick_icon != null:
		_sick_icon.visible = state == AttackStatus.STATE_SUMMONING_SICK
	_update_modulate()


func _update_modulate() -> void:
	if not _attack_status.is_empty() and bool(_attack_status.get("dimmed", false)):
		modulate = Color(0.6, 0.6, 0.6, 1.0) if not _hex_targeted else Color.WHITE
	else:
		modulate = Color.WHITE if _playable else Color(0.58, 0.55, 0.52, 1.0)


func play_drag_sweep() -> void:
	if _sweep == null or _sweep.material == null:
		return
	if _sweep_tween != null and _sweep_tween.is_valid():
		_sweep_tween.kill()
	var material := _sweep.material as ShaderMaterial
	material.set_shader_parameter("sweep_progress", 0.0)
	_sweep_tween = create_tween()
	_sweep_tween.tween_method(func(value: float): material.set_shader_parameter("sweep_progress", value),
		0.0, 1.0, T.SWEEP_DURATION_SECONDS)
	_sweep_tween.tween_callback(func(): material.set_shader_parameter("sweep_progress", 2.0))


func card_data() -> Dictionary:
	return _card.duplicate(true)


func _card_type() -> String:
	var explicit_type := str(_card.get("card_type", ""))
	if not explicit_type.is_empty():
		return explicit_type
	return "minion" if _card.has("attack") and _card.has("health") else "spell"


func play_draw_frames() -> void:
	pivot_offset = size * 0.5
	var frames := [Vector2(0, -24), Vector2(0, -12), Vector2.ZERO]
	var scales := [Vector2(0.25, 1), Vector2(0.65, 1), Vector2.ONE]
	for index in 3:
		position += frames[index]
		scale = scales[index]
		await get_tree().create_timer(P.FRAME_DRAW).timeout
		if not is_instance_valid(self):
			return
		position -= frames[index]
	scale = Vector2.ONE
