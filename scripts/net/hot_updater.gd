class_name YXHotUpdater
extends Node
## 热更新客户端：连接服务器检查版本，自动通过 WebSocket 分块下载 .pck 补丁，
## 校验 SHA-256 后挂载至 ProjectSettings.load_resource_pack。

signal check_finished(up_to_date: bool, info: Dictionary)
signal update_available(info: Dictionary)
signal download_progress(received: int, total: int)
signal update_applied(version: String)
signal update_failed(reason: String)

const VersionInfo = preload("res://scripts/net/version_info.gd")
const NetConfig = preload("res://scripts/net/network_config.gd")

const CONNECT_TIMEOUT_SEC := 3.5

var _peer: WebSocketPeer = null
var _opened: bool = false
var _elapsed: float = 0.0
var _target_version: String = ""
var _target_sha256: String = ""
var _target_size: int = 0
var _received_bytes: int = 0
var _temp_file: FileAccess = null
var _active_patch_dir: String = VersionInfo.PATCH_DIR
var _temp_path: String = "user://patches/downloading.pck"
var _busy: bool = false


func check_for_updates(server_url: String = "") -> void:
	if _busy:
		return
	var url := server_url.strip_edges()
	if url.is_empty():
		url = str(NetConfig.load_config().get("server_url", NetConfig.DEFAULT_SERVER_URL))
	_cleanup_peer()
	_peer = WebSocketPeer.new()
	_peer.inbound_buffer_size = 4 * 1024 * 1024
	_opened = false
	_elapsed = 0.0
	_busy = true
	var err := _peer.connect_to_url(url)
	if err != OK:
		_busy = false
		_cleanup_peer()
		check_finished.emit(true, {"offline": true})


func start_download() -> void:
	if _peer == null or _peer.get_ready_state() != WebSocketPeer.STATE_OPEN:
		update_failed.emit("与更新服务器的连接已断开")
		return
	_active_patch_dir = VersionInfo.PATCH_DIR
	_temp_path = _active_patch_dir.path_join("downloading.pck")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_active_patch_dir))
	_temp_file = FileAccess.open(_temp_path, FileAccess.WRITE)
	if _temp_file == null:
		_active_patch_dir = VersionInfo.fallback_patch_dir()
		_temp_path = _active_patch_dir.path_join("downloading.pck")
		DirAccess.make_dir_recursive_absolute(_active_patch_dir)
		_temp_file = FileAccess.open(_temp_path, FileAccess.WRITE)
	if _temp_file == null:
		update_failed.emit("无法创建本地补丁文件（错误码 %d）" % FileAccess.get_open_error())
		return
	_received_bytes = 0
	_send_raw("patch_download", {"version": _target_version})


func cancel() -> void:
	_busy = false
	_close_temp_file()
	_cleanup_peer()


func _process(delta: float) -> void:
	if _peer == null:
		return
	_peer.poll()
	var state := _peer.get_ready_state()

	if state == WebSocketPeer.STATE_CONNECTING:
		_elapsed += delta
		if _elapsed >= CONNECT_TIMEOUT_SEC:
			_busy = false
			_cleanup_peer()
			check_finished.emit(true, {"offline": true})
		return

	if state == WebSocketPeer.STATE_OPEN:
		if not _opened:
			_opened = true
			_send_raw("version_check", {
				"version": VersionInfo.current_version(),
				"engine_version": VersionInfo.ENGINE_VERSION,
			})
		while _peer.get_available_packet_count() > 0:
			var raw := _peer.get_packet().get_string_from_utf8()
			_handle_packet(raw)
		return

	if state == WebSocketPeer.STATE_CLOSED:
		var was_downloading := _temp_file != null
		_busy = false
		_close_temp_file()
		_cleanup_peer()
		if was_downloading:
			update_failed.emit("补丁下载中断，请重试")
		else:
			check_finished.emit(true, {"offline": true})


func _handle_packet(raw: String) -> void:
	var parsed: Variant = JSON.parse_string(raw)
	if not parsed is Dictionary:
		return
	var msg_type := str(parsed.get("type", ""))
	var payload: Dictionary = parsed.get("payload", {}) if parsed.get("payload") is Dictionary else {}
	match msg_type:
		"version_info":
			var up_to_date := bool(payload.get("up_to_date", true))
			if up_to_date:
				_busy = false
				_cleanup_peer()
				check_finished.emit(true, payload)
			else:
				_target_version = str(payload.get("version", ""))
				_target_sha256 = str(payload.get("sha256", "")).to_lower()
				_target_size = int(payload.get("size", 0))
				update_available.emit(payload)
		"patch_chunk":
			if _temp_file == null:
				return
			var b64 := str(payload.get("data", ""))
			var bytes := Marshalls.base64_to_raw(b64)
			if not bytes.is_empty():
				_temp_file.store_buffer(bytes)
				_received_bytes += bytes.size()
			download_progress.emit(_received_bytes, maxi(_target_size, _received_bytes))
		"patch_complete":
			_finalize_patch()
		"error":
			_busy = false
			_close_temp_file()
			_cleanup_peer()
			update_failed.emit(str(payload.get("message", "更新失败")))


func _finalize_patch() -> void:
	_close_temp_file()
	_busy = false
	_cleanup_peer()
	var actual_hash := VersionInfo.file_sha256(_temp_path).to_lower()
	if not _target_sha256.is_empty() and actual_hash != _target_sha256:
		update_failed.emit("补丁校验失败（SHA-256 不匹配）")
		return
	var src_abs := ProjectSettings.globalize_path(_temp_path)
	var dst_path := _active_patch_dir.path_join("active.pck")
	var dst_abs := ProjectSettings.globalize_path(dst_path)
	if FileAccess.file_exists(dst_path):
		DirAccess.remove_absolute(dst_abs)
	var err := DirAccess.rename_absolute(src_abs, dst_abs)
	if err != OK:
		update_failed.emit("保存补丁文件失败（错误码 %d）" % err)
		return
	VersionInfo.save_active_patch(_target_version, actual_hash, _active_patch_dir)
	if not ProjectSettings.load_resource_pack(dst_path, true):
		update_failed.emit("热加载补丁包失败")
		return
	update_applied.emit(_target_version)


func _send_raw(msg_type: String, payload: Dictionary) -> void:
	if _peer == null or _peer.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return
	_peer.send_text(JSON.stringify({"type": msg_type, "payload": payload}))


func _close_temp_file() -> void:
	if _temp_file != null:
		_temp_file.close()
		_temp_file = null


func _cleanup_peer() -> void:
	if _peer != null:
		_peer.close(1000, "done")
		_peer = null
