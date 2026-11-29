extends Control
## 卡牌与英雄的非模态详情。立绘按原比例展示，长说明在独立区域滚动。

signal closed

const Factory = preload("res://scripts/ui/ui_factory.gd")
const A = preload("res://scripts/ui/asset_registry.gd")
const P = preload("res://scripts/ui/px_theme.gd")

var body_text := ""
var source_key := ""
var _panel: Panel
var _row: HBoxContainer
var _content: VBoxContainer


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = 500
	var shade := Factory.color_rect(Color(0, 0, 0, 0.38))
	add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_panel = Factory.menu_panel()
	_panel.name = "DetailPanel"
	_panel.clip_contents = true
	add_child(_panel)
	Factory.set_anchors(_panel, 0.17, 0.19, 0.83, 0.81)
	visible = false


func show_card(card: Dictionary, full_text: String, source: String, state_reason: String = "") -> void:
	_prepare(source)
	var illustration := A.card_illustration(str(card.get("card_id", "")))
	if illustration == null:
		illustration = A.minion_portrait(card) if card.has("health") else A.icon(str(card.get("card_type", "spell")))
	_add_art(illustration)
	_add_heading(str(card.get("name", "")), "%s 费" % str(card.get("cost", _cost_from_details(full_text))))
	body_text = full_text
	if not state_reason.is_empty():
		body_text += "\n当前状态：" + state_reason

	var lines := full_text.split("\n")
	var metadata: Array[String] = []
	var description: Array[String] = []
	var found_effect := false
	for index in range(1 if lines.size() > 1 else 0, lines.size()):
		var line := str(lines[index])
		if line.begins_with("效果："):
			found_effect = true
			description.append(line.trim_prefix("效果："))
		elif line.begins_with("当前属性："):
			metadata.append(line)
		elif found_effect:
			description.append(line)
		elif line not in ["法术", "装备"]:
			metadata.append(line)
	if not state_reason.is_empty():
		metadata.append("当前状态：" + state_reason)
	_add_description(metadata, "效果", "\n".join(description) if found_effect else full_text)
	_open()


func _cost_from_details(text: String) -> String:
	var line := text.get_slice("\n", 0)
	return line.get_slice(" · ", 1).trim_suffix("费") if " · " in line else "—"


func show_hero(
	player: Dictionary,
	skill: Dictionary,
	skill_text: String,
	remaining: int,
	source: String,
	attack_source: String
) -> void:
	_prepare(source)
	var title := "%s · %s" % [str(player.get("hero_name", "")), str(player.get("hero_class", ""))]
	var skill_title := "技能：%s · 费用 %s" % [str(skill.get("name", "")), str(skill.get("cost", 0))]
	var portrait := A.hero_portrait(str(player.get("hero_portrait_id", player.get("hero_id", ""))))
	_add_art(portrait if portrait != null else A.icon("hero"))
	_add_heading(title, "英雄")
	var status: Array[String] = []
	if remaining >= 0:
		var limit: Dictionary = skill.get("limit", {})
		status.append("本局限%d次，剩余%d次" % [int(limit.get("count", 0)), remaining])
	var equipment: Variant = player.get("equipment", null)
	var equipment_name := "无"
	if equipment is Dictionary:
		equipment_name = "%s（攻击力 %d / 耐久 %d）" % [
			str(equipment.get("name", "装备")), int(equipment.get("attack", 0)), int(equipment.get("durability", 0))]
	status.append("当前生命：%d/%d    护甲：%d" % [
		int(player.get("health", 0)), int(player.get("max_health", 0)), int(player.get("armor", 0))])
	status.append("装备：" + equipment_name)
	status.append("临时杀币：%d" % int(player.get("temp_coins", 0)))
	status.append("攻击力来源：" + attack_source)
	body_text = "\n".join([title, skill_title, skill_text] + status)
	_add_description(status, skill_title, skill_text)
	_open()


func _prepare(source: String) -> void:
	Factory.clear_children(_panel)
	source_key = source
	body_text = ""
	var margin := MarginContainer.new()
	_panel.add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for edge in ["left", "top", "right", "bottom"]:
		margin.add_theme_constant_override("margin_" + edge, 24)
	_row = HBoxContainer.new()
	_row.add_theme_constant_override("separation", 24)
	margin.add_child(_row)


func _add_art(illustration: Texture2D) -> void:
	var well := Factory.menu_panel()
	well.custom_minimum_size.x = clampf(_panel.size.x * 0.30, 106, 240)
	_row.add_child(well)
	var art := Factory.art_rect(illustration, Vector2.ZERO)
	art.name = "DetailIllustration"
	well.add_child(art)
	Factory.set_anchors(art, 0.045, 0.035, 0.955, 0.965)
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED


func _add_heading(title: String, badge: String) -> void:
	_content = VBoxContainer.new()
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content.add_theme_constant_override("separation", 12)
	_row.add_child(_content)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)
	_content.add_child(header)
	var name_group := VBoxContainer.new()
	name_group.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(name_group)
	var title_label := Factory.cjk_label(title, P.CJK_24, P.C_BONE)
	title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name_group.add_child(title_label)
	name_group.add_child(Factory.cjk_label(badge, P.CJK_12, P.C_MENU_GOLD))
	var close_button := Factory.menu_button("关闭", Vector2(68, 32))
	close_button.name = "CloseDetail"
	close_button.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	close_button.size_flags_horizontal = Control.SIZE_SHRINK_END
	close_button.pressed.connect(close)
	header.add_child(close_button)


func _add_description(metadata: Array[String], heading: String, text: String) -> void:
	var reader := Factory.menu_panel()
	reader.name = "DescriptionRegion"
	reader.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_content.add_child(reader)
	var margin := MarginContainer.new()
	reader.add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for edge in ["left", "top", "right", "bottom"]:
		margin.add_theme_constant_override("margin_" + edge, 14)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	margin.add_child(scroll)
	var article := VBoxContainer.new()
	article.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	article.add_theme_constant_override("separation", 10)
	scroll.add_child(article)
	var section := Factory.cjk_label(heading, P.CJK_12, P.C_MENU_GOLD)
	section.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	article.add_child(section)
	var paragraph := Factory.cjk_label(text, 16, P.C_BONE)
	paragraph.name = "EffectText"
	paragraph.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	paragraph.add_theme_constant_override("line_spacing", 6)
	article.add_child(paragraph)
	if not metadata.is_empty():
		var notes := Factory.cjk_label("\n".join(metadata), P.CJK_12, P.C_MENU_SUBTLE)
		notes.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		article.add_child(notes)


func _open() -> void:
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	visible = true


func close() -> void:
	visible = false
	source_key = ""
	closed.emit()


func contains_global_point(point: Vector2) -> bool:
	return visible and _panel != null and _panel.get_global_rect().has_point(point)
