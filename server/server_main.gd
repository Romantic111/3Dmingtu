extends SceneTree
## 《异学命途》权威联机服务端（Godot 4 无头模式）。
##
## 启动方式：
##   godot --headless --path . --script res://server/server_main.gd
## 可选参数（或环境变量 YIXUE_PORT / YIXUE_BIND / YIXUE_ACCOUNTS）：
##   --port=8765 --bind=0.0.0.0 --accounts=user://server_accounts.json
##
## 协议详见 docs/server_protocol.md。

const DatabaseScript = preload("res://scripts/data/card_database.gd")
const DeckConfigScript = preload("res://scripts/services/deck_config_service.gd")
const AccountServiceScript = preload("res://scripts/services/account_service.gd")
const ControllerScript = preload("res://scripts/engine/match_controller.gd")
const VersionInfoScript = preload("res://scripts/net/version_info.gd")

const LIBRARY_PATH := "res://data/card_library_v0.1.2.json"
const DECKS_PATH := "res://data/decks.json"
const ROOM_CHARS := "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
const PATCH_CHUNK_BYTES := 32768

var _port: int = 9178
var _bind_address: String = "0.0.0.0"
var _accounts_path: String = "user://server_accounts.json"
var _updates_dir: String = "res://updates"

var _db: YXCardDatabase = null
var _deck_service: YXDeckConfigService = null
var _account_service: RefCounted = null
var _tcp_server: TCPServer = null

var _next_peer_id: int = 1
var _next_match_seq: int = 1
var _rng := RandomNumberGenerator.new()

var _clients: Dictionary = {}   # peer_id -> Dictionary
var _queue: Array = []          # Array[Dictionary] {peer_id, hero_id, deck_id, cards, player_name}
var _rooms: Dictionary = {}     # room_code -> {code, host_peer_id, players: Array[Dictionary]}
var _matches: Dictionary = {}   # match_id -> {id, controller, peers: [p0, p1]}
var _transfers: Dictionary = {} # peer_id -> {file: FileAccess}


func _initialize() -> void:
	_rng.randomize()
	_parse_args()

	_db = DatabaseScript.load_from_path(LIBRARY_PATH)
	if not _db.valid:
		push_error("[SERVER] 卡库加载失败：" + ", ".join(_db.errors))
		quit(1)
		return
	_deck_service = DeckConfigScript.load_from_path(DECKS_PATH, _db)
	if not _deck_service.valid:
		push_error("[SERVER] 预组加载失败：" + ", ".join(_deck_service.errors))
		quit(1)
		return
	_account_service = AccountServiceScript.load_from_path(_accounts_path)

	_tcp_server = TCPServer.new()
	var err := _tcp_server.listen(_port, _bind_address)
	if err != OK:
		push_error("[SERVER] 监听 %s:%d 失败，错误码 %d" % [_bind_address, _port, err])
		quit(1)
		return
	print("[SERVER] 《异学命途》权威服务端已启动：ws://%s:%d/ws" % [_bind_address, _port])


func _process(_delta: float) -> bool:
	if _tcp_server == null:
		return true
	_accept_new_connections()
	_poll_clients()
	_pump_patch_transfers()
	OS.delay_msec(10)
	return false


func _parse_args() -> void:
	var env_port := OS.get_environment("YIXUE_PORT")
	if not env_port.is_empty():
		_port = int(env_port)
	var env_bind := OS.get_environment("YIXUE_BIND")
	if not env_bind.is_empty():
		_bind_address = env_bind
	var env_accounts := OS.get_environment("YIXUE_ACCOUNTS")
	if not env_accounts.is_empty():
		_accounts_path = env_accounts
	var env_updates := OS.get_environment("YIXUE_UPDATES_DIR")
	if not env_updates.is_empty():
		_updates_dir = env_updates

	for arg in OS.get_cmdline_args() + OS.get_cmdline_user_args():
		if arg.begins_with("--port="):
			_port = int(arg.trim_prefix("--port="))
		elif arg.begins_with("--bind="):
			_bind_address = arg.trim_prefix("--bind=")
		elif arg.begins_with("--accounts="):
			_accounts_path = arg.trim_prefix("--accounts=")
		elif arg.begins_with("--updates-dir="):
			_updates_dir = arg.trim_prefix("--updates-dir=")


# ---------------------------------------------------------------------------
# 连接管理
# ---------------------------------------------------------------------------

func _accept_new_connections() -> void:
	while _tcp_server.is_connection_available():
		var tcp := _tcp_server.take_connection()
		if tcp == null:
			break
		var ws := WebSocketPeer.new()
		ws.outbound_buffer_size = 4 * 1024 * 1024
		var err := ws.accept_stream(tcp)
		if err != OK:
			push_warning("[SERVER] accept_stream 失败：%d" % err)
			continue
		var peer_id := _next_peer_id
		_next_peer_id += 1
		_clients[peer_id] = {
			"id": peer_id,
			"ws": ws,
			"opened": false,
			"username": "",
			"player_name": "旅人#%d" % peer_id,
			"room_code": "",
			"match_id": "",
			"seat": -1,
		}


func _poll_clients() -> void:
	var to_remove: Array[int] = []
	for peer_id in _clients.keys():
		var client: Dictionary = _clients[peer_id]
		var ws: WebSocketPeer = client["ws"]
		ws.poll()
		var state := ws.get_ready_state()
		if state == WebSocketPeer.STATE_OPEN:
			if not bool(client["opened"]):
				client["opened"] = true
				print("[SERVER] 客户端连接：peer=%d" % peer_id)
			while ws.get_available_packet_count() > 0:
				var raw := ws.get_packet().get_string_from_utf8()
				_handle_message(client, raw)
		elif state == WebSocketPeer.STATE_CLOSED:
			to_remove.append(peer_id)
	for peer_id in to_remove:
		_handle_disconnect(peer_id)


func _handle_disconnect(peer_id: int) -> void:
	if not _clients.has(peer_id):
		return
	var client: Dictionary = _clients[peer_id]
	print("[SERVER] 客户端断开：peer=%d" % peer_id)
	_remove_from_queue(peer_id)
	_stop_transfer(peer_id)
	var room_code := str(client.get("room_code", ""))
	if not room_code.is_empty():
		_leave_room(client, room_code, "对手已断开连接")
	var match_id := str(client.get("match_id", ""))
	if not match_id.is_empty() and _matches.has(match_id):
		var match_obj: Dictionary = _matches[match_id]
		var seat := int(client.get("seat", -1))
		var controller: YXMatchController = match_obj["controller"]
		if seat in [0, 1] and not controller.state.game_over:
			var log_before := controller.log.lines.size()
			controller.issue_command({"type": "surrender", "player": seat})
			_broadcast_match_state(match_obj, "surrender", seat, log_before)
		_cleanup_match(match_id)
	_clients.erase(peer_id)


func _send(peer_id: int, msg_type: String, payload: Dictionary) -> void:
	if not _clients.has(peer_id):
		return
	var ws: WebSocketPeer = _clients[peer_id]["ws"]
	if ws.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return
	ws.send_text(JSON.stringify({"type": msg_type, "payload": payload}))


func _send_error(peer_id: int, message: String) -> void:
	_send(peer_id, "error", {"message": message})


# ---------------------------------------------------------------------------
# 消息路由
# ---------------------------------------------------------------------------

func _handle_message(client: Dictionary, raw: String) -> void:
	var parsed: Variant = JSON.parse_string(raw)
	if not parsed is Dictionary:
		_send_error(client["id"], "消息格式无效（需要 JSON 对象）")
		return
	var msg_type := str(parsed.get("type", ""))
	var payload: Dictionary = parsed.get("payload", {}) if parsed.get("payload") is Dictionary else {}
	match msg_type:
		"ping":
			_send(client["id"], "pong", {"ts": payload.get("ts", Time.get_ticks_msec())})
		"version_check":
			_on_version_check(client, payload)
		"patch_download":
			_on_patch_download(client, payload)
		"auth_register":
			_on_auth_register(client, payload)
		"auth_login":
			_on_auth_login(client, payload)
		"matchmaking_join":
			_on_matchmaking_join(client, payload)
		"matchmaking_cancel":
			_on_matchmaking_cancel(client)
		"room_create":
			_on_room_create(client, payload)
		"room_join":
			_on_room_join(client, payload)
		"room_ready":
			_on_room_ready(client, payload)
		"room_leave":
			_leave_room(client, str(payload.get("room_code", client.get("room_code", ""))), "对方已离开房间")
		"match_command":
			_on_match_command(client, payload)
		_:
			_send_error(client["id"], "未知消息类型：" + msg_type)


# ---------------------------------------------------------------------------
# 账号鉴权
# ---------------------------------------------------------------------------

func _on_auth_register(client: Dictionary, payload: Dictionary) -> void:
	var result: Dictionary = _account_service.register(
		str(payload.get("username", "")),
		str(payload.get("password", "")),
		str(payload.get("nickname", ""))
	)
	if not bool(result.get("ok", false)):
		_send_error(client["id"], str(result.get("reason", "注册失败")))
		return
	var account: Dictionary = result.get("account", {})
	client["username"] = str(account.get("username", ""))
	client["player_name"] = str(account.get("nickname", client["player_name"]))
	_send(client["id"], "auth_ok", {
		"username": client["username"],
		"nickname": client["player_name"],
	})


func _on_auth_login(client: Dictionary, payload: Dictionary) -> void:
	var result: Dictionary = _account_service.login(
		str(payload.get("username", "")),
		str(payload.get("password", ""))
	)
	if not bool(result.get("ok", false)):
		_send_error(client["id"], str(result.get("reason", "登录失败")))
		return
	var account: Dictionary = result.get("account", {})
	client["username"] = str(account.get("username", ""))
	client["player_name"] = str(account.get("nickname", client["player_name"]))
	_send(client["id"], "auth_ok", {
		"username": client["username"],
		"nickname": client["player_name"],
	})


# ---------------------------------------------------------------------------
# 匹配队列
# ---------------------------------------------------------------------------

func _on_matchmaking_join(client: Dictionary, payload: Dictionary) -> void:
	var validated := _validate_entry(client, payload)
	if not bool(validated["ok"]):
		_send_error(client["id"], str(validated["reason"]))
		return
	_remove_from_queue(client["id"])
	if not str(client.get("room_code", "")).is_empty():
		_leave_room(client, str(client["room_code"]), "对方已离开房间")
	_queue.append(validated["entry"])
	print("[SERVER] 加入匹配队列：peer=%d (%s)，当前人数=%d" % [client["id"], validated["entry"]["player_name"], _queue.size()])
	_notify_queue_sizes()
	if _queue.size() >= 2:
		var p0: Dictionary = _queue.pop_front()
		var p1: Dictionary = _queue.pop_front()
		_notify_queue_sizes()
		_start_match(p0, p1)


func _on_matchmaking_cancel(client: Dictionary) -> void:
	_remove_from_queue(client["id"])
	_send(client["id"], "matchmaking_cancelled", {})
	_notify_queue_sizes()


func _remove_from_queue(peer_id: int) -> void:
	for index in range(_queue.size() - 1, -1, -1):
		if int(_queue[index]["peer_id"]) == peer_id:
			_queue.remove_at(index)


func _notify_queue_sizes() -> void:
	for entry in _queue:
		_send(int(entry["peer_id"]), "matchmaking_queued", {"queue_size": _queue.size()})


# ---------------------------------------------------------------------------
# 开房间模式
# ---------------------------------------------------------------------------

func _on_room_create(client: Dictionary, payload: Dictionary) -> void:
	var validated := _validate_entry(client, payload)
	if not bool(validated["ok"]):
		_send_error(client["id"], str(validated["reason"]))
		return
	_remove_from_queue(client["id"])
	if not str(client.get("room_code", "")).is_empty():
		_leave_room(client, str(client["room_code"]), "房主已离开房间")

	var code := _generate_room_code()
	var entry: Dictionary = validated["entry"]
	entry["ready"] = false
	_rooms[code] = {
		"code": code,
		"host_peer_id": client["id"],
		"players": [entry],
	}
	client["room_code"] = code
	print("[SERVER] 创建房间：%s host=%d (%s)" % [code, client["id"], entry["player_name"]])
	_broadcast_room(_rooms[code], "room_created")


func _on_room_join(client: Dictionary, payload: Dictionary) -> void:
	var code := str(payload.get("room_code", "")).strip_edges().to_upper()
	if code.is_empty() or not _rooms.has(code):
		_send_error(client["id"], "房间不存在：%s" % code)
		return
	var room: Dictionary = _rooms[code]
	var players: Array = room["players"]
	for existing in players:
		if int(existing["peer_id"]) == client["id"]:
			_broadcast_room(room, "room_updated")
			return
	if players.size() >= 2:
		_send_error(client["id"], "房间已满")
		return
	var validated := _validate_entry(client, payload)
	if not bool(validated["ok"]):
		_send_error(client["id"], str(validated["reason"]))
		return
	_remove_from_queue(client["id"])
	if not str(client.get("room_code", "")).is_empty():
		_leave_room(client, str(client["room_code"]), "对方已离开房间")

	var entry: Dictionary = validated["entry"]
	entry["ready"] = false
	players.append(entry)
	client["room_code"] = code
	print("[SERVER] 加入房间：%s peer=%d (%s)" % [code, client["id"], entry["player_name"]])
	_broadcast_room(room, "room_updated")


func _on_room_ready(client: Dictionary, payload: Dictionary) -> void:
	var code := str(payload.get("room_code", client.get("room_code", ""))).strip_edges().to_upper()
	if not _rooms.has(code):
		_send_error(client["id"], "房间不存在或已关闭")
		return
	var room: Dictionary = _rooms[code]
	var players: Array = room["players"]
	var found := false
	for entry in players:
		if int(entry["peer_id"]) == client["id"]:
			entry["ready"] = bool(payload.get("ready", true))
			found = true
			break
	if not found:
		_send_error(client["id"], "你不在此房间内")
		return
	_broadcast_room(room, "room_updated")
	if players.size() == 2 and bool(players[0]["ready"]) and bool(players[1]["ready"]):
		var p0: Dictionary = players[0]
		var p1: Dictionary = players[1]
		_rooms.erase(code)
		for peer_entry in [p0, p1]:
			var pid := int(peer_entry["peer_id"])
			if _clients.has(pid):
				_clients[pid]["room_code"] = ""
		_start_match(p0, p1)


func _leave_room(client: Dictionary, raw_code: String, close_reason: String) -> void:
	var code := raw_code.strip_edges().to_upper()
	client["room_code"] = ""
	if code.is_empty() or not _rooms.has(code):
		return
	var room: Dictionary = _rooms[code]
	var players: Array = room["players"]
	for index in range(players.size() - 1, -1, -1):
		if int(players[index]["peer_id"]) == client["id"]:
			players.remove_at(index)
	if players.is_empty() or int(room["host_peer_id"]) == client["id"]:
		for remaining in players:
			var pid := int(remaining["peer_id"])
			if _clients.has(pid):
				_clients[pid]["room_code"] = ""
			_send(pid, "room_closed", {"reason": close_reason})
		_rooms.erase(code)
		print("[SERVER] 关闭房间：%s" % code)
	else:
		_broadcast_room(room, "room_updated")


func _broadcast_room(room: Dictionary, msg_type: String) -> void:
	var player_views: Array = []
	for entry in room["players"]:
		var hero := _db.get_hero(str(entry["hero_id"]))
		player_views.append({
			"player_name": str(entry["player_name"]),
			"hero_id": str(entry["hero_id"]),
			"hero_name": hero.name if hero != null else str(entry["hero_id"]),
			"ready": bool(entry.get("ready", false)),
		})
	var payload := {
		"room_code": str(room["code"]),
		"host_seat": 0,
		"status": "waiting",
		"players": player_views,
	}
	for entry in room["players"]:
		_send(int(entry["peer_id"]), msg_type, payload)


func _generate_room_code() -> String:
	for _attempt in 64:
		var code := ""
		for _i in 6:
			code += ROOM_CHARS[_rng.randi_range(0, ROOM_CHARS.length() - 1)]
		if not _rooms.has(code):
			return code
	return "RM%04d" % _rng.randi_range(1000, 9999)


# ---------------------------------------------------------------------------
# 权威对局托管
# ---------------------------------------------------------------------------

func _validate_entry(client: Dictionary, payload: Dictionary) -> Dictionary:
	var hero_id := str(payload.get("hero_id", ""))
	var hero := _db.get_hero(hero_id)
	if hero == null:
		return {"ok": false, "reason": "未知英雄：" + hero_id}
	var deck_id := str(payload.get("deck_id", ""))
	var raw_cards: Variant = payload.get("deck_cards", [])
	var cards: Array = []
	if raw_cards is Array and not raw_cards.is_empty():
		for item in raw_cards:
			cards.append(str(item))
	elif not deck_id.is_empty():
		cards = _deck_service.get_cards(deck_id)
	if cards.is_empty():
		return {"ok": false, "reason": "卡组为空或不可读取"}
	var profile := DeckConfigScript.priest_spell_profile(hero.hero_class, cards, _db)
	var priest_err := DeckConfigScript.priest_spell_error(profile)
	if not priest_err.is_empty():
		return {"ok": false, "reason": priest_err}
	var p_name := str(payload.get("player_name", client.get("player_name", "旅人"))).strip_edges()
	if not p_name.is_empty():
		client["player_name"] = p_name
	return {
		"ok": true,
		"entry": {
			"peer_id": client["id"],
			"hero_id": hero_id,
			"deck_id": deck_id,
			"cards": cards,
			"player_name": client["player_name"],
		},
	}


func _start_match(p0: Dictionary, p1: Dictionary) -> void:
	var match_id := "m_%d" % _next_match_seq
	_next_match_seq += 1
	var controller := ControllerScript.new(_db)
	var match_seed := _rng.randi()
	var ok := controller.start_match(
		[str(p0["hero_id"]), str(p1["hero_id"])],
		[p0["cards"], p1["cards"]],
		match_seed,
		-1,
		true
	)
	if not ok:
		for entry in [p0, p1]:
			_send_error(int(entry["peer_id"]), "对局启动失败：" + controller.last_error)
		return

	var peers := [int(p0["peer_id"]), int(p1["peer_id"])]
	_matches[match_id] = {
		"id": match_id,
		"controller": controller,
		"peers": peers,
	}
	for seat in 2:
		var pid: int = peers[seat]
		if _clients.has(pid):
			_clients[pid]["match_id"] = match_id
			_clients[pid]["seat"] = seat
		_send(pid, "match_started", {
			"match_id": match_id,
			"local_seat": seat,
			"view": controller.get_view(seat),
		})
	print("[SERVER] 对局开始：%s p0=%d(%s) vs p1=%d(%s)" % [
		match_id, peers[0], str(p0["player_name"]), peers[1], str(p1["player_name"])
	])


func _on_match_command(client: Dictionary, payload: Dictionary) -> void:
	var match_id := str(payload.get("match_id", client.get("match_id", "")))
	if not _matches.has(match_id):
		_send(client["id"], "command_rejected", {"reason": "对局不存在或已结束"})
		return
	var match_obj: Dictionary = _matches[match_id]
	var seat := int(client.get("seat", -1))
	if seat < 0 or seat > 1 or int(match_obj["peers"][seat]) != int(client["id"]):
		_send(client["id"], "command_rejected", {"reason": "无权操作该对局"})
		return
	var raw_cmd: Variant = payload.get("command", {})
	if not raw_cmd is Dictionary:
		_send(client["id"], "command_rejected", {"reason": "指令格式无效"})
		return

	# 防作弊：强制以连接绑定座位覆盖 player 字段。
	var cmd: Dictionary = (raw_cmd as Dictionary).duplicate(true)
	cmd["player"] = seat
	var controller: YXMatchController = match_obj["controller"]
	var log_before := controller.log.lines.size()
	var result := controller.issue_command(cmd)
	if not bool(result.get("ok", false)):
		_send(client["id"], "command_rejected", {"reason": str(result.get("reason", "指令非法"))})
		return

	# 联机无热座换手遮罩：若引擎进入 handoff_pending，服务端立即自动确认。
	if bool(controller.get_view(0).get("handoff_pending", false)):
		controller.issue_command({"type": "acknowledge_handoff"})

	_broadcast_match_state(match_obj, str(cmd.get("type", "")), seat, log_before)
	if controller.state.game_over:
		print("[SERVER] 对局结束：%s winner=%d draw=%s" % [match_id, controller.state.winner_index, str(controller.state.is_draw)])
		_cleanup_match(match_id)


func _broadcast_match_state(match_obj: Dictionary, cmd_type: String, actor: int, log_before: int) -> void:
	var controller: YXMatchController = match_obj["controller"]
	var new_logs: Array = []
	for line in controller.log.lines.slice(log_before):
		var parsed: Variant = JSON.parse_string(line)
		if parsed is Dictionary:
			new_logs.append(parsed)
	var peers: Array = match_obj["peers"]
	for seat in 2:
		_send(int(peers[seat]), "state_changed", {
			"match_id": str(match_obj["id"]),
			"command": cmd_type,
			"actor": actor,
			"logs": new_logs,
			"view": controller.get_view(seat),
		})


func _cleanup_match(match_id: String) -> void:
	if not _matches.has(match_id):
		return
	var peers: Array = _matches[match_id]["peers"]
	for pid in peers:
		if _clients.has(pid):
			_clients[pid]["match_id"] = ""
			_clients[pid]["seat"] = -1
	_matches.erase(match_id)


# ---------------------------------------------------------------------------
# 热更新版本检测与补丁分发
# ---------------------------------------------------------------------------

func _load_update_manifest() -> Dictionary:
	var manifest_path := _updates_dir.path_join("manifest.json")
	if not FileAccess.file_exists(manifest_path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(manifest_path))
	return parsed if parsed is Dictionary else {}


func _on_version_check(client: Dictionary, payload: Dictionary) -> void:
	var client_ver := str(payload.get("version", "")).strip_edges()
	var manifest := _load_update_manifest()
	if manifest.is_empty():
		_send(client["id"], "version_info", {
			"up_to_date": true,
			"version": VersionInfoScript.BASE_VERSION,
		})
		return
	var server_ver := str(manifest.get("version", VersionInfoScript.BASE_VERSION)).strip_edges()
	var pck_file := str(manifest.get("pck_file", "")).strip_edges()
	var pck_path := _updates_dir.path_join(pck_file)
	if server_ver == client_ver or pck_file.is_empty() or not FileAccess.file_exists(pck_path):
		_send(client["id"], "version_info", {
			"up_to_date": true,
			"version": server_ver,
		})
		return
	_send(client["id"], "version_info", {
		"up_to_date": false,
		"version": server_ver,
		"sha256": str(manifest.get("sha256", "")),
		"size": int(manifest.get("size", 0)),
		"notes": str(manifest.get("notes", "")),
	})


func _on_patch_download(client: Dictionary, _payload: Dictionary) -> void:
	var manifest := _load_update_manifest()
	var pck_file := str(manifest.get("pck_file", "")).strip_edges()
	var pck_path := _updates_dir.path_join(pck_file)
	if pck_file.is_empty() or not FileAccess.file_exists(pck_path):
		_send_error(client["id"], "服务器暂无可下载补丁")
		return
	_stop_transfer(client["id"])
	var file := FileAccess.open(pck_path, FileAccess.READ)
	if file == null:
		_send_error(client["id"], "无法读取服务器补丁文件")
		return
	_transfers[client["id"]] = {"file": file}
	print("[SERVER] 开始发送热更新补丁：peer=%d file=%s" % [client["id"], pck_file])


func _pump_patch_transfers() -> void:
	if _transfers.is_empty():
		return
	for peer_id in _transfers.keys():
		if not _clients.has(peer_id):
			_stop_transfer(peer_id)
			continue
		var transfer: Dictionary = _transfers[peer_id]
		var file: FileAccess = transfer["file"]
		for _i in 3:
			if file.eof_reached():
				_send(peer_id, "patch_complete", {})
				_stop_transfer(peer_id)
				break
			var chunk := file.get_buffer(PATCH_CHUNK_BYTES)
			if not chunk.is_empty():
				_send(peer_id, "patch_chunk", {"data": Marshalls.raw_to_base64(chunk)})
			if file.eof_reached():
				_send(peer_id, "patch_complete", {})
				_stop_transfer(peer_id)
				break


func _stop_transfer(peer_id: int) -> void:
	if not _transfers.has(peer_id):
		return
	var file: FileAccess = _transfers[peer_id].get("file")
	if file != null:
		file.close()
	_transfers.erase(peer_id)
