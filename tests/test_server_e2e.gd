extends SceneTree
## 联机服务端端到端测试：连接本地运行的 server/server_main.gd，验证心跳、账号、开房间、对局结算与匹配。

const Assert = preload("res://tests/assert.gd")

var _port: int = 18765
var _a := Assert.new()


func _initialize() -> void:
	for arg in OS.get_cmdline_args() + OS.get_cmdline_user_args():
		if arg.begins_with("--port="):
			_port = int(arg.trim_prefix("--port="))
	call_deferred("_run")


func _run() -> void:
	var url := "ws://127.0.0.1:%d/ws" % _port
	var c1 := WebSocketPeer.new()
	var c2 := WebSocketPeer.new()
	_a.check(c1.connect_to_url(url) == OK, "客户端1发起连接成功")
	_a.check(c2.connect_to_url(url) == OK, "客户端2发起连接成功")

	_a.check(await _wait_open([c1, c2], 4.0), "双客户端成功建立 WebSocket 连接")

	# 1. 心跳
	_send(c1, "ping", {"ts": 123})
	var pong := await _wait_msg(c1, "pong", 3.0)
	_a.check(not pong.is_empty(), "服务端响应心跳 pong")

	# 2. 全服账号注册与唯一性校验
	_send(c1, "auth_register", {"username": "Alpha01", "password": "pw1", "nickname": "Alpha01"})
	var auth1 := await _wait_msg(c1, "auth_ok", 3.0)
	_a.equal(str(auth1.get("nickname", "")), "Alpha01", "同人同账号同昵称注册成功")

	_send(c2, "auth_register", {"username": "Beta02", "password": "pw2", "nickname": "alpha01"})
	var dup_err := await _wait_msg(c2, "error", 3.0)
	_a.check(not dup_err.is_empty(), "不同玩家重名被服务端拒绝")

	_send(c2, "auth_register", {"username": "Beta02", "password": "pw2", "nickname": "星河旅人"})
	var auth2 := await _wait_msg(c2, "auth_ok", 3.0)
	_a.equal(str(auth2.get("nickname", "")), "星河旅人", "客户端2注册独立昵称成功")

	# 3. 开房间流程：创建 -> 加入 -> 双方准备 -> 自动开局
	_send(c1, "room_create", {"hero_id": "hero_huangquan", "deck_id": "deck_huangquan", "player_name": "Alpha01"})
	var created := await _wait_msg(c1, "room_created", 3.0)
	var room_code := str(created.get("room_code", ""))
	_a.check(room_code.length() == 6, "创建房间返回 6 位房间号")

	_send(c2, "room_join", {"room_code": room_code, "hero_id": "hero_xiaoyan", "deck_id": "deck_xiaoyan", "player_name": "星河旅人"})
	var joined1 := await _wait_msg(c1, "room_updated", 3.0)
	var joined2 := await _wait_msg(c2, "room_updated", 3.0)
	_a.check((joined1.get("players", []) as Array).size() == 2 and (joined2.get("players", []) as Array).size() == 2, "加入房间后双方均收到 2 人房间状态")

	_send(c1, "room_ready", {"room_code": room_code, "ready": true})
	_send(c2, "room_ready", {"room_code": room_code, "ready": true})
	var start1 := await _wait_msg(c1, "match_started", 4.0)
	var start2 := await _wait_msg(c2, "match_started", 4.0)
	_a.check(not start1.is_empty() and not start2.is_empty(), "双方准备后服务器自动开局")
	var match_id := str(start1.get("match_id", ""))
	var seat1 := int(start1.get("local_seat", -1))
	var seat2 := int(start2.get("local_seat", -1))
	_a.check(seat1 == 0 and seat2 == 1, "双方分配互异座位 0 与 1")

	# 4. 调度与回合推进（验证服务端自动跳过热座交接遮罩）
	var view1: Dictionary = start1.get("view", {})
	var first_seat := int(view1.get("active_index", 0))
	var first_client := c1 if first_seat == 0 else c2
	var second_client := c2 if first_seat == 0 else c1

	_send(first_client, "match_command", {"match_id": match_id, "command": {"type": "mulligan", "instance_ids": []}})
	await _wait_msg(first_client, "state_changed", 3.0)
	var m1 := await _wait_msg(second_client, "state_changed", 3.0)
	_a.check(not bool(m1.get("view", {}).get("handoff_pending", true)), "先手调度后联机无热座遮罩")

	_send(second_client, "match_command", {"match_id": match_id, "command": {"type": "mulligan", "instance_ids": []}})
	var m2 := await _wait_msg(first_client, "state_changed", 3.0)
	await _wait_msg(second_client, "state_changed", 3.0)
	_a.equal(str(m2.get("view", {}).get("phase", "")), "main", "双方调度完成后进入主体阶段")

	_send(first_client, "match_command", {"match_id": match_id, "command": {"type": "end_turn"}})
	await _wait_msg(first_client, "state_changed", 3.0)
	var turn_sw := await _wait_msg(second_client, "state_changed", 3.0)
	_a.equal(int(turn_sw.get("view", {}).get("active_index", -1)), 1 - first_seat, "结束回合后自动切换至对方回合")

	_send(second_client, "match_command", {"match_id": match_id, "command": {"type": "surrender"}})
	var over1 := await _wait_msg(first_client, "state_changed", 3.0)
	var over2 := await _wait_msg(second_client, "state_changed", 3.0)
	_a.check(bool(over1.get("view", {}).get("game_over", false)) and bool(over2.get("view", {}).get("game_over", false)), "投降后双方收到对局结束状态")

	# 5. 匹配队列流程
	_send(c1, "matchmaking_join", {"hero_id": "hero_huangquan", "deck_id": "deck_huangquan", "player_name": "Alpha01"})
	var q1 := await _wait_msg(c1, "matchmaking_queued", 3.0)
	_a.equal(int(q1.get("queue_size", 0)), 1, "单人入队返回当前队列人数 1")

	_send(c2, "matchmaking_join", {"hero_id": "hero_xiaoyan", "deck_id": "deck_xiaoyan", "player_name": "星河旅人"})
	var mm1 := await _wait_msg(c1, "match_started", 4.0)
	var mm2 := await _wait_msg(c2, "match_started", 4.0)
	_a.check(not mm1.is_empty() and not mm2.is_empty(), "第二人入队后立即匹配成功并开局")

	c1.close()
	c2.close()
	quit(_a.finish())


func _send(ws: WebSocketPeer, msg_type: String, payload: Dictionary) -> void:
	ws.send_text(JSON.stringify({"type": msg_type, "payload": payload}))


func _wait_open(peers: Array, timeout_sec: float) -> bool:
	var deadline := Time.get_ticks_msec() + int(timeout_sec * 1000.0)
	while Time.get_ticks_msec() < deadline:
		var all_open := true
		for p in peers:
			p.poll()
			if p.get_ready_state() != WebSocketPeer.STATE_OPEN:
				all_open = false
		if all_open:
			return true
		await process_frame
	return false


func _wait_msg(ws: WebSocketPeer, expected_type: String, timeout_sec: float) -> Dictionary:
	var deadline := Time.get_ticks_msec() + int(timeout_sec * 1000.0)
	while Time.get_ticks_msec() < deadline:
		ws.poll()
		while ws.get_available_packet_count() > 0:
			var raw := ws.get_packet().get_string_from_utf8()
			var parsed: Variant = JSON.parse_string(raw)
			if parsed is Dictionary and str(parsed.get("type", "")) == expected_type:
				var payload: Variant = parsed.get("payload", {})
				return payload if payload is Dictionary else {}
		await process_frame
	return {}
