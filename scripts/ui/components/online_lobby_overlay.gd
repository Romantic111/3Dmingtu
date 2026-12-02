extends Control
## 联机大厅浮层：展示匹配排队进度、好友房间等待状态与连接错误提示。

signal cancel_matchmaking_requested
signal retry_requested
signal room_ready_toggled(ready: bool)
signal leave_room_requested

const Factory = preload("res://scripts/ui/ui_factory.gd")
const P = preload("res://scripts/ui/px_theme.gd")

var mode: String = "" # "matchmaking" | "room"
var room_code: String = ""
var local_ready: bool = false

var _title_label: Label = null
var _status_label: Label = null
var _meta_label: Label = null
var _room_code_row: HBoxContainer = null
var _room_code_label: Label = null
var _copy_button: Button = null
var _players_box: VBoxContainer = null
var _ready_button: Button = null
var _retry_button: Button = null
var _cancel_button: Button = null
var _elapsed: float = 0.0
var _counting: bool = false


func _ready() -> void:
	name = "OnlineLobbyOverlay"
	z_index = 420
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var shade := Factory.color_rect(Color(0.0, 0.0, 0.0, 0.62))
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(shade)

	var panel := Factory.menu_panel()
	panel.name = "OnlineLobbyPanel"
	Factory.set_anchors(panel, 0.22, 0.20, 0.78, 0.80)
	add_child(panel)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for edge in ["left", "top", "right", "bottom"]:
		margin.add_theme_constant_override("margin_" + edge, 26)
	panel.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 14)
	margin.add_child(vbox)

	_title_label = Factory.cjk_label("联机大厅", P.CJK_36, P.C_MENU_GOLD)
	_title_label.name = "LobbyTitle"
	vbox.add_child(_title_label)

	_meta_label = Factory.cjk_label("", P.CJK_12, P.C_MENU_SUBTLE)
	_meta_label.name = "LobbyMeta"
	_meta_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_meta_label)

	_room_code_row = HBoxContainer.new()
	_room_code_row.name = "RoomCodeRow"
	_room_code_row.add_theme_constant_override("separation", 12)
	_room_code_row.visible = false
	vbox.add_child(_room_code_row)

	_room_code_label = Factory.cjk_label("", P.CJK_24, P.C_BONE)
	_room_code_label.name = "RoomCodeLabel"
	_room_code_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_room_code_row.add_child(_room_code_label)

	_copy_button = Factory.menu_button("复制房间号", Vector2(132, 38))
	_copy_button.name = "CopyRoomCodeButton"
	_copy_button.pressed.connect(_on_copy_room_code)
	_room_code_row.add_child(_copy_button)

	_status_label = Factory.cjk_label("", P.CJK_24, P.C_BONE)
	_status_label.name = "LobbyStatus"
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_status_label)

	_players_box = VBoxContainer.new()
	_players_box.name = "RoomPlayersBox"
	_players_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_players_box.add_theme_constant_override("separation", 10)
	vbox.add_child(_players_box)

	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 14)
	actions.alignment = BoxContainer.ALIGNMENT_END
	vbox.add_child(actions)

	_retry_button = Factory.menu_button("重试连接", Vector2(136, 44))
	_retry_button.name = "RetryOnlineButton"
	_retry_button.visible = false
	_retry_button.pressed.connect(func(): retry_requested.emit())
	actions.add_child(_retry_button)

	_ready_button = Factory.menu_button("准备对战", Vector2(150, 44))
	_ready_button.name = "RoomReadyButton"
	Factory.set_menu_selected(_ready_button, true)
	_ready_button.visible = false
	_ready_button.pressed.connect(_on_ready_pressed)
	actions.add_child(_ready_button)

	_cancel_button = Factory.menu_button("取消", Vector2(136, 44))
	_cancel_button.name = "CancelOnlineButton"
	_cancel_button.pressed.connect(_on_cancel_pressed)
	actions.add_child(_cancel_button)

	visible = false


func _process(delta: float) -> void:
	if not visible or not _counting:
		return
	_elapsed += delta
	if mode == "matchmaking":
		var secs := int(_elapsed)
		_status_label.text = "正在匹配对手... %02d:%02d" % [secs / 60, secs % 60]


func show_matchmaking(hero_name: String, deck_name: String, server_url: String) -> void:
	mode = "matchmaking"
	room_code = ""
	local_ready = false
	_elapsed = 0.0
	_counting = true
	_title_label.text = "匹配对战"
	_meta_label.text = "英雄：%s  |  卡组：%s\n服务器：%s" % [hero_name, deck_name, server_url]
	_status_label.text = "正在连接服务器并加入匹配队列..."
	_status_label.add_theme_color_override("font_color", P.C_BONE)
	_room_code_row.visible = false
	Factory.clear_children(_players_box)
	_retry_button.visible = false
	_ready_button.visible = false
	_cancel_button.text = "取消匹配"
	visible = true


func update_matchmaking(payload: Dictionary) -> void:
	if mode != "matchmaking":
		return
	_counting = true
	_retry_button.visible = false
	_status_label.add_theme_color_override("font_color", P.C_BONE)
	var queue_size := int(payload.get("queue_size", 0))
	if queue_size > 0:
		_meta_label.text = _meta_label.text.get_slice("\n当前队列", 0) + "\n当前队列人数：%d" % queue_size


func show_room_connecting(action_text: String, hero_name: String, deck_name: String, server_url: String) -> void:
	mode = "room"
	room_code = ""
	local_ready = false
	_counting = false
	_title_label.text = "开房间对战"
	_meta_label.text = "英雄：%s  |  卡组：%s\n服务器：%s" % [hero_name, deck_name, server_url]
	_status_label.text = action_text
	_status_label.add_theme_color_override("font_color", P.C_BONE)
	_room_code_row.visible = false
	Factory.clear_children(_players_box)
	_retry_button.visible = false
	_ready_button.visible = false
	_cancel_button.text = "返回"
	visible = true


func update_room(payload: Dictionary) -> void:
	mode = "room"
	_counting = false
	_retry_button.visible = false
	room_code = str(payload.get("room_code", room_code))
	_title_label.text = "联机房间"
	_room_code_row.visible = not room_code.is_empty()
	_room_code_label.text = "房间号：%s" % room_code
	_copy_button.text = "复制房间号"
	_status_label.add_theme_color_override("font_color", P.C_BONE)

	var players: Array = payload.get("players", [])
	Factory.clear_children(_players_box)
	for seat in 2:
		var slot_panel := Factory.menu_panel()
		slot_panel.custom_minimum_size = Vector2(0, 56)
		_players_box.add_child(slot_panel)
		var row := HBoxContainer.new()
		row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		row.offset_left = 14
		row.offset_right = -14
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		slot_panel.add_child(row)
		if seat < players.size() and players[seat] is Dictionary:
			var info: Dictionary = players[seat]
			var role := "房主" if seat == int(payload.get("host_seat", 0)) else "成员"
			var p_name := str(info.get("player_name", "玩家 %d" % (seat + 1)))
			var hero_name := str(info.get("hero_name", info.get("hero_id", "")))
			var is_ready := bool(info.get("ready", false))
			var left := Factory.cjk_label("[%s] %s · %s" % [role, p_name, hero_name], P.CJK_12, P.C_BONE)
			left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(left)
			var badge := Factory.cjk_label("已准备" if is_ready else "未准备", P.CJK_12, P.C_ATTACK_READY if is_ready else P.C_MENU_SUBTLE)
			row.add_child(badge)
		else:
			var empty_label := Factory.cjk_label("等待对手加入房间...", P.CJK_12, P.C_MENU_SUBTLE)
			empty_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(empty_label)

	var waiting_for_peer := players.size() < 2
	_status_label.text = "将房间号发给好友即可加入" if waiting_for_peer else "双方已就位，点击准备开始对局"
	_ready_button.visible = true
	_ready_button.text = "取消准备" if local_ready else "准备对战"
	_cancel_button.text = "离开房间"
	visible = true


func show_error(message: String) -> void:
	_counting = false
	_status_label.text = message
	_status_label.add_theme_color_override("font_color", P.C_MENU_DANGER)
	_retry_button.visible = true
	_ready_button.visible = false
	_cancel_button.text = "返回"
	visible = true


func close() -> void:
	_counting = false
	visible = false


func _on_copy_room_code() -> void:
	if room_code.is_empty():
		return
	DisplayServer.clipboard_set(room_code)
	_copy_button.text = "已复制"


func _on_ready_pressed() -> void:
	local_ready = not local_ready
	_ready_button.text = "取消准备" if local_ready else "准备对战"
	room_ready_toggled.emit(local_ready)


func _on_cancel_pressed() -> void:
	if mode == "room":
		leave_room_requested.emit()
	else:
		cancel_matchmaking_requested.emit()
	close()
