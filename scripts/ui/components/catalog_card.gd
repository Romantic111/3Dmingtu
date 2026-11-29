extends Button
## 构筑与图鉴专用卡片。

const Factory = preload("res://scripts/ui/ui_factory.gd")
const Assets = preload("res://scripts/ui/asset_registry.gd")
const Palette = preload("res://scripts/ui/px_theme.gd")
const Formatter = preload("res://scripts/ui/effect_formatter.gd")
const FRAME_DIR := "res://assets/ui/catalog/"
const ARTWORK_BOUNDS := Vector4(0.062, 0.073, 0.876, 0.470)
const FRAME_SHADER = preload("res://assets/ui/catalog/catalog-frame.gdshader")
const RARITIES := {
	"basic": ["基础", Color("abbac9")],
	"common": ["普通", Color("d0a281")],
	"rare": ["稀有", Color("66bfff")],
	"epic": ["史诗", Color("c899ff")],
	"legendary": ["传说", Color("ffd17c")],
}

signal inspect_requested

var _quantity: Label
var _rarity_color: Color


func setup(def: YXCardDef, size_hint: Vector2, expanded: bool = false) -> void:
	custom_minimum_size = size_hint
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	clip_contents = true
	focus_mode = Control.FOCUS_ALL if not expanded else Control.FOCUS_NONE
	tooltip_text = Formatter.card_details(def)
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var empty := StyleBoxEmpty.new()
	for style in ["normal", "hover", "pressed", "disabled"]:
		add_theme_stylebox_override(style, empty)
	var rank: Array = RARITIES.get(def.rarity, RARITIES["basic"])
	_rarity_color = rank[1]
	var focus := StyleBoxFlat.new()
	focus.bg_color = Color(0, 0, 0, 0)
	focus.border_color = _rarity_color
	focus.set_border_width_all(2)
	add_theme_stylebox_override("focus", focus)

	var legendary := def.rarity == "legendary"
	var frame_name := "legendary-%s-frame" % def.card_type if legendary else "catalog-frame"
	var frame := Factory.art_rect(Assets.texture(FRAME_DIR + frame_name + ".png"), Vector2.ZERO)
	frame.name = "CatalogFrame"
	frame.stretch_mode = TextureRect.STRETCH_SCALE
	frame.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	add_child(frame)
	Factory.set_anchors(frame, 0, 0, 1, 1)
	var illustration := Assets.card_illustration(def.id)
	var use_emblem := illustration == null
	if use_emblem:
		illustration = Assets.icon("spell" if def.card_type == "spell" else "attack" if def.card_type == "equipment" else "minion")
	var material_frame := ShaderMaterial.new()
	material_frame.shader = FRAME_SHADER
	material_frame.set_shader_parameter("artwork_mask", Assets.texture(FRAME_DIR + frame_name + "-art-mask.png"))
	if legendary and def.card_type == "minion":
		material_frame.set_shader_parameter("trim_frame", true)
		material_frame.set_shader_parameter("frame_trim_mask", Assets.texture(FRAME_DIR + frame_name + "-trim.png"))
	material_frame.set_shader_parameter("artwork_bounds", ARTWORK_BOUNDS)
	# 随从头像优先保留面部，法术插画与备用图标保持居中。
	if def.card_type == "minion" and not use_emblem:
		material_frame.set_shader_parameter("vertical_art_alignment", 0.10)
	material_frame.set_shader_parameter("metal_tint", _rarity_color * 1.28)
	material_frame.set_shader_parameter("metal_tint_strength", 0.0 if legendary else 0.72)
	material_frame.set_shader_parameter("emblem", use_emblem)
	if illustration != null:
		material_frame.set_shader_parameter("illustrated", true)
		var atlas_texture := illustration as AtlasTexture
		if atlas_texture != null and atlas_texture.atlas != null:
			var region := atlas_texture.region.grow(-0.5)
			var atlas_size := atlas_texture.atlas.get_size()
			var origin := region.position / atlas_size
			var extents := region.size / atlas_size
			material_frame.set_shader_parameter("illustration_uv", Vector4(origin.x, origin.y, extents.x, extents.y))
			material_frame.set_shader_parameter("illustration", atlas_texture.atlas)
		else:
			material_frame.set_shader_parameter("illustration", illustration)
		material_frame.set_shader_parameter("illustration_aspect", float(illustration.get_width()) / illustration.get_height())
	frame.material = material_frame
	_update_window_aspect(material_frame)
	resized.connect(_update_window_aspect.bind(material_frame))

	_place_label("CatalogCost", str(def.cost), 24 if expanded else 18, Color.WHITE, Rect2(0.048, 0.043, 0.096, 0.077))
	_place_label("CatalogName", def.name, 18 if expanded else 13, Palette.C_BONE, Rect2(0.188, 0.521, 0.624, 0.052))
	var description := Formatter.card_text(def)
	var description_bottom := 0.86 if legendary else 0.877
	if expanded:
		var scroll := ScrollContainer.new()
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		add_child(scroll)
		Factory.set_anchors(scroll, 0.105, 0.618, 0.895, description_bottom)
		var label := Factory.cjk_label(description, 16, Palette.C_BONE)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		scroll.add_child(label)
	else:
		var label := _place_label("CatalogDescription", description, 12, Palette.C_BONE, Rect2(0.103, 0.623, 0.794, description_bottom - 0.623))
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		label.add_theme_constant_override("line_spacing", -2)
	var stats := str(rank[0])
	if def.card_type == "minion":
		stats = "%d 攻  ·  %s  ·  %d 血" % [def.attack, stats, def.health]
	elif def.card_type == "equipment":
		stats = "%d 攻  ·  %s  ·  %d 耐久" % [def.attack, stats, def.durability]
	_place_label("CatalogStats", stats, 14 if expanded else 12, _rarity_color, Rect2(0.1, 0.871 if legendary else 0.889, 0.8, 0.056))
	_quantity = _place_label("DeckQuantity", "", 12, Palette.C_BONE, Rect2(0.70, 0.091, 0.20, 0.085))
	_quantity.hide()
	if not expanded:
		gui_input.connect(_inspect_on_right_click)


func set_quantity(count: int, limit: int, unavailable: bool) -> void:
	_quantity.visible = count > 0
	_quantity.text = "%d/%d" % [count, limit]
	disabled = unavailable


func _place_label(node_name: String, value: String, font_size: int, tint: Color, region: Rect2) -> Label:
	var label := Factory.cjk_label(value, font_size, tint)
	label.name = node_name
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.clip_text = true
	label.add_theme_color_override("font_outline_color", Color("110e15"))
	label.add_theme_constant_override("outline_size", 3)
	add_child(label)
	Factory.set_anchors(label, region.position.x, region.position.y, region.end.x, region.end.y)
	return label


func _inspect_on_right_click(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
		inspect_requested.emit()
		accept_event()


func _update_window_aspect(frame_material: ShaderMaterial) -> void:
	if size.y > 0.0:
		frame_material.set_shader_parameter("window_aspect", size.x * ARTWORK_BOUNDS.z / (size.y * ARTWORK_BOUNDS.w))
