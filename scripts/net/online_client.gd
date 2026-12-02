class_name YXOnlineClient
extends Node
## WebSocket 联机客户端：负责连接服务器、匹配队列、房间管理与对局指令收发。
## 协议详见 docs/server_protocol.md。

signal connected
signal disconnected(reason: String)
signal matchmaking_updated(payload: Dictionary)
signal matchmaking_cancelled
signal room_updated(payload: Dictionary)
signal room_closed(reason: String)
signal match_started(payload: Dictionary)
signal state_changed(payload: Dictionary)
signal command_rejected(reason: String)
signal error_received(message: String)

const NetConfig = preload("res://scripts/net/network_config.gd")

var server_url: String = NetConfig.DEFAULT_SERVER_URL
var player_name: String = "旅人"

var _peer: WebSocketPeer = null
var _state: int = WebSocketPeer.STATE_CLOSED
var _pending_messages: Array[Dictionary] = []
var _connect_elapsed: float = 0.0
var _heartbeat_elapsed: float = 0.0
var _was_connected: bool = false


func connect_to_server(url: String = "") -> void:
	var target := url.strip_edges()
	if not target.is_empty():
		server_url = target
	if _peer != null and (_state == WebSocketPeer.STATE_OPEN or _state == WebSocketPeer.STATE_CONNECTING):
		if _state == WebSocketPeer.STATE_OPEN:
			connected.emit()
		return
	_peer = WebSocketPeer.new()
	_was_connected = false
	_connect_elapsed = 0.0
	_heartbeat_elapsed = 0.0
	var err := _peer.connect_to_url(server_url)
	if err != OK:
		_peer = null
		_state = WebSocketPeer.STATE_CLOSED
		error_received.emit("无法发起连接（%s）：错误码 %d" % [server_url, err])
		return
	_state = WebSocketPeer.STATE_CONNECTING


func disconnect_from_server(reason: String = "主动断开") -> void:
	_pending_messages.clear()
	if _peer != null:
		_peer.close(1000, reason)
		_peer = null
	var had_connection := _was_connected or _state != WebSocketPeer.STATE_CLOSED
	_state = WebSocketPeer.STATE_CLOSED
	_was_connected = false
	if had_connection:
		disconnected.emit(reason)


func is_server_connected() -> bool:
	return _peer != null and _state == WebSocketPeer.STATE_OPEN


func join_matchmaking(hero_id: String, deck_id: String, deck_cards: Array) -> void:
	_send_or_queue("matchmaking_join", {
		"protocol": NetConfig.PROTOCOL_VERSION,
		"player_name": player_name,
		"hero_id": hero_id,
		"deck_id": deck_id,
		"deck_cards": deck_cards,
	})


func cancel_matchmaking() -> void:
	if is_server_connected():
		_send_raw("matchmaking_cancel", {})
	else:
		_pending_messages.clear()
		matchmaking_cancelled.emit()


func create_room(hero_id: String, deck_id: String, deck_cards: Array) -> void:
	_send_or_queue("room_create", {
		"protocol": NetConfig.PROTOCOL_VERSION,
		"player_name": player_name,
		"hero_id": hero_id,
		"deck_id": deck_id,
		"deck_cards": deck_cards,
	})


func join_room(room_code: String, hero_id: String, deck_id: String, deck_cards: Array) -> void:
	_send_or_queue("room_join", {
		"protocol": NetConfig.PROTOCOL_VERSION,
		"player_name": player_name,
		"room_code": room_code.strip_edges().to_upper(),
		"hero_id": hero_id,
		"deck_id": deck_id,
		"deck_cards": deck_cards,
	})


func set_room_ready(room_code: String, ready: bool, hero_id: String, deck_id: String, deck_cards: Array) -> void:
	_send_or_queue("room_ready", {
		"room_code": room_code,
		"ready": ready,
		"hero_id": hero_id,
		"deck_id": deck_id,
		"deck_cards": deck_cards,
	})


func leave_room(room_code: String) -> void:
	if is_server_connected():
		_send_raw("room_leave", {"room_code": room_code})
	else:
		_pending_messages.clear()


func send_match_command(match_id: String, command: Dictionary) -> bool:
	if not is_server_connected():
		command_rejected.emit("尚未连接服务器")
		return false
	return _send_raw("match_command", {
		"match_id": match_id,
		"command": command,
	})


func _process(delta: float) -> void:
	if _peer == null:
		return
	_peer.poll()
	var next_state := _peer.get_ready_state()

	if next_state == WebSocketPeer.STATE_CONNECTING:
		_connect_elapsed += delta
		if _connect_elapsed >= NetConfig.CONNECT_TIMEOUT_SECONDS:
			_peer.close(1000, "连接超时")
			_peer = null
			_state = WebSocketPeer.STATE_CLOSED
			_pending_messages.clear()
			error_received.emit("连接服务器超时（%s），请确认服务端已启动" % server_url)
		return

	if next_state == WebSocketPeer.STATE_OPEN:
		if not _was_connected:
			_was_connected = true
			_state = WebSocketPeer.STATE_OPEN
			connected.emit()
			_flush_pending()
		_heartbeat_elapsed += delta
		if _heartbeat_elapsed >= NetConfig.HEARTBEAT_INTERVAL_SECONDS:
			_heartbeat_elapsed = 0.0
			_send_raw("ping", {"ts": Time.get_ticks_msec()})
		while _peer.get_available_packet_count() > 0:
			var raw := _peer.get_packet().get_string_from_utf8()
			_handle_packet(raw)
		return

	if next_state == WebSocketPeer.STATE_CLOSED:
		var code := _peer.get_close_code()
		var reason := _peer.get_close_reason()
		_peer = null
		_state = WebSocketPeer.STATE_CLOSED
		_pending_messages.clear()
		if not _was_connected:
			error_received.emit("无法连接服务器（%s），请确认服务端已启动" % server_url)
		else:
			_was_connected = false
			var text := reason if not reason.is_empty() else ("连接已断开（代码 %d）" % code)
			disconnected.emit(text)


func _send_or_queue(msg_type: String, payload: Dictionary) -> void:
	if is_server_connected():
		_send_raw(msg_type, payload)
		return
	_pending_messages.append({"type": msg_type, "payload": payload})
	if _peer == null or _state == WebSocketPeer.STATE_CLOSED:
		connect_to_server(server_url)


func _flush_pending() -> void:
	var queued := _pending_messages.duplicate()
	_pending_messages.clear()
	for msg in queued:
		_send_raw(str(msg["type"]), msg["payload"])


func _send_raw(msg_type: String, payload: Dictionary) -> bool:
	if _peer == null or _peer.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return false
	var envelope := {"type": msg_type, "payload": payload}
	return _peer.send_text(JSON.stringify(envelope)) == OK


func _handle_packet(raw: String) -> void:
	var parsed: Variant = JSON.parse_string(raw)
	if not parsed is Dictionary:
		return
	var msg_type := str(parsed.get("type", ""))
	var payload: Dictionary = parsed.get("payload", {}) if parsed.get("payload") is Dictionary else {}
	match msg_type:
		"pong":
			pass
		"matchmaking_queued":
			matchmaking_updated.emit(payload)
		"matchmaking_cancelled":
			matchmaking_cancelled.emit()
		"room_created", "room_updated":
			room_updated.emit(payload)
		"room_closed":
			room_closed.emit(str(payload.get("reason", "房间已关闭")))
		"match_started":
			match_started.emit(payload)
		"state_changed":
			state_changed.emit(payload)
		"command_rejected":
			command_rejected.emit(str(payload.get("reason", "操作被服务器拒绝")))
		"error":
			error_received.emit(str(payload.get("message", "服务器返回未知错误")))
