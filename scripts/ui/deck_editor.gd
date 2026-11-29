extends Control
## 独立局外卡组编辑器；存档经冻结卡组服务复核，不修改服务层。

signal return_requested

const Factory = preload("res://scripts/ui/ui_factory.gd")
const A = preload("res://scripts/ui/asset_registry.gd")
const P = preload("res://scripts/ui/px_theme.gd")
const LogLocalization = preload("res://scripts/ui/log_localization.gd")
const CatalogCard = preload("res://scripts/ui/components/catalog_card.gd")
const DeckConfigScript = preload("res://scripts/services/deck_config_service.gd")

const DEFAULT_SAVE_PATH := "user://user_decks.json"

const TYPE_FILTERS := [
	{"id": "all", "label": "全部"},
	{"id": "minion", "label": "随从"},
	{"id": "spell", "label": "法术"},
	{"id": "equipment", "label": "装备"},
]
const TRIBE_FILTERS := [
	{"id": "all", "label": "全部"},
	{"id": "human", "label": "人类"},
	{"id": "undead", "label": "亡灵"},
	{"id": "elemental", "label": "元素"},
	{"id": "beast", "label": "野兽"},
	{"id": "demon", "label": "恶魔"},
	{"id": "dragon", "label": "龙"},
	{"id": "naga", "label": "娜迦"},
	{"id": "god", "label": "神灵"},
	{"id": "none", "label": "无种族"},
]
const SCHOOL_FILTERS := [
	{"id": "all", "label": "全部"},
	{"id": "fire", "label": "火焰"},
	{"id": "nature", "label": "自然"},
	{"id": "shadow", "label": "暗影"},
	{"id": "fel", "label": "邪能"},
	{"id": "arcane", "label": "奥术"},
	{"id": "frost", "label": "冰霜"},
	{"id": "holy", "label": "神圣"},
]
const RARITY_FILTERS := [
	{"id": "all", "label": "全部"},
	{"id": "basic", "label": "基础"},
	{"id": "common", "label": "普通"},
	{"id": "rare", "label": "稀有"},
	{"id": "epic", "label": "史诗"},
	{"id": "legendary", "label": "传说"},
]
const PROFESSION_FILTERS := [
	{"id": "all", "label": "全部"},
	{"id": "own", "label": "本职业"},
	{"id": "neutral", "label": "中立"},
]
const COST_FILTERS := [
	{"id": "all", "label": "全部"},
	{"id": "1-2", "label": "1-2费"},
	{"id": "3-4", "label": "3-4费"},
	{"id": "5-6", "label": "5-6费"},
	{"id": "7+", "label": "7费以上"},
]

var save_path: String = DEFAULT_SAVE_PATH
var _db: YXCardDatabase = null
var _selected_hero: String = ""
var _editing_id: String = ""
var _cards: Array[String] = []
var _saved_decks: Dictionary = {}
var _pool_ids: Array[String] = []
var _class_buttons: Dictionary = {}
var _pool_buttons: Dictionary = {}
var _deck_buttons: Dictionary = {}
var _type_buttons: Dictionary = {}
var _tribe_buttons: Dictionary = {}
var _school_buttons: Dictionary = {}
var _profession_buttons: Dictionary = {}
var _cost_buttons: Dictionary = {}
var _tribe_row: HBoxContainer = null
var _school_row: HBoxContainer = null
var _profession_row: HBoxContainer = null
var _filter_type: String = "all"
var _filter_tribes: Array[String] = []
var _filter_schools: Array[String] = []
var _filter_profession: String = "all"
var _filter_costs: Array[String] = []
var _pool_grid: GridContainer = null
var _deck_list: VBoxContainer = null
var _rarity_buttons: Dictionary = {}
var _filter_rarity := "all"
var _catalog_only := false
var _workspace_title: Label
var _pool_title: Label
var _class_panel: Panel
var _pool_panel: Panel
var _deck_panel: Panel
var _catalog_panel: Panel
var _card_detail: PopupPanel
var _pool_scroll: ScrollContainer
var _name_input: LineEdit = null
var _count_label: Label = null
var _validation_label: Label = null
var _status_label: Label = null
var _saved_option: OptionButton = null
var _save_button: Button = null
var _workspace: Control
var _collection: Control
var _collection_list: VBoxContainer
var _hero_picker: GridContainer
var _storage_error := ""
var _presets: YXDeckConfigService
var _saved_draft: Array = []


func setup(database: YXCardDatabase, path: String = DEFAULT_SAVE_PATH, presets: YXDeckConfigService = null) -> void:
	_db = database
	save_path = path
	_presets = presets
	_build_layout()
	_load_saved_decks()
	_new_deck()
	_show_collection()


func _build_layout() -> void:
	Factory.clear_children(self)
	var background := Factory.background("menu")
	Factory.set_anchors(background, 0, 0, 1, 1)
	add_child(background)
	var shade := Factory.color_rect(Color(0, 0, 0, 0.42))
	Factory.set_anchors(shade, 0, 0, 1, 1)
	add_child(shade)
	_workspace = Control.new()
	_workspace.name = "DeckWorkspace"
	add_child(_workspace)
	_workspace.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_workspace_title = Factory.display_label("卡组构筑", P.CJK_36, P.C_BONE)
	_workspace_title.position = Vector2(24, 12)
	_workspace.add_child(_workspace_title)
	var return_button := Factory.menu_button("返回收藏", Vector2(184, 44))
	return_button.name = "BackToCollection"
	return_button.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	return_button.position = Vector2(-208, 20)
	return_button.pressed.connect(_request_collection)
	_workspace.add_child(return_button)

	_class_panel = Factory.menu_panel()
	Factory.set_anchors(_class_panel, 0.02, 0.092, 0.98, 0.156)
	_workspace.add_child(_class_panel)
	var class_row := HBoxContainer.new()
	Factory.set_anchors(class_row, 0.01, 0.08, 0.99, 0.92)
	class_row.add_theme_constant_override("separation", 8)
	_class_panel.add_child(class_row)
	var hero_ids := _hero_ids()
	for hero_id in hero_ids:
		var hero := _db.get_hero(hero_id)
		var button := Factory.menu_button(hero.name, Vector2(0, 32))
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.name = "Class_" + hero_id
		button.set_meta("hero_id", hero_id)
		button.pressed.connect(func(): _choose_hero(hero_id))
		class_row.add_child(button)
		_class_buttons[hero_id] = button

	_pool_panel = Factory.menu_panel()
	Factory.set_anchors(_pool_panel, 0.02, 0.173, 0.745, 0.97)
	_workspace.add_child(_pool_panel)
	_pool_title = Factory.cjk_label("可用卡牌", 18, P.C_MENU_GOLD)
	Factory.set_anchors(_pool_title, 0.024, 0.008, 0.38, 0.06)
	_pool_panel.add_child(_pool_title)
	var controls_hint := Factory.cjk_label("左键加入 · 右键放大", 12, P.C_MENU_SUBTLE)
	controls_hint.name = "PoolControlsHint"
	controls_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	Factory.set_anchors(controls_hint, 0.4, 0.014, 0.97, 0.06)
	_pool_panel.add_child(controls_hint)
	var filter_panel := Factory.menu_panel()
	Factory.set_anchors(filter_panel, 0.02, 0.066, 0.98, 0.255)
	_pool_panel.add_child(filter_panel)
	var filter_box := VBoxContainer.new()
	filter_box.name = "PoolFilters"
	filter_box.add_theme_constant_override("separation", 1)
	Factory.set_anchors(filter_box, 0.015, 0.03, 0.985, 0.97)
	filter_panel.add_child(filter_box)
	_build_filter_row(filter_box, "类型", TYPE_FILTERS, "type")
	_tribe_row = _build_filter_row(filter_box, "种族", TRIBE_FILTERS, "tribe")
	_school_row = _build_filter_row(filter_box, "派系", SCHOOL_FILTERS, "school")
	_profession_row = _build_filter_row(filter_box, "职业", PROFESSION_FILTERS, "profession")
	_build_filter_row(filter_box, "费用", COST_FILTERS, "cost")
	_build_filter_row(filter_box, "稀有度", RARITY_FILTERS, "rarity")
	_pool_scroll = ScrollContainer.new()
	Factory.set_anchors(_pool_scroll, 0.025, 0.266, 0.975, 0.985)
	_pool_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_pool_panel.add_child(_pool_scroll)
	_pool_grid = GridContainer.new()
	_pool_grid.columns = 5
	_pool_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pool_grid.add_theme_constant_override("h_separation", 8)
	_pool_grid.add_theme_constant_override("v_separation", 9)
	_pool_scroll.add_child(_pool_grid)
	_pool_scroll.resized.connect(_fit_catalog_grid)

	_deck_panel = Factory.menu_panel()
	_deck_panel.clip_contents = true
	Factory.set_anchors(_deck_panel, 0.755, 0.173, 0.98, 0.97)
	_workspace.add_child(_deck_panel)
	var deck_title := Factory.cjk_label("当前卡组", P.CJK_24, P.C_MENU_GOLD)
	Factory.set_anchors(deck_title, 0.04, 0.015, 0.96, 0.075)
	_deck_panel.add_child(deck_title)
	_saved_option = OptionButton.new()
	_saved_option.name = "SavedDecks"
	_saved_option.hide()
	_style_input(_saved_option)
	Factory.set_anchors(_saved_option, 0.04, 0.08, 0.96, 0.135)
	_deck_panel.add_child(_saved_option)
	var load_button := Factory.menu_button("读取已存版本", Vector2(112, 34))
	load_button.name = "LoadDeckButton"
	Factory.set_anchors(load_button, 0.04, 0.08, 0.48, 0.15)
	load_button.pressed.connect(_load_selected_deck)
	_deck_panel.add_child(load_button)
	var delete_button := Factory.menu_button("删除已存卡组", Vector2(112, 34))
	delete_button.name = "DeleteDeckButton"
	Factory.set_anchors(delete_button, 0.52, 0.08, 0.96, 0.15)
	delete_button.pressed.connect(_delete_selected_deck)
	_deck_panel.add_child(delete_button)
	_build_discard_dialog()
	_name_input = LineEdit.new()
	_name_input.name = "DeckNameInput"
	_name_input.placeholder_text = "输入卡组名称"
	_style_input(_name_input)
	Factory.set_anchors(_name_input, 0.04, 0.17, 0.96, 0.24)
	_deck_panel.add_child(_name_input)
	var deck_scroll := ScrollContainer.new()
	Factory.set_anchors(deck_scroll, 0.04, 0.26, 0.96, 0.75)
	deck_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_deck_panel.add_child(deck_scroll)
	_deck_list = VBoxContainer.new()
	_deck_list.name = "EditorDeckList"
	_deck_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_deck_list.add_theme_constant_override("separation", 3)
	deck_scroll.add_child(_deck_list)
	_count_label = Factory.cjk_label("总张数 0/30", P.CJK_24, P.C_BONE)
	_count_label.name = "DeckCount"
	Factory.set_anchors(_count_label, 0.04, 0.755, 0.96, 0.815)
	_deck_panel.add_child(_count_label)
	_validation_label = Factory.cjk_label("", P.CJK_12, P.C_MENU_DANGER)
	_validation_label.name = "ValidationMessages"
	_validation_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	Factory.set_anchors(_validation_label, 0.04, 0.815, 0.96, 0.877)
	_deck_panel.add_child(_validation_label)
	_save_button = Factory.menu_button("保 存 卡 组", Vector2(180, 44))
	_save_button.name = "SaveDeckButton"
	Factory.set_anchors(_save_button, 0.04, 0.885, 0.96, 0.97)
	_save_button.pressed.connect(_save_deck)
	_deck_panel.add_child(_save_button)
	_status_label = Factory.cjk_label("", P.CJK_12, P.C_MENU_SUBTLE)
	_status_label.position = Vector2(280, 31)
	_status_label.size = Vector2(720, 16)
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_workspace.add_child(_status_label)
	_build_catalog_sidebar()
	_build_collection()


func _build_collection() -> void:
	_collection = Control.new()
	_collection.name = "DeckCollection"
	add_child(_collection)
	_collection.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := Factory.menu_panel()
	_collection.add_child(panel)
	Factory.set_anchors(panel, 0.06, 0.10, 0.94, 0.90)
	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", 16)
	panel.add_child(layout)
	Factory.set_anchors(layout, 0.035, 0.06, 0.965, 0.94)
	var heading := HBoxContainer.new()
	layout.add_child(heading)
	var collection_title := Factory.cjk_label("我的收藏", P.CJK_36, P.C_BONE)
	collection_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_child(collection_title)
	var catalog := Factory.menu_button("卡牌图鉴", Vector2(148, 42))
	catalog.name = "OpenCardCatalog"
	catalog.pressed.connect(_open_catalog)
	heading.add_child(catalog)
	var columns := HBoxContainer.new()
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	columns.add_theme_constant_override("separation", 32)
	layout.add_child(columns)
	var saved_column := VBoxContainer.new()
	saved_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	columns.add_child(saved_column)
	saved_column.add_child(Factory.cjk_label("已保存卡组", P.CJK_24, P.C_MENU_GOLD))
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	saved_column.add_child(scroll)
	_collection_list = VBoxContainer.new()
	_collection_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_collection_list.add_theme_constant_override("separation", 8)
	scroll.add_child(_collection_list)
	var new_column := VBoxContainer.new()
	new_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	new_column.add_theme_constant_override("separation", 8)
	columns.add_child(new_column)
	new_column.add_child(Factory.cjk_label("新建卡组", P.CJK_24, P.C_MENU_GOLD))
	new_column.add_child(Factory.cjk_label("选择英雄后进入编辑", P.CJK_12, P.C_MENU_SUBTLE))
	_hero_picker = GridContainer.new()
	_hero_picker.columns = 2
	_hero_picker.add_theme_constant_override("h_separation", 8)
	_hero_picker.add_theme_constant_override("v_separation", 8)
	new_column.add_child(_hero_picker)
	for hero_id in _hero_ids():
		var hero := _db.get_hero(hero_id)
		var button := Factory.menu_button(hero.name, Vector2(0, 56))
		button.name = "NewDeck_" + hero_id
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.tooltip_text = LogLocalization.hero_class_name(hero.hero_class)
		var portrait := Factory.hero_portrait(hero_id, Vector2(40, 40))
		portrait.position = Vector2(8, 8)
		button.add_child(portrait)
		button.pressed.connect(func():
			_selected_hero = hero_id
			_new_deck()
			_show_workspace())
		_hero_picker.add_child(button)
	var back := Factory.menu_button("返回上一页", Vector2(184, 44))
	back.name = "EditorReturnButton"
	back.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	back.pressed.connect(func(): return_requested.emit())
	layout.add_child(back)


func _show_collection() -> void:
	if _catalog_only:
		_reset_browser_filters()
	_catalog_only = false
	_workspace_title.text = "卡组构筑"
	_pool_title.text = "可用卡牌"
	_pool_panel.get_node("PoolControlsHint").show()
	_class_panel.show()
	_deck_panel.show()
	_catalog_panel.hide()
	Factory.set_anchors(_pool_panel, 0.02, 0.173, 0.745, 0.97)
	_workspace.hide()
	_collection.show()
	Factory.clear_children(_collection_list)
	if not _storage_error.is_empty():
		var notice := Factory.cjk_label(_storage_error, P.CJK_12, P.C_BONE)
		notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_collection_list.add_child(notice)
	elif _saved_option.item_count == 0:
		_collection_list.add_child(Factory.cjk_label("暂无自组卡组", P.CJK_12, P.C_MENU_SUBTLE))
	for index in _saved_option.item_count:
		var button := Factory.menu_button(_saved_option.get_item_text(index), Vector2(0, 48))
		button.name = "Edit_" + str(_saved_option.get_item_metadata(index))
		button.pressed.connect(func():
			_saved_option.select(index)
			_load_selected_deck()
			_show_workspace())
		_collection_list.add_child(button)
	if _presets != null:
		_collection_list.add_child(Factory.cjk_label("预组卡组 · 复制后调整", P.CJK_24, P.C_MENU_GOLD))
		for preset in _presets.list_decks():
			var id := str(preset["id"])
			var button := Factory.menu_button(str(preset["name"]), Vector2(0, 44))
			button.name = "Copy_" + id
			button.pressed.connect(func(): _copy_preset(id))
			_collection_list.add_child(button)


func _build_discard_dialog() -> void:
	var popup := PopupPanel.new()
	popup.name = "DiscardDeckChanges"
	Factory.style_popup(popup)
	add_child(popup)
	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", 10)
	popup.add_child(layout)
	var title := Factory.display_label("放弃未保存的修改", P.CJK_24, P.C_MENU_GOLD)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	layout.add_child(title)
	var message := Factory.cjk_label("返回收藏会丢弃当前未保存的修改。", 16, P.C_BONE)
	message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	message.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	message.size_flags_vertical = Control.SIZE_EXPAND_FILL
	layout.add_child(message)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 12)
	layout.add_child(actions)
	var focus_border := StyleBoxFlat.new()
	focus_border.bg_color = Color.TRANSPARENT
	focus_border.border_color = P.C_MENU_GOLD
	focus_border.set_border_width_all(2)
	var keep := Factory.menu_button("继续编辑", Vector2(0, 43))
	keep.add_theme_stylebox_override("focus", focus_border)
	keep.name = "KeepDeckChanges"
	keep.focus_mode = Control.FOCUS_ALL
	keep.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	keep.pressed.connect(popup.hide)
	actions.add_child(keep)
	popup.about_to_popup.connect(func(): keep.call_deferred("grab_focus"))
	var discard := Factory.menu_button("放弃修改", Vector2(0, 43))
	discard.add_theme_stylebox_override("focus", focus_border)
	discard.name = "ConfirmDiscardDeckChanges"
	discard.focus_mode = Control.FOCUS_ALL
	discard.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	discard.add_theme_color_override("font_color", P.C_MENU_DANGER)
	discard.pressed.connect(func():
		popup.hide()
		_show_collection()
	)
	actions.add_child(discard)


func _request_collection() -> void:
	if not _catalog_only and _draft_snapshot() != _saved_draft:
		(get_node("DiscardDeckChanges") as PopupPanel).popup_centered(Vector2i(440, 174))
		return
	_show_collection()


func _draft_snapshot() -> Array:
	return [_selected_hero, _name_input.text, _cards.duplicate()]


func _copy_preset(deck_id: String) -> void:
	var deck := _presets.get_deck(deck_id)
	_selected_hero = str(deck.get("hero_id", ""))
	_new_deck()
	_name_input.text = "%s（自组）" % str(deck.get("name", deck_id))
	for card_id in _presets.get_cards(deck_id):
		_cards.append(str(card_id))
	_refresh_all()
	_show_workspace()


func _show_workspace() -> void:
	_collection.hide()
	_workspace.show()


func _build_filter_row(parent: VBoxContainer, title_text: String, entries: Array, group: String) -> HBoxContainer:
	## 一行 chip：左侧组名，右侧流式按钮（窄屏自动换行）。
	var row := HBoxContainer.new()
	row.name = "FilterRow_" + group
	row.add_theme_constant_override("separation", 6)
	parent.add_child(row)
	var tag := Factory.cjk_label(title_text, P.CJK_12, P.C_MENU_GOLD)
	tag.custom_minimum_size = Vector2(44, 24)
	row.add_child(tag)
	var flow := HFlowContainer.new()
	flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	flow.add_theme_constant_override("h_separation", 4)
	flow.add_theme_constant_override("v_separation", 4)
	row.add_child(flow)
	for entry in entries:
		var chip := Factory.menu_button(str(entry["label"]), Vector2(76, 24))
		chip.name = "Filter_%s_%s" % [group, str(entry["id"])]
		chip.set_meta("filter_group", group)
		chip.set_meta("filter_id", str(entry["id"]))
		chip.add_theme_font_size_override("font_size", P.CJK_12)
		chip.pressed.connect(func(): _toggle_filter(group, str(entry["id"])))
		flow.add_child(chip)
		match group:
			"type":
				_type_buttons[str(entry["id"])] = chip
			"tribe":
				_tribe_buttons[str(entry["id"])] = chip
			"school":
				_school_buttons[str(entry["id"])] = chip
			"profession":
				_profession_buttons[str(entry["id"])] = chip
			"cost":
				_cost_buttons[str(entry["id"])] = chip
			"rarity":
				_rarity_buttons[str(entry["id"])] = chip
	return row


func _toggle_filter(group: String, filter_id: String) -> void:
	if group == "rarity":
		_filter_rarity = filter_id
		_refresh_pool()
		_refresh_filter_bar()
		return
	## 类型/职业互斥单选；种族/派系/费用可多选，“全部”清空该组。
	match group:
		"type":
			_filter_type = filter_id
		"tribe":
			if filter_id == "all":
				_filter_tribes.clear()
			elif _filter_tribes.has(filter_id):
				_filter_tribes.erase(filter_id)
			else:
				_filter_tribes.append(filter_id)
		"school":
			if filter_id == "all":
				_filter_schools.clear()
			elif _filter_schools.has(filter_id):
				_filter_schools.erase(filter_id)
			else:
				_filter_schools.append(filter_id)
		"profession":
			_filter_profession = filter_id
		"cost":
			if filter_id == "all":
				_filter_costs.clear()
			elif _filter_costs.has(filter_id):
				_filter_costs.erase(filter_id)
			else:
				_filter_costs.append(filter_id)
	# 只刷新卡池与筛选条，不触碰 _cards，保证已选卡组不变。
	_refresh_pool()
	_refresh_filter_bar()


func _class_defs() -> Array:
	if _catalog_only:
		return _db.cards.values() + _db.tokens.values() + _db.system_cards.values()
	## 当前英雄职业可用的可收集卡池（与 _refresh_pool 共用同一口径）。
	if _selected_hero.is_empty() or _db == null:
		return []
	var hero := _db.get_hero(_selected_hero)
	if hero == null:
		return []
	var result: Array = []
	for def in _db.get_collectible_cards():
		if def.supports_class(hero.hero_class):
			result.append(def)
	return result


func _active_tribes() -> Array[String]:
	## 种族行只在“随从”类型下显示并生效。
	if _filter_type != "minion":
		return []
	return _filter_tribes


func _active_schools() -> Array[String]:
	## 派系行只在“法术”类型下显示并生效。
	if _filter_type != "spell":
		return []
	return _filter_schools


func _active_profession() -> String:
	## 职业行只在“装备”类型下显示并生效。
	if _filter_type != "equipment":
		return "all"
	return _filter_profession


func _cost_in_band(cost: int, band: String) -> bool:
	match band:
		"1-2":
			return cost >= 1 and cost <= 2
		"3-4":
			return cost >= 3 and cost <= 4
		"5-6":
			return cost >= 5 and cost <= 6
		"7+":
			return cost >= 7
		_:
			return true


func _matches_filter(def: YXCardDef, type_id: String, tribes: Array, costs: Array,
		schools: Array = [], profession: String = "all") -> bool:
	if type_id != "all" and def.card_type != type_id:
		return false
	if not tribes.is_empty():
		if def.card_type != "minion":
			return false
		var tribe_match := false
		for tribe in tribes:
			if (tribe == "none" and def.tribe.is_empty()) or def.tribe == tribe:
				tribe_match = true
				break
		if not tribe_match:
			return false
	if not schools.is_empty():
		if def.card_type != "spell" or not schools.has(def.school):
			return false
	if profession != "all":
		if def.card_type != "equipment":
			return false
		var is_neutral: bool = def.classes.has("neutral")
		if profession == "neutral" and not is_neutral:
			return false
		if profession == "own":
			if is_neutral:
				return false
			var hero := _db.get_hero(_selected_hero)
			if hero == null or not def.classes.has(hero.hero_class):
				return false
	if not costs.is_empty():
		var cost_match := false
		for band in costs:
			if _cost_in_band(def.cost, str(band)):
				cost_match = true
				break
		if not cost_match:
			return false
	return true


func _count_filter_cards(type_id: String, tribes: Array, costs: Array,
		schools: Array = [], profession: String = "all") -> int:
	var count := 0
	for def in _class_defs():
		if _filter_rarity != "all" and def.rarity != _filter_rarity:
			continue
		if _matches_filter(def, type_id, tribes, costs, schools, profession):
			count += 1
	return count


func _refresh_filter_bar() -> void:
	for rarity in _rarity_buttons:
		_set_chip_selected(_rarity_buttons[rarity], rarity == _filter_rarity, false)
	## 刷新 chip 文案（含可用卡数）、选中态与第二行联动可见性。
	if _db == null:
		return
	var active_tribes := _active_tribes()
	var active_schools := _active_schools()
	var active_profession := _active_profession()
	_tribe_row.visible = _filter_type == "minion"
	_school_row.visible = _filter_type == "spell"
	_profession_row.visible = _filter_type == "equipment"
	for filter_id in _type_buttons:
		# 类型 chip 的计数按“切到该类型后”的口径：第二行筛选只在对应类型下参与。
		var chip_tribes: Array = []
		var chip_schools: Array = []
		var chip_profession := "all"
		match str(filter_id):
			"minion":
				chip_tribes = _filter_tribes
			"spell":
				chip_schools = _filter_schools
			"equipment":
				chip_profession = _filter_profession
		var count := _count_filter_cards(str(filter_id), chip_tribes, _filter_costs, chip_schools, chip_profession)
		var chip: Button = _type_buttons[filter_id]
		chip.text = "%s %d" % [_filter_label(TYPE_FILTERS, str(filter_id)), count]
		_set_chip_selected(chip, _filter_type == str(filter_id), false)
	for filter_id in _tribe_buttons:
		var tribes: Array = [] if filter_id == "all" else [str(filter_id)]
		var count := _count_filter_cards("minion", tribes, _filter_costs)
		var chip2: Button = _tribe_buttons[filter_id]
		chip2.text = "%s %d" % [_filter_label(TRIBE_FILTERS, str(filter_id)), count]
		var selected := false
		if filter_id == "all":
			selected = _filter_tribes.is_empty()
		else:
			selected = _filter_tribes.has(str(filter_id))
		_set_chip_selected(chip2, selected, false)
	for filter_id in _school_buttons:
		var schools: Array = [] if filter_id == "all" else [str(filter_id)]
		var count := _count_filter_cards("spell", [], _filter_costs, schools)
		var chip3: Button = _school_buttons[filter_id]
		chip3.text = "%s %d" % [_filter_label(SCHOOL_FILTERS, str(filter_id)), count]
		var selected3 := false
		if filter_id == "all":
			selected3 = _filter_schools.is_empty()
		else:
			selected3 = _filter_schools.has(str(filter_id))
		_set_chip_selected(chip3, selected3, false)
	for filter_id in _profession_buttons:
		var profession := "all" if filter_id == "all" else str(filter_id)
		var count := _count_filter_cards("equipment", [], _filter_costs, [], profession)
		var chip4: Button = _profession_buttons[filter_id]
		chip4.text = "%s %d" % [_filter_label(PROFESSION_FILTERS, str(filter_id)), count]
		_set_chip_selected(chip4, _filter_profession == str(filter_id), false)
	for filter_id in _cost_buttons:
		var costs: Array = [] if filter_id == "all" else [str(filter_id)]
		var count := _count_filter_cards(_filter_type, active_tribes, costs, active_schools, active_profession)
		var chip5: Button = _cost_buttons[filter_id]
		chip5.text = "%s %d" % [_filter_label(COST_FILTERS, str(filter_id)), count]
		var selected5 := false
		if filter_id == "all":
			selected5 = _filter_costs.is_empty()
		else:
			selected5 = _filter_costs.has(str(filter_id))
		_set_chip_selected(chip5, selected5, false)


func _filter_label(entries: Array, filter_id: String) -> String:
	for entry in entries:
		if str(entry["id"]) == filter_id:
			return str(entry["label"])
	return filter_id


func _set_chip_selected(button: Button, selected: bool, greyed: bool) -> void:
	Factory.set_menu_selected(button, selected and not greyed)


func _style_input(control: Control) -> void:
	control.add_theme_font_override("font", load(P.FONT_CJK))
	control.add_theme_font_size_override("font_size", P.CJK_12)
	control.add_theme_color_override("font_color", P.C_BONE)
	control.add_theme_stylebox_override("normal", Factory.pixel_style(A.panel_texture("inlay"), 12, P.TINT_PANEL))
	control.add_theme_stylebox_override("focus", Factory.pixel_style(A.quality_border("common"), 12, P.C_MENU_GOLD))
	if control is OptionButton:
		Factory.style_option(control as OptionButton)


func _hero_ids() -> Array[String]:
	var ids: Array[String] = []
	for hero_id in _db.heroes:
		ids.append(str(hero_id))
	ids.sort()
	return ids


func _choose_hero(hero_id: String) -> void:
	_selected_hero = hero_id
	_status_label.text = ""
	_refresh_all()


func _new_deck() -> void:
	_editing_id = ""
	_cards.clear()
	_name_input.text = ""
	if _selected_hero.is_empty():
		_selected_hero = _hero_ids()[0]
	_status_label.text = ""
	_saved_draft = _draft_snapshot()
	_refresh_all()


func _refresh_all() -> void:
	_refresh_pool()
	_refresh_filter_bar()
	_refresh_deck_list()
	_refresh_validation()
	for hero_id in _class_buttons:
		_set_selected(_class_buttons[hero_id], hero_id == _selected_hero)


func _refresh_pool() -> void:
	Factory.clear_children(_pool_grid)
	_pool_buttons.clear()
	_pool_ids.clear()
	if _selected_hero.is_empty() and not _catalog_only:
		return
	_pool_scroll.scroll_vertical = 0
	var active_tribes := _active_tribes()
	var active_schools := _active_schools()
	var active_profession := _active_profession()
	for def in _class_defs():
		if _filter_rarity != "all" and def.rarity != _filter_rarity:
			continue
		if _matches_filter(def, _filter_type, active_tribes, _filter_costs, active_schools, active_profession):
			_pool_ids.append(def.id)
	_pool_ids.sort_custom(func(a: String, b: String):
		var card_a := _db.get_card(a)
		var card_b := _db.get_card(b)
		if card_a.cost == card_b.cost:
			return card_a.name < card_b.name
		return card_a.cost < card_b.cost)
	for card_id in _pool_ids:
		var button := CatalogCard.new()
		button.name = "Pool_" + card_id
		button.set_meta("card_id", card_id)
		_pool_grid.add_child(button)
		button.setup(_db.get_card(card_id), Vector2(150, 202))
		button.inspect_requested.connect(func(): _show_card_details(card_id))
		if _catalog_only:
			button.pressed.connect(func(): _show_card_details(card_id))
		else:
			button.pressed.connect(func(): _add_card(card_id))
		_pool_buttons[card_id] = button
	_sync_pool_counts()
	if _pool_ids.is_empty():
		_pool_grid.add_child(Factory.cjk_label("没有符合筛选条件的卡牌", 16, P.C_MENU_SUBTLE))


func _add_card(card_id: String) -> void:
	var card := _db.get_card(card_id)
	if card == null or _catalog_only or _cards.size() >= 30:
		return
	var cap := 1 if card.rarity == "legendary" else 2
	if _card_count(card_id) >= cap:
		return
	_cards.append(card_id)
	_sync_pool_counts()
	_refresh_deck_list()
	_refresh_validation()


func _remove_card(card_id: String) -> void:
	_cards.erase(card_id)
	_sync_pool_counts()
	_refresh_deck_list()
	_refresh_validation()


func _refresh_deck_list() -> void:
	Factory.clear_children(_deck_list)
	_deck_buttons.clear()
	var ids := _cards.duplicate()
	ids.sort_custom(func(a: String, b: String):
		var card_a := _db.get_card(a)
		var card_b := _db.get_card(b)
		if card_a.cost == card_b.cost:
			return card_a.name < card_b.name
		return card_a.cost < card_b.cost)
	var rendered := {}
	for card_id in ids:
		if rendered.has(card_id):
			continue
		rendered[card_id] = true
		var def := _db.get_card(card_id)
		var button := Factory.menu_button("%2d   %s   x%d" % [def.cost, def.name, _card_count(card_id)], Vector2(0, 31))
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.clip_text = true
		button.tooltip_text = CatalogCard.RARITIES.get(def.rarity, CatalogCard.RARITIES["basic"])[0] + " · 左键移除，右键查看"
		var art := Factory.art_rect(A.card_illustration(card_id), Vector2.ZERO, Color(0.55, 0.55, 0.55, 0.78))
		art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		button.add_child(art)
		Factory.set_anchors(art, 0.78, 0.06, 0.99, 0.94)
		button.gui_input.connect(func(event: InputEvent):
			if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
				_show_card_details(card_id))
		button.name = "Deck_" + card_id
		button.set_meta("card_id", card_id)
		button.pressed.connect(func(): _remove_card(card_id))
		_deck_list.add_child(button)
		_deck_buttons[card_id] = button
	var deck_hero := _db.get_hero(_selected_hero)
	var profile := DeckConfigScript.priest_spell_profile(deck_hero.hero_class if deck_hero != null else "", _cards, _db)
	_count_label.text = "%s%d/30" % ["暗牧 · " if profile["shadow"] else "总张数 ", _cards.size()]


func _validate_current() -> Array[String]:
	var errors: Array[String] = []
	if _cards.size() != DeckConfigScript.DECK_SIZE:
		errors.append("卡组需恰好30张，当前%d张" % _cards.size())
	var name_counts := {}
	var legendary_names := {}
	var hero := _db.get_hero(_selected_hero)
	for card_id in _cards:
		var def := _db.get_card(card_id)
		if def == null or not def.collectible:
			errors.append("含未知或不可收集卡：" + card_id)
			continue
		name_counts[def.name] = int(name_counts.get(def.name, 0)) + 1
		if def.rarity == "legendary":
			legendary_names[def.name] = true
		if hero != null and not def.supports_class(hero.hero_class):
			errors.append("含非本职业卡：" + def.name)
	if hero != null:
		var profile := DeckConfigScript.priest_spell_profile(hero.hero_class, _cards, _db)
		var restriction := DeckConfigScript.priest_spell_error(profile)
		if not restriction.is_empty():
			errors.append(restriction)
	for card_name in name_counts:
		var count := int(name_counts[card_name])
		if count > 2:
			errors.append("同名超过2张：%s x%d" % [card_name, count])
		if count > 1 and legendary_names.has(card_name):
			errors.append("同名传说卡只能带1张：%s ×%d" % [card_name, count])
	return errors


func _refresh_validation() -> void:
	var errors := _validate_current()
	_validation_label.text = "\n".join(errors) if not errors.is_empty() else "构筑校验通过"
	_validation_label.add_theme_color_override("font_color", P.C_MENU_DANGER if not errors.is_empty() else P.C_SOUL)


func _save_deck() -> void:
	if not _storage_error.is_empty():
		_status_label.text = _storage_error
		return
	var errors := _validate_current()
	var deck_name := _name_input.text.strip_edges()
	if deck_name.is_empty():
		errors.append("请输入卡组名称")
	if not errors.is_empty():
		_status_label.text = "无法保存：" + "；".join(errors)
		_status_label.add_theme_color_override("font_color", P.C_MENU_DANGER)
		return
	var deck_id := _editing_id if not _editing_id.is_empty() else _next_deck_id()
	var cards := {}
	for card_id in _cards:
		cards[card_id] = int(cards.get(card_id, 0)) + 1
	var hero := _db.get_hero(_selected_hero)
	var deck := {
		"id": deck_id, "name": deck_name, "hero_id": _selected_hero,
		"hero_class": hero.hero_class, "cards": cards,
	}
	var candidate := _saved_decks.duplicate(true)
	candidate[deck_id] = deck
	var raw_decks := _sorted_raw_decks(candidate)
	var validated := DeckConfigScript.validate_decks(raw_decks, _db)
	if not validated.valid:
		_status_label.text = "保存校验失败：" + "；".join(validated.errors)
		_status_label.add_theme_color_override("font_color", P.C_MENU_DANGER)
		return
	var save_error := _write_root(save_path, raw_decks)
	if save_error != OK:
		_status_label.text = "无法保存卡组（%s）" % error_string(save_error)
		_status_label.add_theme_color_override("font_color", P.C_MENU_DANGER)
		return
	_editing_id = deck_id
	_saved_draft = _draft_snapshot()
	_load_saved_decks()
	_status_label.text = "已保存：" + deck_name
	_status_label.add_theme_color_override("font_color", P.C_SOUL)


func _load_saved_decks() -> void:
	_saved_decks.clear()
	_storage_error = ""
	if FileAccess.file_exists(save_path):
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(save_path))
		if not (parsed is Dictionary and parsed.get("decks") is Array):
			_storage_error = "卡组存档格式有误，请先恢复原存档"
		else:
			var raw_decks: Variant = parsed.get("decks", [])
			if raw_decks is Array and not raw_decks.is_empty():
				var service := DeckConfigScript.load_from_path(save_path, _db)
				if service.valid:
					for raw in raw_decks:
						if not raw is Dictionary:
							continue
						var deck_id := str(raw.get("id", ""))
						var deck: Dictionary = service.get_deck(deck_id)
						_saved_decks[deck_id] = {
							"id": deck_id, "name": str(deck.get("name", deck_id)),
							"hero_id": str(deck.get("hero_id", "")),
							"hero_class": str(deck.get("hero_class", "")),
							"cards": raw.get("cards", {}).duplicate(true),
						}
				else:
					_storage_error = "存档读取失败：" + "；".join(service.errors)
	_refresh_saved_options()


func _refresh_saved_options() -> void:
	_saved_option.clear()
	var ids := _saved_decks.keys()
	ids.sort()
	for deck_id in ids:
		var deck: Dictionary = _saved_decks[deck_id]
		var class_text := LogLocalization.hero_class_name(str(deck.get("hero_class", "")))
		var cards_dict: Dictionary = deck.get("cards", {})
		var card_count := 0
		for card_id in cards_dict:
			card_count += int(cards_dict[card_id])
		_saved_option.add_item("%s · %s · %d张" % [
			str(deck.get("name", deck_id)), class_text, card_count])
		_saved_option.set_item_metadata(_saved_option.item_count - 1, deck_id)
	_saved_option.disabled = ids.is_empty()
	if _saved_decks.has(_editing_id):
		for index in _saved_option.item_count:
			if str(_saved_option.get_item_metadata(index)) == _editing_id:
				_saved_option.select(index)


func _load_selected_deck() -> void:
	var deck_id := _selected_saved_id()
	if deck_id.is_empty() or not _saved_decks.has(deck_id):
		return
	var deck: Dictionary = _saved_decks[deck_id]
	_editing_id = deck_id
	_name_input.text = str(deck.get("name", deck_id))
	_selected_hero = str(deck.get("hero_id", ""))
	_cards.clear()
	var cards: Dictionary = deck.get("cards", {})
	for card_id in cards:
		for _count in int(cards[card_id]):
			_cards.append(str(card_id))
	_saved_draft = _draft_snapshot()
	_status_label.text = "已读取：" + _name_input.text
	_refresh_all()


func _delete_selected_deck() -> void:
	if not _storage_error.is_empty() or not _saved_decks.has(_editing_id):
		return
	var candidate := _saved_decks.duplicate(true)
	candidate.erase(_editing_id)
	if _write_root(save_path, _sorted_raw_decks(candidate)) != OK:
		_status_label.text = "删除失败，原卡组仍保留"
		return
	_saved_decks = candidate
	_new_deck()
	_refresh_saved_options()
	_show_collection()


func _selected_saved_id() -> String:
	if _saved_option.selected < 0 or _saved_option.item_count == 0:
		return ""
	return str(_saved_option.get_item_metadata(_saved_option.selected))


func _next_deck_id() -> String:
	var index := 1
	while _saved_decks.has("user_deck_%d" % index):
		index += 1
	return "user_deck_%d" % index


func _sorted_raw_decks(decks: Dictionary) -> Array:
	var ids := decks.keys()
	ids.sort()
	var result: Array = []
	for deck_id in ids:
		result.append(decks[deck_id].duplicate(true))
	return result


func _write_root(path: String, decks: Array) -> Error:
	var absolute_path := ProjectSettings.globalize_path(path)
	var folder := absolute_path.get_base_dir()
	if not DirAccess.dir_exists_absolute(folder):
		var folder_error := DirAccess.make_dir_recursive_absolute(folder)
		if folder_error != OK:
			return folder_error
	var temporary := "%s.%d.%d.%d.tmp" % [absolute_path, OS.get_process_id(), get_instance_id(), Time.get_ticks_usec()]
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	var root := {"version": "1.0", "source_baseline": "v0.1.2", "decks": decks}
	file.store_string(JSON.stringify(root, "\t"))
	file.flush()
	var result := file.get_error()
	file.close()
	if result == OK:
		result = DirAccess.rename_absolute(temporary, absolute_path)
	if result != OK:
		DirAccess.remove_absolute(temporary)
	return result


func _card_count(card_id: String) -> int:
	return _cards.count(card_id)


func _set_selected(button: Button, selected: bool) -> void:
	Factory.set_menu_selected(button, selected)


func _open_catalog() -> void:
	_catalog_only = true
	_workspace_title.text = "卡牌图鉴"
	_pool_title.text = "全部卡牌"
	_pool_panel.get_node("PoolControlsHint").hide()
	_class_panel.hide()
	_deck_panel.hide()
	_catalog_panel.show()
	Factory.set_anchors(_pool_panel, 0.02, 0.12, 0.745, 0.97)
	_reset_browser_filters()
	_refresh_pool()
	_refresh_filter_bar()
	_show_workspace()


func _reset_browser_filters() -> void:
	_filter_type = "all"
	_filter_tribes.clear()
	_filter_schools.clear()
	_filter_costs.clear()
	_filter_profession = "all"
	_filter_rarity = "all"


func _show_card_details(card_id: String) -> void:
	var def := _db.get_card(card_id)
	if def == null:
		return
	if _card_detail == null:
		_card_detail = PopupPanel.new()
		_card_detail.name = "CatalogCardDetails"
		Factory.style_popup(_card_detail)
		add_child(_card_detail)
	Factory.clear_children(_card_detail)
	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", 6)
	_card_detail.add_child(layout)
	var frame := CatalogCard.new()
	frame.name = "ExpandedCatalogCard"
	layout.add_child(frame)
	frame.setup(def, Vector2(280, 414), true)
	frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var close_button := Factory.menu_button("关闭卡牌详情", Vector2(140, 36))
	close_button.name = "CloseCatalogCardDetails"
	close_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	close_button.pressed.connect(_card_detail.hide)
	layout.add_child(close_button)
	_card_detail.popup_centered(Vector2i(308, 484))


func _build_catalog_sidebar() -> void:
	_catalog_panel = Factory.menu_panel()
	Factory.set_anchors(_catalog_panel, 0.755, 0.12, 0.98, 0.97)
	_workspace.add_child(_catalog_panel)
	var sidebar := VBoxContainer.new()
	sidebar.add_theme_constant_override("separation", 12)
	Factory.set_anchors(sidebar, 0.08, 0.05, 0.92, 0.95)
	_catalog_panel.add_child(sidebar)
	sidebar.add_child(Factory.cjk_label("稀有度", P.CJK_24, P.C_MENU_GOLD))
	for rarity in CatalogCard.RARITIES:
		var rank: Array = CatalogCard.RARITIES[rarity]
		sidebar.add_child(Factory.cjk_label(rank[0], 18, rank[1]))
	var help := Factory.cjk_label("点击卡牌可放大查看完整描述。", 14, P.C_MENU_SUBTLE)
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sidebar.add_child(help)
	_catalog_panel.hide()


func _sync_pool_counts() -> void:
	for card_id in _pool_buttons:
		var def := _db.get_card(card_id)
		var cap := 1 if def.rarity == "legendary" else 2
		var count := _card_count(card_id)
		_pool_buttons[card_id].set_quantity(count, cap, not _catalog_only and (count >= cap or _cards.size() >= 30))



func _fit_catalog_grid() -> void:
	_pool_grid.columns = clampi(floori((_pool_scroll.size.x - 12) / 158.0), 1, 5)
