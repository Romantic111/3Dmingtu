extends PanelContainer
## 手牌悬停效果提示框：暗黑像素风，不拦截鼠标事件，自动贴合视口边界。

const Factory = preload("res://scripts/ui/ui_factory.gd")
const P = preload("res://scripts/ui/px_theme.gd")
const EffectFormatter = preload("res://scripts/ui/effect_formatter.gd")
const LogLocalization = preload("res://scripts/ui/log_localization.gd")

const TOOLTIP_WIDTH := 268.0
const VIEWPORT_MARGIN := 12.0
const ANCHOR_GAP := 14.0

var _instance_id: int = -1
var _title_label: Label = null
var _meta_label: Label = null
var _effect_label: Label = null


func _ready() -> void:
	name = "HandCardTooltip"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = 450
	custom_minimum_size = Vector2(TOOLTIP_WIDTH, 0.0)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(P.C_BG_DARK, 0.96)
	style.border_color = P.C_MENU_GOLD
	style.set_border_width_all(2)
	style.set_corner_radius_all(0)
	add_theme_stylebox_override("panel", style)

	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for edge in ["left", "top", "right", "bottom"]:
		margin.add_theme_constant_override("margin_" + edge, 10)
	add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_theme_constant_override("separation", 5)
	margin.add_child(vbox)

	_title_label = Factory.cjk_label("", P.CJK_12, P.C_MENU_GOLD)
	_title_label.name = "TooltipTitle"
	_title_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_title_label)

	_meta_label = Factory.cjk_label("", P.CJK_12, P.C_MENU_SUBTLE)
	_meta_label.name = "TooltipMeta"
	_meta_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_meta_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_meta_label)

	var divider := Factory.color_rect(Color(P.C_MENU_LINE, 0.65))
	divider.mouse_filter = Control.MOUSE_FILTER_IGNORE
	divider.custom_minimum_size = Vector2(0, 1)
	vbox.add_child(divider)

	_effect_label = Factory.cjk_label("", P.CJK_12, P.C_BONE)
	_effect_label.name = "TooltipEffect"
	_effect_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_effect_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_effect_label.add_theme_constant_override("line_spacing", 4)
	vbox.add_child(_effect_label)

	visible = false


func show_card(card: Dictionary, def: YXCardDef, anchor_rect: Rect2, viewport_size: Vector2) -> void:
	if card.is_empty():
		hide_tooltip()
		return
	_instance_id = int(card.get("instance_id", -1))
	var card_name := str(card.get("name", def.name if def != null else ""))
	var cost := int(card.get("cost", def.cost if def != null else 0))
	_title_label.text = "%s · %d费" % [card_name, cost]

	var meta_parts: Array[String] = []
	var card_type := str(card.get("card_type", def.card_type if def != null else ""))
	if card_type == "minion":
		meta_parts.append("随从 %d/%d" % [int(card.get("attack", 0)), int(card.get("health", 0))])
	elif card_type == "spell":
		var school := str(card.get("school", def.school if def != null else ""))
		meta_parts.append("法术" + (" · " + LogLocalization.school_name(school) if not school.is_empty() else ""))
	elif card_type == "equipment":
		meta_parts.append("装备 %d/%d" % [int(card.get("attack", 0)), int(card.get("durability", 0))])

	var kw_list: Array = card.get("keywords", def.keywords if def != null else [])
	if not kw_list.is_empty():
		var kw_names: Array[String] = []
		for kw in kw_list:
			kw_names.append(LogLocalization.keyword_name(str(kw)))
		meta_parts.append("、".join(kw_names))
	_meta_label.text = " · ".join(meta_parts)
	_meta_label.visible = not _meta_label.text.is_empty()

	_effect_label.text = EffectFormatter.card_text(def) if def != null else "无效果"

	reset_size()
	size.x = TOOLTIP_WIDTH
	var min_sz := get_combined_minimum_size()
	var panel_w := maxf(TOOLTIP_WIDTH, min_sz.x)
	var panel_h := maxf(min_sz.y, 72.0)
	size = Vector2(panel_w, panel_h)

	var desired_x := anchor_rect.get_center().x - panel_w * 0.5
	var max_x := maxf(VIEWPORT_MARGIN, viewport_size.x - panel_w - VIEWPORT_MARGIN)
	var pos_x := clampf(desired_x, VIEWPORT_MARGIN, max_x)
	var pos_y := maxf(VIEWPORT_MARGIN, anchor_rect.position.y - panel_h - ANCHOR_GAP)
	global_position = Vector2(pos_x, pos_y)
	visible = true


func hide_tooltip() -> void:
	_instance_id = -1
	visible = false


func visible_instance_id() -> int:
	return _instance_id if visible else -1
