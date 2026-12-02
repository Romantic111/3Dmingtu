extends Control
## 账号登录与首次注册界面：
## - 首次登录（尚无已注册账号）默认进入注册模式：输入账号、密码、游戏昵称（账号与昵称不可相同）。
## - 此后登录默认进入账密模式：仅需输入账号和密码。

signal login_succeeded(account: Dictionary)

const Factory = preload("res://scripts/ui/ui_factory.gd")
const P = preload("res://scripts/ui/px_theme.gd")

var _account_service: RefCounted = null
var _register_mode: bool = true

var _title_label: Label = null
var _subtitle_label: Label = null
var _username_input: LineEdit = null
var _password_input: LineEdit = null
var _nickname_row: VBoxContainer = null
var _nickname_input: LineEdit = null
var _remember_check: CheckBox = null
var _error_label: Label = null
var _submit_button: Button = null
var _switch_button: Button = null


func _ready() -> void:
	name = "LoginOverlay"
	z_index = 460
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var shade := Factory.color_rect(Color(0.03, 0.02, 0.02, 0.84))
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(shade)

	var panel := Factory.menu_panel()
	panel.name = "LoginPanel"
	Factory.set_anchors(panel, 0.28, 0.16, 0.72, 0.84)
	add_child(panel)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for edge in ["left", "top", "right", "bottom"]:
		margin.add_theme_constant_override("margin_" + edge, 28)
	panel.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	margin.add_child(vbox)

	_title_label = Factory.cjk_label("账号登录", P.CJK_36, P.C_MENU_GOLD)
	_title_label.name = "LoginTitle"
	vbox.add_child(_title_label)

	_subtitle_label = Factory.cjk_label("", P.CJK_12, P.C_MENU_SUBTLE)
	_subtitle_label.name = "LoginSubtitle"
	_subtitle_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_subtitle_label)

	var user_box := VBoxContainer.new()
	user_box.add_theme_constant_override("separation", 4)
	vbox.add_child(user_box)
	user_box.add_child(Factory.cjk_label("账号（仅支持英文字母和数字）", P.CJK_12, P.C_MENU_GOLD))
	_username_input = _make_input("LoginUsernameInput", "请输入英文/数字账号", false)
	user_box.add_child(_username_input)

	var pass_box := VBoxContainer.new()
	pass_box.add_theme_constant_override("separation", 4)
	vbox.add_child(pass_box)
	pass_box.add_child(Factory.cjk_label("密码", P.CJK_12, P.C_MENU_GOLD))
	_password_input = _make_input("LoginPasswordInput", "请输入密码", true)
	pass_box.add_child(_password_input)

	_nickname_row = VBoxContainer.new()
	_nickname_row.name = "LoginNicknameRow"
	_nickname_row.add_theme_constant_override("separation", 4)
	vbox.add_child(_nickname_row)
	_nickname_row.add_child(Factory.cjk_label("游戏昵称（全服唯一，可与本人账号相同）", P.CJK_12, P.C_MENU_GOLD))
	_nickname_input = _make_input("LoginNicknameInput", "请输入游戏昵称", false)
	_nickname_row.add_child(_nickname_input)

	_remember_check = CheckBox.new()
	_remember_check.name = "RememberLoginCheck"
	_remember_check.text = "记住账号和密码（下次自动登录）"
	_remember_check.button_pressed = true
	_remember_check.add_theme_font_override("font", load(P.FONT_CJK))
	_remember_check.add_theme_font_size_override("font_size", P.CJK_12)
	_remember_check.add_theme_color_override("font_color", P.C_BONE)
	vbox.add_child(_remember_check)

	_error_label = Factory.cjk_label("", P.CJK_12, P.C_MENU_DANGER)
	_error_label.name = "LoginErrorLabel"
	_error_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_error_label.custom_minimum_size = Vector2(0, 22)
	vbox.add_child(_error_label)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(spacer)

	_submit_button = Factory.menu_button("登录", Vector2(0, 48))
	_submit_button.name = "LoginSubmitButton"
	_submit_button.add_theme_font_size_override("font_size", P.CJK_24)
	Factory.set_menu_selected(_submit_button, true)
	_submit_button.pressed.connect(_on_submit)
	vbox.add_child(_submit_button)

	_switch_button = Factory.menu_button("", Vector2(0, 36))
	_switch_button.name = "LoginSwitchModeButton"
	_switch_button.pressed.connect(_on_switch_mode)
	vbox.add_child(_switch_button)

	_username_input.text_submitted.connect(func(_t: String): _on_submit())
	_password_input.text_submitted.connect(func(_t: String): _on_submit())
	_nickname_input.text_submitted.connect(func(_t: String): _on_submit())


func setup(account_service: RefCounted) -> void:
	_account_service = account_service
	var first_time: bool = _account_service == null or not bool(_account_service.has_any_account())
	_set_register_mode(first_time)
	if not first_time and _username_input != null:
		_username_input.text = str(_account_service.last_username)
	if _password_input != null:
		_password_input.text = str(_account_service.saved_password) if not first_time and bool(_account_service.remember_login) else ""
	if _remember_check != null:
		_remember_check.button_pressed = true if first_time else bool(_account_service.remember_login)
	if _nickname_input != null:
		_nickname_input.text = ""
	_error_label.text = ""
	visible = true


func is_register_mode() -> bool:
	return _register_mode


func _set_register_mode(enable_register: bool) -> void:
	_register_mode = enable_register
	_error_label.text = ""
	if _register_mode:
		_title_label.text = "首次登录 · 创建账号"
		_subtitle_label.text = "请设置英文/数字账号、密码与游戏昵称（全服账号与昵称均不可重复）。"
		_nickname_row.visible = true
		_submit_button.text = "注册并登录"
		_switch_button.text = "已有账号？切换到登录"
	else:
		_title_label.text = "账号登录"
		_subtitle_label.text = "输入账号与密码即可进入游戏。"
		_nickname_row.visible = false
		_submit_button.text = "登录游戏"
		_switch_button.text = "首次登录？创建新账号"


func _on_switch_mode() -> void:
	_set_register_mode(not _register_mode)


func _on_submit() -> void:
	if _account_service == null:
		return
	var remember := _remember_check.button_pressed if _remember_check != null else true
	var result: Dictionary
	if _register_mode:
		result = _account_service.register(_username_input.text, _password_input.text, _nickname_input.text, remember)
	else:
		result = _account_service.login(_username_input.text, _password_input.text, remember)
	if not bool(result.get("ok", false)):
		_error_label.text = str(result.get("reason", "操作失败"))
		return
	_error_label.text = ""
	visible = false
	login_succeeded.emit(result.get("account", {}))


func _make_input(node_name: String, placeholder: String, is_secret: bool) -> LineEdit:
	var edit := LineEdit.new()
	edit.name = node_name
	edit.placeholder_text = placeholder
	edit.secret = is_secret
	edit.custom_minimum_size = Vector2(0, 38)
	edit.add_theme_font_override("font", load(P.FONT_CJK))
	edit.add_theme_font_size_override("font_size", P.CJK_12)
	edit.add_theme_color_override("font_color", P.C_BONE)
	return edit
