extends Control
## 热更新弹窗：展示服务器新版本信息、下载进度条与错误重试。

signal download_requested
signal skip_requested

const Factory = preload("res://scripts/ui/ui_factory.gd")
const P = preload("res://scripts/ui/px_theme.gd")

var _title_label: Label = null
var _version_label: Label = null
var _notes_label: Label = null
var _status_label: Label = null
var _bar_fill: ColorRect = null
var _update_btn: Button = null
var _skip_btn: Button = null


func _ready() -> void:
	name = "UpdateOverlay"
	z_index = 480
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var shade := Factory.color_rect(Color(0.02, 0.02, 0.02, 0.86))
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(shade)

	var panel := Factory.menu_panel()
	panel.name = "UpdatePanel"
	Factory.set_anchors(panel, 0.27, 0.24, 0.73, 0.76)
	add_child(panel)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for edge in ["left", "top", "right", "bottom"]:
		margin.add_theme_constant_override("margin_" + edge, 26)
	panel.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	margin.add_child(vbox)

	_title_label = Factory.cjk_label("发现新版本", P.CJK_36, P.C_MENU_GOLD)
	vbox.add_child(_title_label)

	_version_label = Factory.cjk_label("", P.CJK_12, P.C_BONE)
	vbox.add_child(_version_label)

	_notes_label = Factory.cjk_label("", P.CJK_12, P.C_MENU_SUBTLE)
	_notes_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_notes_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(_notes_label)

	var bar_bg := Factory.color_rect(Color(P.C_MENU_LINE, 0.45))
	bar_bg.custom_minimum_size = Vector2(0, 12)
	vbox.add_child(bar_bg)
	_bar_fill = Factory.color_rect(P.C_MENU_GOLD)
	Factory.set_anchors(_bar_fill, 0.0, 0.0, 0.0, 1.0)
	bar_bg.add_child(_bar_fill)

	_status_label = Factory.cjk_label("", P.CJK_12, P.C_BONE)
	vbox.add_child(_status_label)

	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 12)
	actions.alignment = BoxContainer.ALIGNMENT_END
	vbox.add_child(actions)

	_skip_btn = Factory.menu_button("稍后更新", Vector2(128, 42))
	_skip_btn.name = "SkipUpdateButton"
	_skip_btn.pressed.connect(func():
		visible = false
		skip_requested.emit())
	actions.add_child(_skip_btn)

	_update_btn = Factory.menu_button("立即更新", Vector2(148, 42))
	_update_btn.name = "StartUpdateButton"
	Factory.set_menu_selected(_update_btn, true)
	_update_btn.pressed.connect(func():
		_update_btn.disabled = true
		_status_label.text = "正在下载热更新补丁..."
		download_requested.emit())
	actions.add_child(_update_btn)

	visible = false


func show_update(current_ver: String, info: Dictionary) -> void:
	var new_ver := str(info.get("version", ""))
	var size_kb := int(info.get("size", 0)) / 1024.0
	var size_text := ("%.2f MB" % (size_kb / 1024.0)) if size_kb >= 1024.0 else ("%.0f KB" % maxf(1.0, size_kb))
	_version_label.text = "当前版本：v%s  →  服务器版本：v%s（%s）" % [current_ver, new_ver, size_text]
	var notes := str(info.get("notes", "")).strip_edges()
	_notes_label.text = ("更新内容：\n" + notes) if not notes.is_empty() else "服务器有新版本补丁，更新后可保持与联机服务端同步。"
	_status_label.text = "点击「立即更新」自动下载并应用补丁"
	_status_label.add_theme_color_override("font_color", P.C_BONE)
	Factory.set_anchors(_bar_fill, 0.0, 0.0, 0.0, 1.0)
	_update_btn.disabled = false
	_update_btn.text = "立即更新"
	visible = true


func set_progress(received: int, total: int) -> void:
	var ratio := clampf(float(received) / float(maxi(1, total)), 0.0, 1.0)
	Factory.set_anchors(_bar_fill, 0.0, 0.0, ratio, 1.0)
	_status_label.text = "正在下载补丁... %d%%（%d / %d KB）" % [int(ratio * 100.0), received / 1024, maxi(1, total / 1024)]


func show_error(reason: String) -> void:
	_status_label.text = reason
	_status_label.add_theme_color_override("font_color", P.C_MENU_DANGER)
	_update_btn.disabled = false
	_update_btn.text = "重试更新"
