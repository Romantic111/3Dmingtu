extends Control
## 沿铭牌曲线绘制字形，左右沿切线转动，中间保持水平。

const P = preload("res://scripts/ui/px_theme.gd")

var title := ""
var _font: Font


func setup(text: String) -> void:
	title = text
	_font = load(P.FONT_CJK) as Font if ResourceLoader.exists(P.FONT_CJK) else ThemeDB.fallback_font
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)
	queue_redraw()


func _draw() -> void:
	if _font == null or title.is_empty() or size.x <= 0.0:
		return
	var text := title
	var font_size := clampi(roundi(size.y * 0.82), 8, 20)
	while font_size > 7 and _width(text, font_size) > size.x:
		font_size -= 1
	if _width(text, font_size) > size.x:
		while not text.is_empty() and _width(text + "…", font_size) > size.x:
			text = text.left(-1)
		text += "…"
	var text_width := _width(text, font_size)
	var start := (size.x - text_width) * 0.5
	var baseline := (size.y + _font.get_ascent(font_size) - _font.get_descent(font_size)) * 0.5
	var half_width := size.x * 0.5
	var rise := size.y * 0.26
	for glyph in text:
		var advance := _font.get_char_size(glyph.unicode_at(0), font_size).x
		var center := start + advance * 0.5
		var normalized := (center - half_width) / half_width
		var y := baseline + rise * normalized * normalized
		var rotation := atan(2.0 * rise * normalized / half_width)
		draw_set_transform(Vector2(center, y), rotation)
		draw_char(_font, Vector2(-advance * 0.5, 0), glyph, font_size, P.C_BG_DARK)
		start += advance
	draw_set_transform(Vector2.ZERO)


func _width(text: String, font_size: int) -> float:
	var width := 0.0
	for glyph in text:
		width += _font.get_char_size(glyph.unicode_at(0), font_size).x
	return width
