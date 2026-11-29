extends RefCounted
## 暗黑像素风 UI 控件工厂（里程碑 4）。
## 旧色块函数保留给冻结测试；阶段三新组件使用 pixel_* 纹理函数。
## 所有真实素材路径集中在 asset_registry.gd，样式颜色集中在 PxTheme。
## 仅 UI 层使用，规则引擎目录不引用本文件。

const P := preload("res://scripts/ui/px_theme.gd")
const A = preload("res://scripts/ui/asset_registry.gd")
const Audio = preload("res://scripts/ui/ui_audio.gd")


static func panel(bg_color: Color, border_color: Color, border_width: int = 2) -> Panel:
	## 生成带像素硬边框的面板。九宫格素材位预留：有素材时替换为 StyleBoxTexture。
	var p := Panel.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg_color
	sb.border_color = border_color
	sb.set_border_width_all(border_width)
	sb.set_corner_radius_all(0)  # 禁止圆角（SKILL.md 铁律）
	sb.content_margin_left = P.PX
	sb.content_margin_right = P.PX
	sb.content_margin_top = P.PX
	sb.content_margin_bottom = P.PX
	p.add_theme_stylebox_override("panel", sb)
	return p


static func button(text: String, min_size: Vector2 = Vector2(96, 40)) -> Button:
	## 硬切帧按钮：常态/悬停/按压三态仅为色块切换，按压硬位移 2px。
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = min_size
	b.focus_mode = Control.FOCUS_NONE

	var normal := StyleBoxFlat.new()
	normal.bg_color = P.C_IRON_DARK
	normal.border_color = P.C_IRON
	normal.set_border_width_all(2)
	normal.set_corner_radius_all(0)
	normal.content_margin_left = P.PX
	normal.content_margin_right = P.PX

	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = P.C_IRON
	hover.border_color = P.C_GOLD

	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = P.C_BLOOD_DK
	pressed.border_color = P.C_BLOOD

	var disabled := normal.duplicate() as StyleBoxFlat
	disabled.bg_color = P.C_BG_DARK
	disabled.border_color = P.C_IRON_DARK

	b.add_theme_stylebox_override("normal", normal)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", pressed)
	b.add_theme_stylebox_override("disabled", disabled)
	b.add_theme_color_override("font_color", P.C_BONE)
	b.add_theme_color_override("font_hover_color", P.C_GOLD)
	b.add_theme_color_override("font_pressed_color", P.C_BONE)
	b.add_theme_font_size_override("font_size", P.CJK_12)
	return b


static func style_option(button: OptionButton) -> void:
	## 下拉框与弹出列表共用菜单配色和中文字体。
	button.add_theme_font_override("font", _font(P.FONT_CJK))
	button.add_theme_font_size_override("font_size", P.CJK_12)
	var popup := button.get_popup()
	popup.add_theme_font_override("font", _font(P.FONT_CJK))
	popup.add_theme_font_size_override("font_size", P.CJK_12)
	popup.add_theme_stylebox_override("panel", _popup_style())
	popup.add_theme_stylebox_override("hover", _menu_frame(P.C_MENU_HOVER, P.C_MENU_GOLD, 1))
	popup.add_theme_color_override("font_color", P.C_BONE)
	popup.add_theme_color_override("font_hover_color", P.C_MENU_GOLD)
	popup.add_theme_color_override("font_disabled_color", P.C_MENU_SUBTLE)


static func label(text: String, size: int = P.CJK_12, color: Color = P.C_BONE) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


static func set_anchors(control: Control, a_left: float, a_top: float, a_right: float, a_bottom: float) -> void:
	control.set_anchors_preset(Control.PRESET_FULL_RECT, false)
	control.anchor_left = a_left
	control.anchor_top = a_top
	control.anchor_right = a_right
	control.anchor_bottom = a_bottom
	control.offset_left = 0
	control.offset_top = 0
	control.offset_right = 0
	control.offset_bottom = 0


static func clear_children(node: Node) -> void:
	## 硬切刷新：销毁旧子节点再重建，无补间动画。
	## 必须先 remove_child：queue_free 延迟到帧末，同帧二次刷新会与新子节点重名。
	for child in node.get_children():
		node.remove_child(child)
		child.queue_free()


static func color_rect(color: Color) -> ColorRect:
	var r := ColorRect.new()
	r.color = color
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


static func pixel_style(texture: Texture2D, margin: int, tint: Color) -> StyleBoxTexture:
	## v2 素材自带配色：整体拉伸（不做九宫格切边）、不再二次染色。
	var style := StyleBoxTexture.new()
	style.texture = texture
	var precolored := A.is_precolored(texture)
	var border := 0 if precolored else margin
	style.texture_margin_left = border
	style.texture_margin_right = border
	style.texture_margin_top = border
	style.texture_margin_bottom = border
	style.content_margin_left = P.TEXT_SAFE_X
	style.content_margin_right = P.TEXT_SAFE_X
	style.content_margin_top = P.TEXT_SAFE_Y
	style.content_margin_bottom = P.TEXT_SAFE_Y
	style.modulate_color = Color.WHITE if precolored else tint
	return style


static func pixel_panel(kind: String = "normal", margin: int = 12, tint: Color = P.TINT_PANEL) -> Panel:
	var panel := Panel.new()
	panel.add_theme_stylebox_override("panel", pixel_style(A.panel_texture(kind), margin, tint))
	return panel


static func pixel_button(text: String, min_size: Vector2 = Vector2(96, 40)) -> Button:
	## 主操作按钮：v2 暗金属三态贴图，硬切无补间。
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = min_size
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_stylebox_override("normal", pixel_style(A.button_texture("normal"), 12, P.TINT_PANEL))
	button.add_theme_stylebox_override("hover", pixel_style(A.button_texture("hover"), 12, Color(0.72, 0.65, 0.54, 1.0)))
	var pressed_style := pixel_style(A.button_texture("pressed"), 12, P.TINT_PANEL)
	pressed_style.content_margin_left = 14
	pressed_style.content_margin_top = 10
	button.add_theme_stylebox_override("pressed", pressed_style)
	var disabled_style := pixel_style(A.button_texture("disabled"), 12, P.TINT_PANEL)
	disabled_style.modulate_color = Color(0.34, 0.32, 0.30, 1.0)
	button.add_theme_stylebox_override("disabled", disabled_style)
	button.add_theme_font_override("font", _font(P.FONT_CJK))
	button.add_theme_font_size_override("font_size", P.CJK_12)
	button.add_theme_color_override("font_color", P.C_BONE)
	button.add_theme_color_override("font_hover_color", P.C_EMBER)
	button.add_theme_color_override("font_pressed_color", P.C_BONE)
	button.add_theme_color_override("font_disabled_color", P.C_BONE_DIM)
	button.pressed.connect(Callable(Audio, "play_click"))
	return button


static func chip_button(text: String, min_size: Vector2 = Vector2(76, 24)) -> Button:
	## 高频小按钮（筛选 chip、卡池/卡组列表）：暗石板平面，避免高光素材压过正文。
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = min_size
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_stylebox_override("normal", pixel_style(A.panel_texture("inlay"), 12, P.TINT_PANEL))
	button.add_theme_stylebox_override("hover", pixel_style(A.panel_texture("brown"), 12, Color(0.72, 0.65, 0.54, 1.0)))
	var pressed_style := pixel_style(A.panel_texture("pressed"), 12, P.TINT_PANEL)
	pressed_style.content_margin_left = 14
	pressed_style.content_margin_top = 10
	button.add_theme_stylebox_override("pressed", pressed_style)
	button.add_theme_stylebox_override("disabled", pixel_style(A.panel_texture("inlay"), 12, P.DIM_DISABLED))
	button.add_theme_font_override("font", _font(P.FONT_CJK))
	button.add_theme_font_size_override("font_size", P.CJK_12)
	button.add_theme_color_override("font_color", P.C_BONE)
	button.add_theme_color_override("font_hover_color", P.C_EMBER)
	button.add_theme_color_override("font_pressed_color", P.C_BONE)
	button.add_theme_color_override("font_disabled_color", P.C_BONE_DIM)
	button.pressed.connect(Callable(Audio, "play_click"))
	return button


static func background(kind: String) -> TextureRect:
	## 全屏背景：v2 战场牌桌 / 主菜单，16:9 直接铺满；高分辨率素材用线性采样。
	var rect := TextureRect.new()
	rect.name = "HolopixBackground"
	rect.texture = A.background(kind)
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_SCALE
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	return rect


static func art_rect(tex: Texture2D, dimensions: Vector2, tint: Color = Color.WHITE) -> TextureRect:
	## 高分辨率独立美术件（卡框、头像框、徽章、水晶）：线性采样减少缩小时的锯齿。
	var rect := texture_rect(tex, dimensions, tint)
	rect.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	return rect


static func stretch_texture(tex: Texture2D, tint: Color = Color.WHITE) -> TextureRect:
	## 需要铺满父级的贴图（血条填充、遮罩底图）。
	var rect := TextureRect.new()
	rect.texture = tex
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_SCALE
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.modulate = tint
	rect.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	return rect


static func cjk_label(text: String, size: int = P.CJK_12, color: Color = P.C_BONE) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_override("font", _font(P.FONT_CJK))
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


static func display_label(text: String, size: int, color: Color) -> Label:
	var result := cjk_label(text, size, color)
	result.add_theme_color_override("font_outline_color", P.C_BG_DARK)
	result.add_theme_constant_override("outline_size", 3)
	result.add_theme_color_override("font_shadow_color", P.C_BLOOD_DK)
	result.add_theme_constant_override("shadow_offset_y", 2)
	return result


static func title_label(text: String, size: int = 32, color: Color = P.C_BONE) -> Label:
	var label := cjk_label(text, P.CJK_36, color)
	label.add_theme_font_override("font", _font(P.FONT_TITLE))
	label.add_theme_font_size_override("font_size", size)
	return label


static func number_label(text: String, size: int = 24, color: Color = P.C_BONE) -> Label:
	var label := cjk_label(text, P.CJK_24, color)
	label.add_theme_font_override("font", _font(P.FONT_NUMBER))
	label.add_theme_font_size_override("font_size", size)
	return label


static func icon(kind: String, dimensions: Vector2 = Vector2(24, 24), tint: Color = P.TINT_ICON) -> TextureRect:
	var rect := TextureRect.new()
	rect.texture = A.icon(kind)
	rect.custom_minimum_size = dimensions
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.modulate = tint
	return rect


static func texture_rect(texture: Texture2D, dimensions: Vector2, tint: Color = Color.WHITE) -> TextureRect:
	var rect := TextureRect.new()
	rect.texture = texture
	rect.custom_minimum_size = dimensions
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.modulate = tint
	return rect


static func _font(path: String) -> Font:
	if ResourceLoader.exists(path):
		return load(path) as Font
	return ThemeDB.fallback_font


static func hero_portrait(hero_id: String, dimensions: Vector2) -> TextureRect:
	var texture := A.hero_portrait(hero_id)
	if texture == null:
		return icon("hero", dimensions, P.C_MENU_SUBTLE)
	return texture_rect(texture, dimensions)


static func style_popup(popup: PopupPanel) -> void:
	popup.add_theme_stylebox_override("panel", _popup_style())


static func _popup_style() -> StyleBoxFlat:
	var style := _menu_frame(Color("241d25"), P.C_MENU_GOLD, 2)
	style.set_content_margin_all(12)
	style.shadow_color = Color(0, 0, 0, 0.65)
	style.shadow_size = 10
	return style


static func menu_panel() -> Panel:
	var result := Panel.new()
	result.add_theme_stylebox_override("panel", _menu_frame(P.C_MENU_PANEL, P.C_MENU_LINE, 2))
	return result


static func menu_button(text: String, minimum_size: Vector2) -> Button:
	var result := pixel_button(text, minimum_size)
	result.add_theme_stylebox_override("hover", _menu_frame(P.C_MENU_HOVER, P.C_MENU_GOLD, 2))
	result.add_theme_stylebox_override("pressed", _menu_frame(P.C_BG_DARK, P.C_MENU_GOLD, 2))
	result.add_theme_stylebox_override("disabled", _menu_frame(P.C_BG_DARK, P.C_IRON, 1))
	result.add_theme_color_override("font_hover_color", P.C_BONE)
	result.add_theme_color_override("font_pressed_color", P.C_BONE)
	result.add_theme_color_override("font_disabled_color", P.C_BONE_DIM)
	set_menu_selected(result, false)
	return result


static func set_menu_selected(button: Button, selected: bool) -> void:
	var panel_color := P.C_MENU_HOVER if selected else P.C_MENU_SURFACE
	var border_color := P.C_MENU_GOLD if selected else P.C_MENU_LINE
	button.add_theme_stylebox_override("normal", _menu_frame(panel_color, border_color, 2))
	button.add_theme_color_override("font_color", P.C_MENU_GOLD if selected else P.C_BONE)


static func _menu_frame(background: Color, edge: Color, width: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = background
	style.border_color = edge
	style.set_border_width_all(width)
	style.border_width_bottom = width + 2
	style.set_content_margin_all(6)
	return style
