class_name YXVersionInfo
extends RefCounted
## 客户端基础版本号与热更新状态路径定义。

const BASE_VERSION := "0.1.3"
const ENGINE_VERSION := "4.7.2"
const PATCH_DIR := "user://patches"
const ACTIVE_PCK_PATH := "user://patches/active.pck"
const STATE_PATH := "user://patches/state.json"


static func current_version() -> String:
	if not FileAccess.file_exists(STATE_PATH) or not FileAccess.file_exists(ACTIVE_PCK_PATH):
		return BASE_VERSION
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(STATE_PATH))
	if parsed is Dictionary:
		var ver := str(parsed.get("version", "")).strip_edges()
		if not ver.is_empty():
			return ver
	return BASE_VERSION


static func save_active_patch(version: String, sha256: String) -> bool:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(PATCH_DIR))
	var file := FileAccess.open(STATE_PATH, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify({
		"version": version,
		"sha256": sha256,
		"applied_at": Time.get_datetime_string_from_system(),
	}, "\t"))
	file.close()
	return true


static func load_installed_patch() -> bool:
	if not FileAccess.file_exists(ACTIVE_PCK_PATH):
		return false
	return ProjectSettings.load_resource_pack(ACTIVE_PCK_PATH, true)


static func file_sha256(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	var ctx := HashingContext.new()
	if ctx.start(HashingContext.HASH_SHA256) != OK:
		return ""
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return ""
	while not file.eof_reached():
		var chunk := file.get_buffer(65536)
		if not chunk.is_empty():
			ctx.update(chunk)
	file.close()
	return ctx.finish().hex_encode()
