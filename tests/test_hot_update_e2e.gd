extends SceneTree
## 热更新端到端测试：验证版本检测、WebSocket 分块下载、SHA-256 校验与热加载。

const Assert = preload("res://tests/assert.gd")
const HotUpdaterScript = preload("res://scripts/net/hot_updater.gd")
const VersionInfo = preload("res://scripts/net/version_info.gd")

var _port: int = 18766
var _a := Assert.new()
var _done: bool = false
var _available_info: Dictionary = {}
var _applied_version: String = ""
var _failed_reason: String = ""
var _progress_events: int = 0


func _initialize() -> void:
	for arg in OS.get_cmdline_args() + OS.get_cmdline_user_args():
		if arg.begins_with("--port="):
			_port = int(arg.trim_prefix("--port="))
	call_deferred("_run")


func _run() -> void:
	_cleanup_local_patch()
	var updater: Node = HotUpdaterScript.new()
	root.add_child(updater)
	updater.update_available.connect(func(info: Dictionary):
		_available_info = info
		updater.start_download())
	updater.download_progress.connect(func(_r: int, _t: int):
		_progress_events += 1)
	updater.update_applied.connect(func(ver: String):
		_applied_version = ver
		_done = true)
	updater.update_failed.connect(func(reason: String):
		_failed_reason = reason
		_done = true)
	updater.check_finished.connect(func(_ok: bool, _info: Dictionary):
		_done = true)

	var url := "ws://127.0.0.1:%d/ws" % _port
	updater.check_for_updates(url)
	var deadline := Time.get_ticks_msec() + 10000
	while not _done and Time.get_ticks_msec() < deadline:
		await process_frame

	_a.check(not _available_info.is_empty(), "检测到服务器新版本")
	_a.equal(str(_available_info.get("version", "")), "0.1.4", "服务器版本号为 0.1.4")
	_a.check(_progress_events > 0, "分块下载产生进度回调")
	_a.equal(_failed_reason, "", "热更新过程无错误")
	_a.equal(_applied_version, "0.1.4", "补丁校验并通过 load_resource_pack 生效")
	_a.equal(VersionInfo.current_version(), "0.1.4", "本地记录版本已更新为 0.1.4")

	# 再次检查版本，应直接返回 up_to_date = true
	var up_to_date := [false]
	var second_done := [false]
	var updater2: Node = HotUpdaterScript.new()
	root.add_child(updater2)
	updater2.check_finished.connect(func(ok: bool, _info: Dictionary):
		up_to_date[0] = ok
		second_done[0] = true)
	updater2.check_for_updates(url)
	deadline = Time.get_ticks_msec() + 5000
	while not second_done[0] and Time.get_ticks_msec() < deadline:
		await process_frame
	_a.check(up_to_date[0], "更新后再次检测返回已是最新版本")

	_cleanup_local_patch()
	quit(_a.finish())


func _cleanup_local_patch() -> void:
	for p in [VersionInfo.ACTIVE_PCK_PATH, VersionInfo.STATE_PATH, "user://patches/downloading.pck"]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
