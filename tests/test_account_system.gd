class_name YXAccountSystemTests
extends RefCounted
## 账号系统回归测试：
## - 账号仅支持英文字母和数字；
## - 全服账号与昵称均唯一（不同玩家不可重名），同一玩家的账号与昵称允许相同；
## - 首次注册需填账号/密码/昵称，此后登录仅需账号和密码；密码哈希存储。

const Assert = preload("res://tests/assert.gd")
const AccountService = preload("res://scripts/services/account_service.gd")

const TEST_ACCOUNTS_PATH := "user://test_accounts_suite.json"


func run() -> int:
	var a := Assert.new()
	_cleanup()

	var svc := AccountService.load_from_path(TEST_ACCOUNTS_PATH)
	a.check(not svc.has_any_account(), "首次启动无已注册账号")

	var empty_user: Dictionary = svc.register("", "pass123", "旅人")
	a.check(not bool(empty_user.get("ok", false)), "注册拒绝空账号")

	var cn_user: Dictionary = svc.register("玩家01", "pass123", "旅人")
	a.check(not bool(cn_user.get("ok", false)), "账号拒绝中文字符")

	var sym_user: Dictionary = svc.register("user_01!", "pass123", "旅人")
	a.check(not bool(sym_user.get("ok", false)), "账号拒绝符号字符")

	var empty_pass: Dictionary = svc.register("user01", "", "旅人")
	a.check(not bool(empty_pass.get("ok", false)), "注册拒绝空密码")

	var empty_nick: Dictionary = svc.register("user01", "pass123", "")
	a.check(not bool(empty_nick.get("ok", false)), "注册拒绝空昵称")

	# 同一玩家的账号和昵称允许相同
	var same_self: Dictionary = svc.register("Player01", "secret123", "Player01")
	a.check(bool(same_self.get("ok", false)), "同一玩家的账号与昵称可以相同")
	a.check(svc.is_logged_in(), "注册后自动进入已登录状态")
	a.equal(svc.current_nickname(), "Player01", "注册后保留游戏昵称")

	# 不同玩家不可重复使用已有账号或已有昵称
	var dup_user: Dictionary = svc.register("player01", "other", "另一个昵称")
	a.check(not bool(dup_user.get("ok", false)), "全服不允许重复账号（不区分大小写）")

	var dup_nick: Dictionary = svc.register("Player02", "other", "player01")
	a.check(not bool(dup_nick.get("ok", false)), "全服不允许不同玩家使用相同昵称")

	var second_ok: Dictionary = svc.register("Player02", "pass456", "星河旅人")
	a.check(bool(second_ok.get("ok", false)), "不同账号且不同昵称可正常注册")

	var raw_json := FileAccess.get_file_as_string(TEST_ACCOUNTS_PATH)
	a.check(not ("secret123" in raw_json), "本地存档不保存明文密码")

	# 模拟重启游戏后再次加载：只需账号和密码即可登录
	var reopened := AccountService.load_from_path(TEST_ACCOUNTS_PATH)
	a.check(reopened.has_any_account(), "重启后检测到已有账号（不再要求填写昵称）")
	a.equal(reopened.last_username, "Player02", "重启后记住上次登录账号")

	var wrong_pass: Dictionary = reopened.login("Player01", "wrong")
	a.check(not bool(wrong_pass.get("ok", false)), "错误密码拒绝登录")

	var missing_user: Dictionary = reopened.login("nobody99", "secret123")
	a.check(not bool(missing_user.get("ok", false)), "未注册账号拒绝直接登录")

	var login_ok: Dictionary = reopened.login("Player01", "secret123", true)
	a.check(bool(login_ok.get("ok", false)), "此后仅凭账号和密码即可登录成功")
	a.equal(reopened.current_nickname(), "Player01", "账密登录后正确还原游戏昵称")

	var auto_reopened := AccountService.load_from_path(TEST_ACCOUNTS_PATH)
	var auto_res: Dictionary = auto_reopened.try_auto_login()
	a.check(bool(auto_res.get("ok", false)), "勾选记住密码后重启支持自动登录")
	a.equal(auto_reopened.current_nickname(), "Player01", "自动登录还原正确昵称")

	auto_reopened.logout(true)
	a.check(not auto_reopened.is_logged_in(), "退出登录后清除当前登录状态")
	var after_logout := AccountService.load_from_path(TEST_ACCOUNTS_PATH)
	a.check(not bool(after_logout.try_auto_login().get("ok", false)), "切换账号退出后不再自动登录")

	_cleanup()
	return a.finish()


func _cleanup() -> void:
	var abs_path := ProjectSettings.globalize_path(TEST_ACCOUNTS_PATH)
	if FileAccess.file_exists(TEST_ACCOUNTS_PATH):
		DirAccess.remove_absolute(abs_path)
