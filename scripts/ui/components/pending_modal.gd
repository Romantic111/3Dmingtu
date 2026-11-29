extends Panel
## 发现、抉择和星祈 X 弹窗；只展示控制器快照提供的数据。

signal discover_selected(index: int)
signal choice_selected(index: int)
signal private_choice_ready
signal star_selected(value: int)
signal opening_action(command: Dictionary)

const Factory = preload("res://scripts/ui/ui_factory.gd")
const P = preload("res://scripts/ui/px_theme.gd")
const CardView = preload("res://scripts/ui/components/card_view.gd")

var contents: VBoxContainer = null
var _scroller: ScrollContainer
var _footer: HBoxContainer


func build() -> void:
	var frame := StyleBoxFlat.new()
	frame.bg_color = Color("241d25")
	frame.border_color = Color("94724f")
	frame.set_border_width_all(3)
	frame.shadow_color = Color(0, 0, 0, 0.8)
	frame.shadow_size = 16
	add_theme_stylebox_override("panel", frame)
	clip_contents = true
	var shell := VBoxContainer.new()
	shell.add_theme_constant_override("separation", 8)
	add_child(shell)
	Factory.set_anchors(shell, 0.045, 0.06, 0.955, 0.94)
	_scroller = ScrollContainer.new()
	_scroller.name = "PendingScroll"
	_scroller.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroller.size_flags_vertical = Control.SIZE_EXPAND_FILL
	shell.add_child(_scroller)
	contents = VBoxContainer.new()
	contents.name = "PendingContents"
	contents.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	contents.add_theme_constant_override("separation", 12)
	_scroller.add_child(contents)
	_footer = HBoxContainer.new()
	_footer.alignment = BoxContainer.ALIGNMENT_CENTER
	shell.add_child(_footer)
	_footer.hide()


func render_interaction(interaction: Dictionary, star_mode: bool, available_coins: int) -> void:
	if contents == null:
		build()
	Factory.clear_children(contents)
	Factory.clear_children(_footer)
	_footer.hide()
	var kind := str(interaction.get("kind", ""))
	_scroller.scroll_vertical = 0
	if kind == "choice":
		_render_choice(interaction)
		return
	if star_mode:
		_add_title("星祈 · 选择 X")
		var grid := HFlowContainer.new()
		grid.alignment = FlowContainer.ALIGNMENT_CENTER
		grid.add_theme_constant_override("h_separation", 12)
		grid.add_theme_constant_override("v_separation", 12)
		contents.add_child(grid)
		for value in range(1, mini(available_coins, 12) + 1):
			var button := Factory.menu_button("星祈 %d 点" % value, Vector2(125, 42))
			var selected := value
			button.pressed.connect(func(): star_selected.emit(selected))
			grid.add_child(button)
		return
	if kind == "mulligan":
		_render_mulligan(interaction)
	elif kind == "discover":
		_add_title("发现 · 选择一个")
		var row := _scroll_row(232, true)
		var candidates: Array = interaction.get("candidates", [])
		for index in candidates.size():
			var card := CardView.new()
			row.add_child(card)
			card.setup(candidates[index], false, Vector2(144, 196))
			var selected := index
			card.pressed.connect(func(): discover_selected.emit(selected))



func _render_choice(interaction: Dictionary) -> void:
	_add_title(str(interaction.get("title", "选择一个效果")))
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 8)
	contents.add_child(list)
	var options: Array = interaction.get("options", [])
	if options.is_empty() and bool(interaction.get("private_choice", false)):
		var reveal := Factory.menu_button("选择方已就位", Vector2(0, 44))
		reveal.pressed.connect(func(): private_choice_ready.emit())
		list.add_child(reveal)
		return
	for index in options.size():
		var option: Dictionary = options[index]
		var available := bool(option.get("available", false))
		var text := str(option.get("label", "选择此效果"))
		if not available:
			text += "\n" + str(option.get("disabled_reason", "当前不可用"))
		var button := Factory.menu_button("", Vector2(0, 56))
		button.name = "ChoiceEffect%d" % index
		button.disabled = not available
		button.tooltip_text = text
		var label := Factory.cjk_label(text, 16, P.C_BONE if available else P.C_MENU_SUBTLE)
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		button.add_child(label)
		Factory.set_anchors(label, 0.045, 0.08, 0.955, 0.92)
		var selected := index
		button.pressed.connect(func(): choice_selected.emit(selected))
		list.add_child(button)


func _render_mulligan(interaction: Dictionary) -> void:
	_add_title("起手调度")
	var retained: Array = interaction.get("retained_system_cards", [])
	var hint := "点击勾选要换掉的牌。"
	if not retained.is_empty():
		hint += "哈气会随起手牌保留。"
	contents.add_child(Factory.cjk_label(hint))
	var selected: Array[int] = []
	var row := _scroll_row(184, true)
	for data in interaction.get("cards", []):
		var card := CardView.new()
		row.add_child(card)
		card.setup(data, false, Vector2(126, 161))
		var id := int(data["instance_id"])
		card.pressed.connect(func():
			if selected.has(id):
				selected.erase(id)
			else:
				selected.append(id)
			card.set_selected(selected.has(id)))
	for data in retained:
		var kept_column := VBoxContainer.new()
		kept_column.add_theme_constant_override("separation", 2)
		row.add_child(kept_column)
		var kept := CardView.new()
		kept.name = "RetainedSystemCard"
		kept_column.add_child(kept)
		kept.setup(data, false, Vector2(126, 153))
		kept.focus_mode = Control.FOCUS_NONE
		kept.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var badge := Factory.cjk_label("后手补偿 · 自动保留", P.CJK_12, P.C_MENU_GOLD)
		badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		kept_column.add_child(badge)
	var confirm := Factory.menu_button("确认起手牌", Vector2(220, 44))
	confirm.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_footer.add_child(confirm)
	_footer.show()
	confirm.pressed.connect(func(): opening_action.emit({"type": "mulligan", "instance_ids": selected.duplicate()}))


func _scroll_row(height: int = 46, centered: bool = false) -> HBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size.y = height
	contents.add_child(scroll)
	var row := HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.alignment = BoxContainer.ALIGNMENT_CENTER if centered else BoxContainer.ALIGNMENT_BEGIN
	row.add_theme_constant_override("separation", 8)
	scroll.add_child(row)
	return row


func _add_title(text: String) -> void:
	var title := Factory.display_label(text, P.CJK_24, P.C_MENU_GOLD)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	contents.add_child(title)
