class_name YXNetworkConfig
extends RefCounted
## 联机网络配置：保存/读取服务器 WebSocket 地址与玩家昵称。

const CONFIG_PATH := "user://network_config.json"
const DEFAULT_SERVER_URL := "ws://8.137.193.142:9178/ws"
const PROTOCOL_VERSION := "1.0"
const HEARTBEAT_INTERVAL_SECONDS := 15.0
const CONNECT_TIMEOUT_SECONDS := 6.0


static func _fallback_path() -> String:
	return OS.get_executable_path().get_base_dir().path_join("yixue_data").path_join("network_config.json")


static func load_config() -> Dictionary:
	var fallback := {
		"server_url": DEFAULT_SERVER_URL,
		"player_name": "旅人",
	}
	var read_path := CONFIG_PATH
	if not FileAccess.file_exists(read_path):
		var fb := _fallback_path()
		if FileAccess.file_exists(fb):
			read_path = fb
		else:
			return fallback
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(read_path))
	if not parsed is Dictionary:
		return fallback
	var url := str(parsed.get("server_url", DEFAULT_SERVER_URL)).strip_edges()
	var name_text := str(parsed.get("player_name", "旅人")).strip_edges()
	return {
		"server_url": url if not url.is_empty() else DEFAULT_SERVER_URL,
		"player_name": name_text if not name_text.is_empty() else "旅人",
	}


static func save_config(server_url: String, player_name: String = "旅人") -> void:
	var clean_url := server_url.strip_edges()
	if clean_url.is_empty():
		clean_url = DEFAULT_SERVER_URL
	var clean_name := player_name.strip_edges()
	if clean_name.is_empty():
		clean_name = "旅人"
	var text := JSON.stringify({
		"server_url": clean_url,
		"player_name": clean_name,
	}, "\t")
	var dir_path := ProjectSettings.globalize_path(CONFIG_PATH).get_base_dir()
	if not dir_path.is_empty():
		DirAccess.make_dir_recursive_absolute(dir_path)
	var file := FileAccess.open(CONFIG_PATH, FileAccess.WRITE)
	if file == null:
		var fb := _fallback_path()
		DirAccess.make_dir_recursive_absolute(fb.get_base_dir())
		file = FileAccess.open(fb, FileAccess.WRITE)
	if file == null:
		return
	file.store_string(text)
	file.close()
