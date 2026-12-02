extends Control
## 主菜单、模式选择和对战配置。

signal start_requested(hero_id: String, deck_id: String)
signal matchmaking_requested(hero_id: String, deck_id: String, server_url: String)
signal room_create_requested(hero_id: String, deck_id: String, server_url: String)
signal room_join_requested(hero_id: String, deck_id: String, room_code: String, server_url: String)
signal ai_start_requested(player_hero_id: String, player_deck_id: String, ai_hero_id: String, ai_deck_id: String)
signal editor_requested
signal history_requested
signal switch_account_requested

const Factory = preload("res://scripts/ui/ui_factory.gd")
const A = preload("res://scripts/ui/asset_registry.gd")
const P := preload("res://scripts/ui/px_theme.gd")
const LogLocalization = preload("res://scripts/ui/log_localization.gd")
const NetConfig = preload("res://scripts/net/network_config.gd")
const VersionInfo = preload("res://scripts/net/version_info.gd")

var _db: YXCardDatabase = null
var _deck_service: YXDeckConfigService = null
var _user_deck_service: YXDeckConfigService = null
var _selected_hero: String = ""
var _selected_deck: String = ""
var _hero_buttons: Dictionary = {}
var _deck_buttons: Dictionary = {}
var _confirm: Button = null
var _mode: String = "matchmaking"
var _mode_buttons: Dictionary = {}
var _ai_panel: VBoxContainer = null
var _ai_hero_select: OptionButton = null
var _ai_deck_select: OptionButton = null
var _online_panel: VBoxContainer = null
var _server_url_input: LineEdit = null
var _room_join_row: HBoxContainer = null
var _room_code_input: LineEdit = null
var _join_room_button: Button = null
var _deck_scroll: ScrollContainer = null
var _landing: Control
var _modes: Control
var _setup_layer: Control
var _setup_title: Label
var _setup_hint: Label
var _deck_hint: Label
var _account_label: Label = null
var _title_glow: Tween


func setup(db: YXCardDatabase, deck_service: YXDeckConfigService, user_deck_service: YXDeckConfigService = null) -> void:
	_db = db
	_deck_service = deck_service
	_user_deck_service = user_deck_service
	_rebuild()


func update_user_decks(service: YXDeckConfigService) -> void:
	_user_deck_service = service
	_rebuild_decks()
	if not _deck_buttons.has(_selected_deck):
		_selected_deck = ""
	_rebuild_ai_decks()
	_update_highlights()


func set_account(account: Dictionary) -> void:
	if _account_label == null:
		return
	var nickname := str(account.get("nickname", "")).strip_edges()
	_account_label.text = ("玩家：%s" % nickname) if not nickname.is_empty() else "未登录"


func _rebuild() -> void:
	if _title_glow != null and _title_glow.is_valid():
		_title_glow.kill()
	Factory.clear_children(self)
	var background := Factory.background("menu")
	add_child(background)
	Factory.set_anchors(background, 0, 0, 1, 1)
	var cover := A.texture(A.MENU_OBSERVATORY)
	if cover != null:
		var artwork := TextureRect.new()
		artwork.texture = cover
		artwork.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		artwork.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		artwork.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(artwork)
		Factory.set_anchors(artwork, 0, 0, 1, 1)
	var shade := Factory.color_rect(Color(0.04, 0.03, 0.02, 0.40))
	add_child(shade)
	Factory.set_anchors(shade, 0, 0, 1, 1)
	_build_menu()
	_setup_layer = _page("BattleSetup")
	_setup_title = Factory.cjk_label("", P.CJK_36, P.C_BONE)
	_setup_title.position = Vector2(52, 24)
	_setup_layer.add_child(_setup_title)
	_setup_hint = Factory.cjk_label("", P.CJK_12, P.C_MENU_SUBTLE)
	_setup_hint.position = Vector2(54, 78)
	_setup_layer.add_child(_setup_hint)
	var setup_back := Factory.menu_button("返回模式选择", Vector2(180, 42))
	setup_back.name = "BattleSetupBack"
	setup_back.position = Vector2(1048, 34)
	setup_back.pressed.connect(func(): _show_page(_modes))
	_setup_layer.add_child(setup_back)

	var hero_panel := Factory.menu_panel()
	Factory.set_anchors(hero_panel, 0.04, 0.16, 0.56, 0.86)
	_setup_layer.add_child(hero_panel)
	var hero_title := Factory.cjk_label("选择英雄", P.CJK_24, P.C_MENU_GOLD)
	hero_title.position = Vector2(22, 16)
	hero_panel.add_child(hero_title)
	var hero_grid := GridContainer.new()
	hero_grid.columns = 2
	Factory.set_anchors(hero_grid, 0.035, 0.13, 0.965, 0.96)
	hero_grid.add_theme_constant_override("h_separation", 12)
	hero_grid.add_theme_constant_override("v_separation", 12)
	hero_panel.add_child(hero_grid)

	_hero_buttons.clear()
	if _db != null:
		var hero_ids: Array = []
		for hero_id in _db.heroes:
			hero_ids.append(str(hero_id))
		hero_ids.sort()
		for hero_id in hero_ids:
			var hero: YXHeroDef = _db.get_hero(hero_id)
			var button := Factory.menu_button("", Vector2(266, 70))
			button.set_meta("hero_id", hero.id)
			var portrait := Factory.hero_portrait(hero_id, Vector2(48, 48))
			portrait.name = "HeroPortrait"
			portrait.position = Vector2(8, 11)
			button.add_child(portrait)
			var name_label := Factory.cjk_label(hero.name, P.CJK_24, P.C_BONE)
			name_label.position = Vector2(68, 10)
			button.add_child(name_label)
			var detail := Factory.cjk_label("%s · %d 生命" % [LogLocalization.hero_class_name(hero.hero_class), hero.health], P.CJK_12, P.C_MENU_SUBTLE)
			detail.position = Vector2(68, 42)
			button.add_child(detail)
			var captured: String = hero.id
			button.pressed.connect(func(): _choose_hero(captured))
			hero_grid.add_child(button)
			_hero_buttons[hero.id] = button

	var deck_panel := Factory.menu_panel()
	Factory.set_anchors(deck_panel, 0.58, 0.16, 0.96, 0.86)
	_setup_layer.add_child(deck_panel)
	var deck_title := Factory.cjk_label("选 择 卡 组", P.CJK_24, P.C_MENU_GOLD)
	deck_title.position = Vector2(16, 12)
	deck_panel.add_child(deck_title)
	_deck_hint = Factory.cjk_label("请先选择英雄", P.CJK_12, P.C_MENU_SUBTLE)
	_deck_hint.position = Vector2(16, 52)
	deck_panel.add_child(_deck_hint)
	_ai_panel = VBoxContainer.new()
	_ai_panel.name = "AiOpponentPanel"
	Factory.set_anchors(_ai_panel, 0.05, 0.15, 0.95, 0.32)
	_ai_panel.add_theme_constant_override("separation", 8)
	_ai_panel.visible = false
	deck_panel.add_child(_ai_panel)
	var ai_hero_row := HBoxContainer.new()
	ai_hero_row.add_theme_constant_override("separation", 8)
	_ai_panel.add_child(ai_hero_row)
	var ai_hero_label := Factory.cjk_label("AI 英雄", P.CJK_12, P.C_MENU_GOLD)
	ai_hero_label.custom_minimum_size = Vector2(72, 32)
	ai_hero_row.add_child(ai_hero_label)
	_ai_hero_select = OptionButton.new()
	_ai_hero_select.name = "AiHeroSelect"
	Factory.style_option(_ai_hero_select)
	_ai_hero_select.custom_minimum_size = Vector2(220, 32)
	_ai_hero_select.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ai_hero_select.add_item("随机英雄")
	_ai_hero_select.set_item_metadata(0, "")
	if _db != null:
		var ai_hero_ids: Array = []
		for hero_id in _db.heroes:
			ai_hero_ids.append(str(hero_id))
		ai_hero_ids.sort()
		for hero_id in ai_hero_ids:
			var ai_hero: YXHeroDef = _db.get_hero(hero_id)
			_ai_hero_select.add_item(ai_hero.name)
			_ai_hero_select.set_item_metadata(_ai_hero_select.item_count - 1, hero_id)
	_ai_hero_select.item_selected.connect(_on_ai_hero_selected)
	ai_hero_row.add_child(_ai_hero_select)
	var ai_deck_row := HBoxContainer.new()
	ai_deck_row.add_theme_constant_override("separation", 8)
	_ai_panel.add_child(ai_deck_row)
	var ai_deck_label := Factory.cjk_label("AI 卡组", P.CJK_12, P.C_MENU_GOLD)
	ai_deck_label.custom_minimum_size = Vector2(72, 32)
	ai_deck_row.add_child(ai_deck_label)
	_ai_deck_select = OptionButton.new()
	_ai_deck_select.name = "AiDeckSelect"
	Factory.style_option(_ai_deck_select)
	_ai_deck_select.custom_minimum_size = Vector2(220, 32)
	_ai_deck_select.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ai_deck_row.add_child(_ai_deck_select)
	_rebuild_ai_decks()

	_online_panel = VBoxContainer.new()
	_online_panel.name = "OnlineConfigPanel"
	Factory.set_anchors(_online_panel, 0.05, 0.145, 0.95, 0.33)
	_online_panel.add_theme_constant_override("separation", 8)
	_online_panel.visible = false
	deck_panel.add_child(_online_panel)

	var net_cfg := NetConfig.load_config()
	var server_row := HBoxContainer.new()
	server_row.add_theme_constant_override("separation", 8)
	_online_panel.add_child(server_row)
	var server_label := Factory.cjk_label("服务器", P.CJK_12, P.C_MENU_GOLD)
	server_label.custom_minimum_size = Vector2(68, 32)
	server_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	server_row.add_child(server_label)
	_server_url_input = LineEdit.new()
	_server_url_input.name = "ServerUrlInput"
	_server_url_input.text = str(net_cfg.get("server_url", NetConfig.DEFAULT_SERVER_URL))
	_server_url_input.placeholder_text = NetConfig.DEFAULT_SERVER_URL
	_server_url_input.custom_minimum_size = Vector2(200, 32)
	_server_url_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_server_url_input.add_theme_font_override("font", load(P.FONT_CJK))
	_server_url_input.add_theme_font_size_override("font_size", P.CJK_12)
	_server_url_input.add_theme_color_override("font_color", P.C_BONE)
	server_row.add_child(_server_url_input)

	_room_join_row = HBoxContainer.new()
	_room_join_row.name = "RoomJoinRow"
	_room_join_row.add_theme_constant_override("separation", 8)
	_room_join_row.visible = false
	_online_panel.add_child(_room_join_row)
	var room_label := Factory.cjk_label("房间号", P.CJK_12, P.C_MENU_GOLD)
	room_label.custom_minimum_size = Vector2(68, 32)
	room_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_room_join_row.add_child(room_label)
	_room_code_input = LineEdit.new()
	_room_code_input.name = "RoomCodeInput"
	_room_code_input.placeholder_text = "输入好友房间号"
	_room_code_input.custom_minimum_size = Vector2(130, 32)
	_room_code_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_room_code_input.add_theme_font_override("font", load(P.FONT_CJK))
	_room_code_input.add_theme_font_size_override("font_size", P.CJK_12)
	_room_code_input.add_theme_color_override("font_color", P.C_BONE)
	_room_code_input.text_changed.connect(func(_t: String): _update_highlights())
	_room_join_row.add_child(_room_code_input)
	_join_room_button = Factory.menu_button("加入房间", Vector2(100, 32))
	_join_room_button.name = "JoinRoomButton"
	_join_room_button.disabled = true
	_join_room_button.pressed.connect(_on_join_room)
	_room_join_row.add_child(_join_room_button)

	var deck_scroll := ScrollContainer.new()
	deck_scroll.name = "DeckScroll"
	Factory.set_anchors(deck_scroll, 0.05, 0.20, 0.95, 0.94)
	deck_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	deck_panel.add_child(deck_scroll)
	_deck_scroll = deck_scroll
	var deck_list := VBoxContainer.new()
	deck_list.name = "DeckList"
	deck_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	deck_list.add_theme_constant_override("separation", 12)
	deck_scroll.add_child(deck_list)
	_deck_buttons.clear()

	_confirm = Factory.menu_button("开始对战", Vector2(264, 56))
	_confirm.name = "StartBattleButton"
	_confirm.position = Vector2(964, 636)
	_confirm.add_theme_font_size_override("font_size", P.CJK_24)
	Factory.set_menu_selected(_confirm, true)
	_confirm.disabled = true
	_confirm.pressed.connect(_on_confirm)
	_setup_layer.add_child(_confirm)
	var edit := Factory.menu_button("我的收藏", Vector2(180, 48))
	edit.position = Vector2(52, 640)
	edit.name = "BattleCollectionButton"
	edit.pressed.connect(func(): editor_requested.emit())
	_setup_layer.add_child(edit)
	_apply_mode_visibility()
	_update_highlights()
	_show_page(_landing)


func _build_menu() -> void:
	_landing = _page("MainMenu")
	var menu := VBoxContainer.new()
	menu.add_theme_constant_override("separation", 18)
	_landing.add_child(menu)
	Factory.set_anchors(menu, 0.065, 0.31, 0.325, 0.83)
	var heading := Factory.display_label("异学命途", P.CJK_36, P.C_BONE)
	menu.add_child(heading)
	_title_glow = create_tween().set_loops()
	_title_glow.tween_method(func(strength: float):
		heading.add_theme_color_override("font_shadow_color", P.C_EMBER.lerp(P.C_BLOOD_DK, strength)),
		0.15, 0.9, 1.8).set_trans(Tween.TRANS_SINE)
	_title_glow.tween_method(func(strength: float):
		heading.add_theme_color_override("font_shadow_color", P.C_EMBER.lerp(P.C_BLOOD_DK, strength)),
		0.9, 0.15, 1.8).set_trans(Tween.TRANS_SINE)
	var play := Factory.menu_button("开始游戏", Vector2(0, 68))
	play.name = "PlayButton"
	play.add_theme_font_size_override("font_size", P.CJK_24)
	Factory.set_menu_selected(play, true)
	play.pressed.connect(func(): _show_page(_modes))
	menu.add_child(play)
	var collection := Factory.menu_button("我的收藏", Vector2(0, 56))
	collection.name = "DeckEditorButton"
	collection.add_theme_font_size_override("font_size", P.CJK_24)
	collection.pressed.connect(func(): editor_requested.emit())
	menu.add_child(collection)
	var history := Factory.menu_button("历史战绩", Vector2(0, 56))
	history.name = "MatchHistoryButton"
	history.add_theme_font_size_override("font_size", P.CJK_24)
	history.pressed.connect(func(): history_requested.emit())
	menu.add_child(history)

	var account_panel := Factory.menu_panel()
	account_panel.name = "AccountBar"
	Factory.set_anchors(account_panel, 0.66, 0.04, 0.96, 0.115)
	_landing.add_child(account_panel)
	var account_row := HBoxContainer.new()
	account_row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	account_row.offset_left = 14
	account_row.offset_right = -10
	account_row.add_theme_constant_override("separation", 10)
	account_row.alignment = BoxContainer.ALIGNMENT_CENTER
	account_panel.add_child(account_row)
	_account_label = Factory.cjk_label("未登录", P.CJK_12, P.C_MENU_GOLD)
	_account_label.name = "AccountNicknameLabel"
	_account_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	account_row.add_child(_account_label)
	var switch_btn := Factory.menu_button("切换账号", Vector2(104, 34))
	switch_btn.name = "SwitchAccountButton"
	switch_btn.pressed.connect(func(): switch_account_requested.emit())
	account_row.add_child(switch_btn)

	var version_label := Factory.cjk_label("V" + VersionInfo.current_version(), P.CJK_12, P.C_MENU_SUBTLE)
	version_label.name = "VersionLabel"
	version_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	Factory.set_anchors(version_label, 0.80, 0.94, 0.97, 0.985)
	_landing.add_child(version_label)

	_modes = _page("ModeSelection")
	var panel := Factory.menu_panel()
	_modes.add_child(panel)
	Factory.set_anchors(panel, 0.12, 0.24, 0.88, 0.76)
	var choices := VBoxContainer.new()
	choices.add_theme_constant_override("separation", 16)
	panel.add_child(choices)
	Factory.set_anchors(choices, 0.05, 0.10, 0.95, 0.94)
	choices.add_child(Factory.display_label("选择模式", P.CJK_36, P.C_BONE))
	var row := HBoxContainer.new()
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 16)
	choices.add_child(row)
	_mode_buttons.clear()
	var mode_specs := [
		{"id": "ai", "title": "人机对战", "node": "AiModeButton", "desc": "挑战电脑对手"},
		{"id": "matchmaking", "title": "匹配对战", "node": "MatchmakingModeButton", "desc": "在线匹配真实对手"},
		{"id": "room", "title": "开房间", "node": "RoomModeButton", "desc": "创建或加入好友房间"},
	]
	for spec in mode_specs:
		var mode_id: String = spec["id"]
		var tile := VBoxContainer.new()
		tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tile.add_theme_constant_override("separation", 8)
		row.add_child(tile)
		var button := Factory.menu_button(str(spec["title"]), Vector2(0, 80))
		button.name = str(spec["node"])
		button.add_theme_font_size_override("font_size", P.CJK_24)
		button.pressed.connect(func(): _set_mode(mode_id))
		tile.add_child(button)
		var desc_label := Factory.cjk_label(str(spec["desc"]), P.CJK_12, P.C_MENU_SUBTLE)
		desc_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		tile.add_child(desc_label)
		_mode_buttons[mode_id] = button
	var back := Factory.menu_button("返回主菜单", Vector2(168, 44))
	back.name = "ModeBackButton"
	back.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	back.pressed.connect(func(): _show_page(_landing))
	choices.add_child(back)


func _page(page_name: String) -> Control:
	var page := Control.new()
	page.name = page_name
	add_child(page)
	page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return page


func _show_page(page: Control) -> void:
	for layer in [_landing, _modes, _setup_layer]:
		layer.visible = layer == page


func _choose_hero(hero_id: String) -> void:
	if _selected_hero == hero_id or _db.get_hero(hero_id) == null:
		return
	_selected_hero = hero_id
	_selected_deck = ""
	_deck_hint.text = "选择一套同职业的卡组"
	_rebuild_decks()
	_update_highlights()


func _rebuild_decks() -> void:
	var deck_list := get_node_or_null("DeckList") as VBoxContainer
	if deck_list == null:
		deck_list = _find_child_by_name(self, "DeckList") as VBoxContainer
	if deck_list == null:
		return
	Factory.clear_children(deck_list)
	_deck_buttons.clear()
	if _selected_hero.is_empty():
		return
	var overviews: Array = _all_deck_overviews()
	var hero := _db.get_hero(_selected_hero)
	for overview in overviews:
		var deck_id := str(overview.get("id", ""))
		var matches := str(overview.get("hero_class", "")) == hero.hero_class
		var class_name_text := LogLocalization.hero_class_name(str(overview.get("hero_class", "")))
		if bool(overview.get("shadow_priest", false)):
			class_name_text = "暗牧"
		var button := Factory.menu_button("%s · %s（%d 张）" % [
			str(overview.get("name", deck_id)),
			class_name_text,
			int(overview.get("card_count", 0))], Vector2(288, 52))
		button.set_meta("deck_id", deck_id)
		button.disabled = not matches
		button.tooltip_text = "职业匹配，可选择" if matches else "职业不匹配，不可选择"
		button.pressed.connect(func(): _choose_deck(deck_id))
		deck_list.add_child(button)
		_deck_buttons[deck_id] = button


func _all_deck_overviews() -> Array:
	var overviews: Array = []
	if _user_deck_service != null:
		for item in _user_deck_service.list_decks():
			var overview: Dictionary = item.duplicate(true)
			overview["id"] = "user:" + str(item.get("id", ""))
			overview["name"] = "【自组】" + str(item.get("name", ""))
			overviews.append(overview)
	if _deck_service != null:
		for item in _deck_service.list_decks():
			var overview: Dictionary = item.duplicate(true)
			overview["name"] = "【预组】" + str(item.get("name", ""))
			overviews.append(overview)
	return overviews


func _rebuild_ai_decks() -> void:
	if _ai_deck_select == null:
		return
	var previous := _selected_ai_deck_id()
	_ai_deck_select.clear()
	_ai_deck_select.add_item("随机卡组")
	_ai_deck_select.set_item_metadata(0, "")
	var filter_hero := _selected_ai_hero_id()
	var filter_class := ""
	if not filter_hero.is_empty() and _db != null:
		var hero := _db.get_hero(filter_hero)
		if hero != null:
			filter_class = hero.hero_class
	for overview in _all_deck_overviews():
		if not filter_class.is_empty() and str(overview.get("hero_class", "")) != filter_class:
			continue
		var item_name := "%s · %d 张" % [str(overview.get("name", "")), int(overview.get("card_count", 0))]
		_ai_deck_select.add_item(item_name)
		_ai_deck_select.set_item_metadata(_ai_deck_select.item_count - 1, str(overview.get("id", "")))
	for index in _ai_deck_select.item_count:
		if str(_ai_deck_select.get_item_metadata(index)) == previous:
			_ai_deck_select.select(index)
			return
	_ai_deck_select.select(0)


func _on_ai_hero_selected(_index: int) -> void:
	_rebuild_ai_decks()
	_update_highlights()


func _selected_ai_hero_id() -> String:
	if _ai_hero_select == null or _ai_hero_select.selected < 0:
		return ""
	return str(_ai_hero_select.get_item_metadata(_ai_hero_select.selected))


func _selected_ai_deck_id() -> String:
	if _ai_deck_select == null or _ai_deck_select.selected < 0:
		return ""
	return str(_ai_deck_select.get_item_metadata(_ai_deck_select.selected))


func _set_mode(mode: String) -> void:
	_mode = mode
	match mode:
		"ai":
			_setup_title.text = "人机对战"
			_setup_hint.text = "选择英雄与卡组，可指定电脑对手。"
			_confirm.text = "开始对战"
		"room":
			_setup_title.text = "开房间"
			_setup_hint.text = "选择英雄与卡组后创建房间，或输入好友房间号加入。"
			_confirm.text = "创建房间"
		_:
			_setup_title.text = "匹配对战"
			_setup_hint.text = "选择英雄与卡组，连接服务器匹配真实对手。"
			_confirm.text = "开始匹配"
	_show_page(_setup_layer)
	_apply_mode_visibility()
	_update_highlights()


func _apply_mode_visibility() -> void:
	if _ai_panel != null:
		_ai_panel.visible = _mode == "ai"
	if _online_panel != null:
		_online_panel.visible = _mode in ["matchmaking", "room"]
	if _room_join_row != null:
		_room_join_row.visible = _mode == "room"
	if _deck_scroll != null:
		if _mode == "ai" or _mode == "room":
			_deck_scroll.anchor_top = 0.35
		elif _mode == "matchmaking":
			_deck_scroll.anchor_top = 0.25
		else:
			_deck_scroll.anchor_top = 0.18


func _choose_deck(deck_id: String) -> void:
	if not _deck_buttons.has(deck_id) or _deck_buttons[deck_id].disabled:
		return
	_selected_deck = deck_id
	_update_highlights()


func _update_highlights() -> void:
	for hero_id in _hero_buttons:
		_set_selected(_hero_buttons[hero_id], hero_id == _selected_hero)
	for deck_id in _deck_buttons:
		_set_selected(_deck_buttons[deck_id], deck_id == _selected_deck)
	for mode_id in _mode_buttons:
		_set_selected(_mode_buttons[mode_id], mode_id == _mode)
	var ready := not _selected_hero.is_empty() and not _selected_deck.is_empty()
	if _confirm != null and is_instance_valid(_confirm):
		_confirm.disabled = not ready
	if _join_room_button != null and is_instance_valid(_join_room_button):
		var has_code := _room_code_input != null and not _room_code_input.text.strip_edges().is_empty()
		_join_room_button.disabled = not (ready and has_code)


func _set_selected(button: Button, selected: bool) -> void:
	Factory.set_menu_selected(button, selected)


func _current_server_url() -> String:
	var url := _server_url_input.text.strip_edges() if _server_url_input != null else ""
	if url.is_empty():
		url = NetConfig.DEFAULT_SERVER_URL
	NetConfig.save_config(url)
	return url


func _on_confirm() -> void:
	if _selected_hero.is_empty() or _selected_deck.is_empty():
		return
	if _mode == "ai":
		ai_start_requested.emit(
			_selected_hero, _selected_deck, _selected_ai_hero_id(), _selected_ai_deck_id()
		)
		return
	if _mode == "room":
		room_create_requested.emit(_selected_hero, _selected_deck, _current_server_url())
		return
	matchmaking_requested.emit(_selected_hero, _selected_deck, _current_server_url())


func _on_join_room() -> void:
	if _selected_hero.is_empty() or _selected_deck.is_empty() or _room_code_input == null:
		return
	var code := _room_code_input.text.strip_edges().to_upper()
	if code.is_empty():
		return
	room_join_requested.emit(_selected_hero, _selected_deck, code, _current_server_url())


func _find_child_by_name(node: Node, child_name: String) -> Node:
	for child in node.get_children():
		if child.name == child_name:
			return child
		var found := _find_child_by_name(child, child_name)
		if found != null:
			return found
	return null
