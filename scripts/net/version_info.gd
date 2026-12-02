class_name YXVersionInfo
extends RefCounted
## 客户端基础版本号与热更新状态路径定义（user:// 不可写时自动兜底至 exe 同级 yixue_data/patches）。

const BASE_VERSION := "1.00"
const ENGINE_VERSION := "4.7.2"
const PATCH_DIR := "user://patches"
const ACTIVE_PCK_PATH := "user://patches/active.pck"
const STATE_PATH := "user://patches/state.json"


static func fallback_patch_dir() -> String:
	return OS.get_executable_path().get_base_dir().path_join("yixue_data").path_join("patches")


static func resolve_patch_dir() -> String:
	if FileAccess.file_exists(STATE_PATH) and FileAccess.file_exists(ACTIVE_PCK_PATH):
		return PATCH_DIR
	var fb := fallback_patch_dir()
	if FileAccess.file_exists(fb.path_join("state.json")) and FileAccess.file_exists(fb.path_join("active.pck")):
		return fb
	return PATCH_DIR


static func active_pck_path() -> String:
	return resolve_patch_dir().path_join("active.pck")


static func state_path() -> String:
	return resolve_patch_dir().path_join("state.json")


static func current_version() -> String:
	var sp := state_path()
	var pp := active_pck_path()
	if not FileAccess.file_exists(sp) or not FileAccess.file_exists(pp):
		return BASE_VERSION
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(sp))
	if parsed is Dictionary:
		var ver := str(parsed.get("version", "")).strip_edges()
		if not ver.is_empty():
			return ver
	return BASE_VERSION


static func save_active_patch(version: String, sha256: String, target_dir: String = PATCH_DIR) -> bool:
	var abs_dir := ProjectSettings.globalize_path(target_dir)
	DirAccess.make_dir_recursive_absolute(abs_dir)
	var sp := target_dir.path_join("state.json")
	var file := FileAccess.open(sp, FileAccess.WRITE)
	if file == null:
		file = FileAccess.open(abs_dir.path_join("state.json"), FileAccess.WRITE)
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
	var pp := active_pck_path()
	if not FileAccess.file_exists(pp):
		return false
	return ProjectSettings.load_resource_pack(pp, true)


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
