class_name YXAccountService
extends RefCounted
## 本地账号系统服务：支持首次注册（账号/密码/昵称，账号与昵称不可相同）及后续账密登录。
## 密码使用随机盐 + SHA-256 哈希存储，不保存明文密码。

const DEFAULT_PATH := "user://accounts.json"

var storage_path: String = DEFAULT_PATH
var accounts: Dictionary = {} # username -> {username, nickname, salt, password_hash, created_at}
var last_username: String = ""
var remember_login: bool = true
var saved_password: String = ""
var current_account: Dictionary = {} # {username, nickname}


static func load_from_path(path: String = DEFAULT_PATH) -> RefCounted:
	var service := new()
	service.storage_path = path if not path.strip_edges().is_empty() else DEFAULT_PATH
	service._load()
	return service


func has_any_account() -> bool:
	return not accounts.is_empty()


func is_logged_in() -> bool:
	return not current_account.is_empty()


func current_nickname() -> String:
	return str(current_account.get("nickname", ""))


func current_username() -> String:
	return str(current_account.get("username", ""))


func logout(clear_auto_login: bool = false) -> void:
	current_account.clear()
	if clear_auto_login:
		remember_login = false
		saved_password = ""
		_save()


func try_auto_login() -> Dictionary:
	if not remember_login or last_username.is_empty() or saved_password.is_empty():
		return {"ok": false, "reason": "未开启自动登录"}
	return login(last_username, saved_password, true)


func register(raw_username: String, raw_password: String, raw_nickname: String, remember: bool = true) -> Dictionary:
	var username := raw_username.strip_edges()
	var password := raw_password
	var nickname := raw_nickname.strip_edges()

	if username.is_empty():
		return {"ok": false, "reason": "请输入账号"}
	if not is_valid_username(username):
		return {"ok": false, "reason": "账号仅支持英文字母和数字"}
	if password.is_empty():
		return {"ok": false, "reason": "请输入密码"}
	if nickname.is_empty():
		return {"ok": false, "reason": "请输入游戏昵称"}
	if _username_exists(username):
		return {"ok": false, "reason": "该账号已被注册，请更换账号或直接登录"}
	if _nickname_exists(nickname):
		return {"ok": false, "reason": "该游戏昵称已被占用，请更换昵称"}

	var salt := _generate_salt()
	var record := {
		"username": username,
		"nickname": nickname,
		"salt": salt,
		"password_hash": _hash_password(salt, password),
		"created_at": Time.get_datetime_string_from_system(),
	}
	var prev_last := last_username
	var prev_remember := remember_login
	var prev_saved := saved_password
	accounts[username] = record
	last_username = username
	remember_login = remember
	saved_password = password if remember else ""
	current_account = {"username": username, "nickname": nickname}
	if not _save():
		accounts.erase(username)
		last_username = prev_last
		remember_login = prev_remember
		saved_password = prev_saved
		current_account.clear()
		return {"ok": false, "reason": "账号数据保存失败（错误码 %d，路径 %s）" % [FileAccess.get_open_error(), ProjectSettings.globalize_path(storage_path)]}
	return {"ok": true, "account": current_account.duplicate(true)}


static func is_valid_username(username: String) -> bool:
	if username.is_empty():
		return false
	for index in username.length():
		var code := username.unicode_at(index)
		var is_digit := code >= 48 and code <= 57
		var is_upper := code >= 65 and code <= 90
		var is_lower := code >= 97 and code <= 122
		if not (is_digit or is_upper or is_lower):
			return false
	return true


func _username_exists(username: String) -> bool:
	var target := username.to_lower()
	for existing in accounts.keys():
		if str(existing).to_lower() == target:
			return true
	return false


func _nickname_exists(nickname: String) -> bool:
	var target := nickname.to_lower()
	for record in accounts.values():
		if record is Dictionary and str(record.get("nickname", "")).to_lower() == target:
			return true
	return false


func login(raw_username: String, raw_password: String, remember: bool = true) -> Dictionary:
	var username := raw_username.strip_edges()
	var password := raw_password

	if username.is_empty():
		return {"ok": false, "reason": "请输入账号"}
	if password.is_empty():
		return {"ok": false, "reason": "请输入密码"}
	var matched_key := _find_username_key(username)
	if matched_key.is_empty():
		return {"ok": false, "reason": "账号不存在，首次登录请先注册"}

	var record: Dictionary = accounts[matched_key]
	var salt := str(record.get("salt", ""))
	var expected := str(record.get("password_hash", ""))
	if _hash_password(salt, password) != expected:
		return {"ok": false, "reason": "密码错误"}

	last_username = matched_key
	remember_login = remember
	saved_password = password if remember else ""
	current_account = {
		"username": matched_key,
		"nickname": str(record.get("nickname", "")),
	}
	_save()
	return {"ok": true, "account": current_account.duplicate(true)}


func _find_username_key(username: String) -> String:
	if accounts.has(username):
		return username
	var target := username.to_lower()
	for existing in accounts.keys():
		if str(existing).to_lower() == target:
			return str(existing)
	return ""


func _hash_password(salt: String, password: String) -> String:
	return ("%s:%s:yixue_mingtu_v1" % [salt, password]).sha256_text()


func _generate_salt() -> String:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var parts: Array[String] = []
	for _i in 4:
		parts.append("%08x" % rng.randi())
	return "".join(parts)


func _fallback_path() -> String:
	return OS.get_executable_path().get_base_dir().path_join("yixue_data").path_join("accounts.json")


func _load() -> void:
	accounts.clear()
	last_username = ""
	remember_login = true
	saved_password = ""
	var read_path := storage_path
	if not FileAccess.file_exists(read_path):
		var fb := _fallback_path()
		if storage_path == DEFAULT_PATH and FileAccess.file_exists(fb):
			read_path = fb
			storage_path = fb
		else:
			return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(read_path))
	if not parsed is Dictionary:
		return
	last_username = str(parsed.get("last_username", ""))
	remember_login = bool(parsed.get("remember_login", false))
	var encoded := str(parsed.get("remember_token", ""))
	if remember_login and not encoded.is_empty():
		saved_password = _decode_token(encoded)
	var raw_accounts: Variant = parsed.get("accounts", {})
	if raw_accounts is Dictionary:
		for key in raw_accounts.keys():
			if raw_accounts[key] is Dictionary:
				accounts[str(key)] = (raw_accounts[key] as Dictionary).duplicate(true)


func _save() -> bool:
	if storage_path.strip_edges().is_empty():
		storage_path = DEFAULT_PATH
	var payload := {
		"version": "1.1",
		"last_username": last_username,
		"remember_login": remember_login,
		"remember_token": _encode_token(saved_password) if remember_login and not saved_password.is_empty() else "",
		"accounts": accounts,
	}
	var json_text := JSON.stringify(payload, "\t")
	if _write_text(storage_path, json_text):
		return true
	if storage_path == DEFAULT_PATH:
		var fb := _fallback_path()
		if _write_text(fb, json_text):
			storage_path = fb
			return true
	return false


func _write_text(path: String, text: String) -> bool:
	var abs_path := ProjectSettings.globalize_path(path)
	var dir_path := abs_path.get_base_dir()
	if not dir_path.is_empty():
		DirAccess.make_dir_recursive_absolute(dir_path)
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		file = FileAccess.open(abs_path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(text)
	file.close()
	return true


func _encode_token(plain: String) -> String:
	var bytes := plain.to_utf8_buffer()
	var key := "YXMT_LOCAL_KEY_2026".to_utf8_buffer()
	for i in bytes.size():
		bytes[i] = bytes[i] ^ key[i % key.size()]
	return Marshalls.raw_to_base64(bytes)


func _decode_token(token: String) -> String:
	var bytes := Marshalls.base64_to_raw(token)
	var key := "YXMT_LOCAL_KEY_2026".to_utf8_buffer()
	for i in bytes.size():
		bytes[i] = bytes[i] ^ key[i % key.size()]
	return bytes.get_string_from_utf8()
