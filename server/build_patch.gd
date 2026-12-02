extends SceneTree
## 热更新补丁打包脚本：使用 Godot 内置 PCKPacker 生成轻量 .pck 补丁包与 manifest.json。
##
## 用法：
##   godot --headless --path . --script res://server/build_patch.gd -- --version=0.1.4 --notes="平衡性调整"
## 可选参数：
##   --include-assets   一并打包 assets/（默认只打包 data/ scripts/ scenes/，体积仅 ~1MB）
##   --out-dir=res://updates

const VersionInfo = preload("res://scripts/net/version_info.gd")

var _version: String = ""
var _notes: String = ""
var _out_dir: String = "res://updates"
var _include_assets: bool = false


func _initialize() -> void:
	for arg in OS.get_cmdline_args() + OS.get_cmdline_user_args():
		if arg.begins_with("--version="):
			_version = arg.trim_prefix("--version=").strip_edges()
		elif arg.begins_with("--notes="):
			_notes = arg.trim_prefix("--notes=").strip_edges()
		elif arg.begins_with("--out-dir="):
			_out_dir = arg.trim_prefix("--out-dir=").strip_edges()
		elif arg == "--include-assets":
			_include_assets = true

	if _version.is_empty():
		push_error("[PATCH] 缺少 --version=<版本号>")
		quit(1)
		return

	var out_abs := ProjectSettings.globalize_path(_out_dir)
	DirAccess.make_dir_recursive_absolute(out_abs)
	var pck_name := "patch_%s.pck" % _version
	var pck_path := _out_dir.path_join(pck_name)
	var pck_abs := ProjectSettings.globalize_path(pck_path)

	var packer := PCKPacker.new()
	var err := packer.pck_start(pck_abs)
	if err != OK:
		push_error("[PATCH] pck_start 失败：%d" % err)
		quit(1)
		return

	var roots := ["res://data", "res://scripts", "res://scenes"]
	if _include_assets:
		roots.append("res://assets")

	var file_count := 0
	for root_dir in roots:
		file_count += _pack_dir(packer, root_dir)

	err = packer.flush(true)
	if err != OK:
		push_error("[PATCH] flush 失败：%d" % err)
		quit(1)
		return

	var sha256 := VersionInfo.file_sha256(pck_path)
	var f := FileAccess.open(pck_path, FileAccess.READ)
	var size := f.get_length() if f != null else 0
	if f != null:
		f.close()

	var manifest := {
		"version": _version,
		"pck_file": pck_name,
		"sha256": sha256,
		"size": size,
		"notes": _notes,
		"min_engine_version": VersionInfo.ENGINE_VERSION,
		"published_at": Time.get_datetime_string_from_system(),
	}
	var mf := FileAccess.open(_out_dir.path_join("manifest.json"), FileAccess.WRITE)
	if mf == null:
		push_error("[PATCH] 写入 manifest.json 失败")
		quit(1)
		return
	mf.store_string(JSON.stringify(manifest, "\t"))
	mf.close()

	print("[PATCH] 打包完成：version=%s files=%d size=%d bytes sha256=%s" % [_version, file_count, size, sha256])
	quit(0)


func _pack_dir(packer: PCKPacker, dir_path: String) -> int:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return 0
	var count := 0
	dir.list_dir_begin()
	var entry := dir.get_next()
	while not entry.is_empty():
		if not entry.begins_with("."):
			var full := dir_path.path_join(entry)
			if dir.current_is_dir():
				count += _pack_dir(packer, full)
			elif not entry.ends_with(".uid") and not entry.ends_with(".import"):
				if packer.add_file(full, full) == OK:
					count += 1
		entry = dir.get_next()
	dir.list_dir_end()
	return count
