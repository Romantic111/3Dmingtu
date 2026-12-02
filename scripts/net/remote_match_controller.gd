class_name YXRemoteMatchController
extends YXMatchController
## 联机对局客户端门面：继承 YXMatchController 保持完全一致的静态类型与门面接口，
## 使 BattleScreen 无需直接区分本地权威引擎与远端权威服务器。

var match_id: String = ""
var local_seat: int = 0

var _client: Node = null
var _view: Dictionary = {}
var _log_entries: Array = []


func _init(client: Node, p_match_id: String, p_local_seat: int, initial_view: Dictionary) -> void:
	super(null)
	_client = client
	match_id = p_match_id
	local_seat = p_local_seat
	_view = initial_view.duplicate(true)
	started = true
	if _client != null:
		_client.state_changed.connect(_on_server_state_changed)
		_client.command_rejected.connect(_on_command_rejected)


func detach() -> void:
	if _client != null:
		if _client.state_changed.is_connected(_on_server_state_changed):
			_client.state_changed.disconnect(_on_server_state_changed)
		if _client.command_rejected.is_connected(_on_command_rejected):
			_client.command_rejected.disconnect(_on_command_rejected)
	_subscribers.clear()


func subscribe(listener: Callable) -> void:
	if listener.is_valid() and not _subscribers.has(listener):
		_subscribers.append(listener)


func unsubscribe(listener: Callable) -> void:
	_subscribers.erase(listener)


func get_view(_viewer: int = -1) -> Dictionary:
	return _view.duplicate(true)


func get_active_view() -> Dictionary:
	return _view.duplicate(true)


func get_log_entries() -> Array:
	return _log_entries.duplicate(true)


func issue_command(command: Dictionary) -> Dictionary:
	if _client == null or not _client.is_server_connected():
		last_error = "与服务器连接已断开"
		return {"ok": false, "reason": last_error}
	var cmd := command.duplicate(true)
	cmd["player"] = local_seat
	var cmd_type := str(cmd.get("type", ""))
	if cmd_type != "surrender":
		var pending: Dictionary = _view.get("pending_interaction", {})
		var active := int(_view.get("active_index", -1))
		var pending_owner := int(pending.get("owner", active)) if bool(pending.get("active", false)) else active
		if pending_owner != local_seat:
			last_error = "当前不是你的操作回合"
			return {"ok": false, "reason": last_error}
	if not _client.send_match_command(match_id, cmd):
		last_error = "指令发送失败"
		return {"ok": false, "reason": last_error}
	return {"ok": true, "pending_server": true}


func get_card_targeting(instance_id: int) -> Dictionary:
	var players: Array = _view.get("players", [])
	if local_seat < 0 or local_seat >= players.size():
		return {"required": false, "targets": []}
	for card in players[local_seat].get("hand_cards", []):
		if card is Dictionary and int(card.get("instance_id", -1)) == instance_id:
			var targeting: Variant = card.get("targeting", {})
			return targeting.duplicate(true) if targeting is Dictionary else {"required": false, "targets": []}
	return {"required": false, "targets": []}


func get_hero_power_targeting(player_index: int) -> Dictionary:
	var players: Array = _view.get("players", [])
	if player_index < 0 or player_index >= players.size():
		return {"required": false, "targets": []}
	var targeting: Variant = players[player_index].get("hero_targeting", {})
	return targeting.duplicate(true) if targeting is Dictionary else {"required": false, "targets": []}


func get_legal_targets(attacker_instance: int) -> Array:
	var players: Array = _view.get("players", [])
	if local_seat < 0 or local_seat >= players.size():
		return []
	var me: Dictionary = players[local_seat]
	if attacker_instance == -2:
		return (me.get("hero_attack_targets", []) as Array).duplicate(true)
	var opponent: Dictionary = players[1 - local_seat]
	var attacker: Dictionary = {}
	for minion in me.get("battlefield", []):
		if minion is Dictionary and int(minion.get("instance_id", -1)) == attacker_instance:
			attacker = minion
			break
	if attacker.is_empty() or not bool(attacker.get("can_attack", false)):
		return []
	var keywords: Array = attacker.get("keywords", [])
	var flying := keywords.has("flying")
	var rush_only := bool(attacker.get("summoning_sick", false)) and keywords.has("rush") and not keywords.has("charge")
	var enemy_board: Array = opponent.get("battlefield", [])
	var taunts: Array = []
	var all_minions: Array = []
	for slot in enemy_board.size():
		var enemy: Variant = enemy_board[slot]
		if not enemy is Dictionary or bool(enemy.get("stealth", false)):
			continue
		var entry := {"type": "minion", "index": slot}
		all_minions.append(entry)
		if enemy.get("keywords", []).has("taunt"):
			taunts.append(entry)
	var must_hit_taunt := not taunts.is_empty() and not flying
	var targets: Array = taunts if must_hit_taunt else all_minions
	if not must_hit_taunt and not rush_only and not bool(attacker.get("hero_attack_restricted", false)):
		targets.append({"type": "hero", "index": -1})
	return targets


func get_private_choice_options(_player_index: int) -> Array:
	var interaction: Dictionary = _view.get("pending_interaction", {})
	return (interaction.get("options", []) as Array).duplicate(true)


func _on_server_state_changed(payload: Dictionary) -> void:
	if not match_id.is_empty() and str(payload.get("match_id", match_id)) != match_id:
		return
	var next_view: Variant = payload.get("view", null)
	if next_view is Dictionary:
		_view = next_view.duplicate(true)
	var new_logs: Array = payload.get("logs", [])
	for entry in new_logs:
		if entry is Dictionary:
			_log_entries.append(entry)
	var event_payload := {
		"command": str(payload.get("command", "")),
		"actor": int(payload.get("actor", local_seat)),
		"logs": new_logs,
		"view": _view.duplicate(true),
	}
	for listener in _subscribers:
		if listener.is_valid():
			listener.call("state_changed", event_payload)


func _on_command_rejected(reason: String) -> void:
	last_error = reason
	for listener in _subscribers:
		if listener.is_valid():
			listener.call("command_rejected", {"reason": reason, "view": _view.duplicate(true)})
