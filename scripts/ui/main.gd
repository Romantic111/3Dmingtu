extends Control
## 主场景控制器（阶段三）：开局界面 → 热座对战 → 结算的完整界面状态机。
## 职责：装配数据层 / 卡组配置 / MatchController，管理界面切换。
## 本文件是唯一持有 MatchController 的 UI 节点；对战界面仅通过门面接口交互。

const DatabaseScript = preload("res://scripts/data/card_database.gd")
const DeckConfigScript = preload("res://scripts/services/deck_config_service.gd")
const AccountServiceScript = preload("res://scripts/services/account_service.gd")
const MatchHistoryServiceScript = preload("res://scripts/services/match_history_service.gd")
const ControllerScript = preload("res://scripts/engine/match_controller.gd")
const OnlineClientScript = preload("res://scripts/net/online_client.gd")
const RemoteControllerScript = preload("res://scripts/net/remote_match_controller.gd")
const NetConfigScript = preload("res://scripts/net/network_config.gd")
const VersionInfoScript = preload("res://scripts/net/version_info.gd")
const HotUpdaterScript = preload("res://scripts/net/hot_updater.gd")
const OnlineLobbyScript = preload("res://scripts/ui/components/online_lobby_overlay.gd")
const LoginOverlayScript = preload("res://scripts/ui/components/login_overlay.gd")
const UpdateOverlayScript = preload("res://scripts/ui/components/update_overlay.gd")
const MatchHistoryScreenScript = preload("res://scripts/ui/components/match_history_screen.gd")
const StartScreenScene = preload("res://scenes/start_screen.tscn")
const BattleScreenScene = preload("res://scenes/battle_screen.tscn")
const DeckEditorScene = preload("res://scenes/deck_editor.tscn")
const Factory = preload("res://scripts/ui/ui_factory.gd")
const P = preload("res://scripts/ui/px_theme.gd")
const A = preload("res://scripts/ui/asset_registry.gd")
const Audio = preload("res://scripts/ui/ui_audio.gd")

const LIBRARY_PATH := "res://data/card_library_v0.1.2.json"
const DECKS_PATH := "res://data/decks.json"
const USER_DECKS_PATH := "user://user_decks.json"
const LEGACY_USER_DECKS_PATH := "res://data/user_decks.json"

var user_decks_path: String = USER_DECKS_PATH
var accounts_path: String = AccountServiceScript.DEFAULT_PATH
var history_path: String = MatchHistoryServiceScript.DEFAULT_PATH
var auto_check_updates: bool = true
var ai_action_delay: float = -1.0
var _db: YXCardDatabase = null
var _deck_service: YXDeckConfigService = null
var _user_deck_service: YXDeckConfigService = null
var _account_service: RefCounted = null
var _history_service: RefCounted = null
var _controller: YXMatchController = null
var _online_client: Node = null
var _hot_updater: Node = null
var _online_lobby: Control = null
var _login_overlay: Control = null
var _update_overlay: Control = null
var _pending_online: Dictionary = {}
var _current_match_mode: String = "local"
var _start_screen: Control = null
var _battle_screen: Control = null
var _deck_editor: Control = null
var _history_screen: Control = null
var _error_label: Label = null
var _seed: int = 20250101
var _audio: Node = null


func _ready() -> void:
	VersionInfoScript.load_installed_patch()
	_db = DatabaseScript.load_from_path(LIBRARY_PATH)
	if not _db.valid:
		_show_error("数据层加载失败：" + ", ".join(_db.errors))
		return
	_deck_service = DeckConfigScript.load_from_path(DECKS_PATH, _db)
	if not _deck_service.valid:
		_show_error("卡组配置加载失败：" + ", ".join(_deck_service.errors))
		return
	_load_user_decks()
	_audio = Audio.new()
	add_child(_audio)
	_online_client = OnlineClientScript.new()
	_online_client.name = "OnlineClient"
	add_child(_online_client)
	_online_client.matchmaking_updated.connect(_on_matchmaking_updated)
	_online_client.matchmaking_cancelled.connect(_on_matchmaking_cancelled)
	_online_client.room_updated.connect(_on_room_updated)
	_online_client.room_closed.connect(_on_room_closed)
	_online_client.match_started.connect(_on_online_match_started)
	_online_client.error_received.connect(_on_online_error)
	_online_client.disconnected.connect(_on_online_disconnected)
	_online_lobby = OnlineLobbyScript.new()
	add_child(_online_lobby)
	_online_lobby.cancel_matchmaking_requested.connect(_on_cancel_matchmaking)
	_online_lobby.retry_requested.connect(_on_retry_online)
	_online_lobby.room_ready_toggled.connect(_on_room_ready_toggled)
	_online_lobby.leave_room_requested.connect(_on_leave_room)
	_account_service = AccountServiceScript.load_from_path(accounts_path)
	_history_service = MatchHistoryServiceScript.load_from_path(history_path)
	_login_overlay = LoginOverlayScript.new()
	add_child(_login_overlay)
	_login_overlay.login_succeeded.connect(_on_login_succeeded)
	_hot_updater = HotUpdaterScript.new()
	_hot_updater.name = "HotUpdater"
	add_child(_hot_updater)
	_hot_updater.update_available.connect(_on_update_available)
	_hot_updater.download_progress.connect(_on_update_progress)
	_hot_updater.update_applied.connect(_on_update_applied)
	_hot_updater.update_failed.connect(_on_update_failed)
	_update_overlay = UpdateOverlayScript.new()
	add_child(_update_overlay)
	_update_overlay.download_requested.connect(func(): _hot_updater.start_download())
	_update_overlay.skip_requested.connect(func(): _hot_updater.cancel())
	if not OS.has_feature("mobile"):
		Input.set_custom_mouse_cursor(A.texture(A.CURSOR), Input.CURSOR_ARROW, Vector2(1, 1))
	_show_start_screen()
	var auto_login: Dictionary = _account_service.try_auto_login()
	if bool(auto_login.get("ok", false)):
		_login_overlay.visible = false
		_on_login_succeeded(auto_login.get("account", {}))
	else:
		_login_overlay.setup(_account_service)
	move_child(_login_overlay, get_child_count() - 1)
	move_child(_update_overlay, get_child_count() - 1)
	if auto_check_updates and DisplayServer.get_name() != "headless":
		_hot_updater.check_for_updates()


func _exit_tree() -> void:
	if not OS.has_feature("mobile"):
		Input.set_custom_mouse_cursor(null)


func _load_user_decks() -> void:
	_user_deck_service = null
	_ensure_user_decks_file()
	if not FileAccess.file_exists(user_decks_path):
		return
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(user_decks_path))
	if not (parsed is Dictionary and parsed.get("decks") is Array):
		_show_error("自组卡组格式错误，原存档已保留")
		return
	if parsed["decks"].is_empty():
		return
	var service := DeckConfigScript.load_from_path(user_decks_path, _db)
	if not service.decks.is_empty():
		_user_deck_service = service
	if not service.valid:
		_show_error("部分自组卡组不可用于对战：" + "；".join(service.errors))


func _ensure_user_decks_file() -> void:
	## 自组卡组必须写在 user://（导出后 res:// 只读），首次启动顺带迁移旧的 res:// 存档。
	if FileAccess.file_exists(user_decks_path):
		return
	var payload := {"version": "1.0", "source_baseline": "v0.1.2", "decks": []}
	if FileAccess.file_exists(LEGACY_USER_DECKS_PATH):
		var legacy_text := FileAccess.get_file_as_string(LEGACY_USER_DECKS_PATH)
		var legacy = JSON.parse_string(legacy_text)
		if legacy is Dictionary and legacy.get("decks") is Array and not legacy["decks"].is_empty():
			payload = legacy
	var file := FileAccess.open(user_decks_path, FileAccess.WRITE)
	if file == null:
		_show_error("自组卡组存档不可写：" + user_decks_path)
		return
	file.store_string(JSON.stringify(payload, "\t"))
	file.close()


func _show_error(message: String) -> void:
	if _error_label == null:
		_error_label = Factory.label(message, P.CJK_12, P.C_BLOOD)
		_error_label.position = Vector2(40, 40)
		add_child(_error_label)
	else:
		_error_label.text = message


func _clear_screens() -> void:
	if _start_screen != null and is_instance_valid(_start_screen):
		_start_screen.queue_free()
		_start_screen = null
	if _battle_screen != null and is_instance_valid(_battle_screen):
		_battle_screen.queue_free()
		_battle_screen = null
	if _deck_editor != null and is_instance_valid(_deck_editor):
		_deck_editor.queue_free()
		_deck_editor = null
	if _history_screen != null and is_instance_valid(_history_screen):
		_history_screen.queue_free()
		_history_screen = null


func _show_start_screen() -> void:
	_clear_screens()
	if _audio != null:
		_audio.clear_controller()
	if _controller != null and _controller.has_method("detach"):
		_controller.detach()
	_controller = null
	if _online_lobby != null:
		_online_lobby.close()
	_start_screen = StartScreenScene.instantiate()
	Factory.set_anchors(_start_screen, 0, 0, 1, 1)
	add_child(_start_screen)
	_start_screen.setup(_db, _deck_service, _user_deck_service)
	_start_screen.start_requested.connect(_on_start_requested)
	_start_screen.matchmaking_requested.connect(_on_matchmaking_requested)
	_start_screen.room_create_requested.connect(_on_room_create_requested)
	_start_screen.room_join_requested.connect(_on_room_join_requested)
	_start_screen.ai_start_requested.connect(_on_ai_start_requested)
	_start_screen.editor_requested.connect(_show_deck_editor)
	_start_screen.history_requested.connect(_show_match_history)
	_start_screen.switch_account_requested.connect(_on_switch_account_requested)
	if _account_service != null and _account_service.is_logged_in():
		_start_screen.set_account(_account_service.current_account)
	if _online_lobby != null:
		move_child(_online_lobby, get_child_count() - 1)
	if _login_overlay != null:
		move_child(_login_overlay, get_child_count() - 1)
	if _update_overlay != null:
		move_child(_update_overlay, get_child_count() - 1)


func _on_update_available(info: Dictionary) -> void:
	if _update_overlay != null:
		_update_overlay.show_update(VersionInfoScript.current_version(), info)
		move_child(_update_overlay, get_child_count() - 1)


func _on_update_progress(received: int, total: int) -> void:
	if _update_overlay != null:
		_update_overlay.set_progress(received, total)


func _on_update_applied(_version: String) -> void:
	if is_inside_tree():
		get_tree().reload_current_scene()


func _on_update_failed(reason: String) -> void:
	if _update_overlay != null and _update_overlay.visible:
		_update_overlay.show_error(reason)


func _on_login_succeeded(account: Dictionary) -> void:
	var nickname := str(account.get("nickname", "")).strip_edges()
	if _online_client != null and not nickname.is_empty():
		_online_client.player_name = nickname
		NetConfigScript.save_config(_online_client.server_url, nickname)
	if _start_screen != null and is_instance_valid(_start_screen):
		_start_screen.set_account(account)


func _on_switch_account_requested() -> void:
	if _account_service != null:
		_account_service.logout(true)
	if _start_screen != null and is_instance_valid(_start_screen):
		_start_screen.set_account({})
	if _login_overlay != null:
		_login_overlay.setup(_account_service)
		move_child(_login_overlay, get_child_count() - 1)


func _show_match_history() -> void:
	_clear_screens()
	_history_screen = MatchHistoryScreenScript.new()
	Factory.set_anchors(_history_screen, 0, 0, 1, 1)
	add_child(_history_screen)
	var uname: String = _account_service.current_username() if _account_service != null else ""
	var nick: String = _account_service.current_nickname() if _account_service != null else ""
	_history_screen.setup(_history_service, uname, nick)
	_history_screen.return_requested.connect(_show_start_screen)


func _on_match_finished(summary: Dictionary) -> void:
	if _history_service == null:
		return
	var entry := summary.duplicate(true)
	entry["mode"] = _current_match_mode
	var uname: String = _account_service.current_username() if _account_service != null else ""
	_history_service.record_match(uname, entry)


func _show_deck_editor() -> void:
	if _start_screen != null:
		_start_screen.hide()
	_deck_editor = DeckEditorScene.instantiate()
	Factory.set_anchors(_deck_editor, 0, 0, 1, 1)
	add_child(_deck_editor)
	_deck_editor.setup(_db, user_decks_path, _deck_service)
	_deck_editor.return_requested.connect(_on_deck_editor_closed)


func _on_deck_editor_closed() -> void:
	_load_user_decks()
	if _deck_editor != null:
		_deck_editor.hide()
		_deck_editor.queue_free()
		_deck_editor = null
	if _start_screen != null:
		_start_screen.update_user_decks(_user_deck_service)
		_start_screen.show()
	else:
		_show_start_screen()


func _on_matchmaking_requested(hero_id: String, deck_id: String, server_url: String) -> void:
	var cards := _read_deck_cards(deck_id)
	if cards.is_empty():
		_show_error("所选卡组无法读取")
		return
	_pending_online = {
		"action": "matchmaking",
		"hero_id": hero_id,
		"deck_id": deck_id,
		"cards": cards,
		"server_url": server_url,
	}
	var hero := _db.get_hero(hero_id)
	var hero_name := hero.name if hero != null else hero_id
	_online_lobby.show_matchmaking(hero_name, _deck_display_name(deck_id), server_url)
	_online_client.server_url = server_url
	_online_client.join_matchmaking(hero_id, deck_id, cards)


func _on_room_create_requested(hero_id: String, deck_id: String, server_url: String) -> void:
	var cards := _read_deck_cards(deck_id)
	if cards.is_empty():
		_show_error("所选卡组无法读取")
		return
	_pending_online = {
		"action": "room_create",
		"hero_id": hero_id,
		"deck_id": deck_id,
		"cards": cards,
		"server_url": server_url,
	}
	var hero := _db.get_hero(hero_id)
	var hero_name := hero.name if hero != null else hero_id
	_online_lobby.show_room_connecting("正在连接服务器并创建房间...", hero_name, _deck_display_name(deck_id), server_url)
	_online_client.server_url = server_url
	_online_client.create_room(hero_id, deck_id, cards)


func _on_room_join_requested(hero_id: String, deck_id: String, room_code: String, server_url: String) -> void:
	var cards := _read_deck_cards(deck_id)
	if cards.is_empty():
		_show_error("所选卡组无法读取")
		return
	_pending_online = {
		"action": "room_join",
		"hero_id": hero_id,
		"deck_id": deck_id,
		"room_code": room_code,
		"cards": cards,
		"server_url": server_url,
	}
	var hero := _db.get_hero(hero_id)
	var hero_name := hero.name if hero != null else hero_id
	_online_lobby.show_room_connecting("正在加入房间 %s ..." % room_code, hero_name, _deck_display_name(deck_id), server_url)
	_online_client.server_url = server_url
	_online_client.join_room(room_code, hero_id, deck_id, cards)


func _on_cancel_matchmaking() -> void:
	_online_client.cancel_matchmaking()
	_online_client.disconnect_from_server("取消匹配")


func _on_leave_room() -> void:
	if _online_lobby != null and not _online_lobby.room_code.is_empty():
		_online_client.leave_room(_online_lobby.room_code)
	_online_client.disconnect_from_server("离开房间")


func _on_room_ready_toggled(ready: bool) -> void:
	if _online_lobby == null or _online_lobby.room_code.is_empty():
		return
	_online_client.set_room_ready(
		_online_lobby.room_code,
		ready,
		str(_pending_online.get("hero_id", "")),
		str(_pending_online.get("deck_id", "")),
		_pending_online.get("cards", [])
	)


func _on_retry_online() -> void:
	var action := str(_pending_online.get("action", ""))
	var hero_id := str(_pending_online.get("hero_id", ""))
	var deck_id := str(_pending_online.get("deck_id", ""))
	var server_url := str(_pending_online.get("server_url", ""))
	if action == "matchmaking":
		_on_matchmaking_requested(hero_id, deck_id, server_url)
	elif action == "room_create":
		_on_room_create_requested(hero_id, deck_id, server_url)
	elif action == "room_join":
		_on_room_join_requested(hero_id, deck_id, str(_pending_online.get("room_code", "")), server_url)


func _on_matchmaking_updated(payload: Dictionary) -> void:
	if _online_lobby != null:
		_online_lobby.update_matchmaking(payload)


func _on_matchmaking_cancelled() -> void:
	if _online_lobby != null:
		_online_lobby.close()


func _on_room_updated(payload: Dictionary) -> void:
	if _online_lobby != null:
		_online_lobby.update_room(payload)


func _on_room_closed(reason: String) -> void:
	if _online_lobby != null:
		_online_lobby.show_error(reason)


func _on_online_error(message: String) -> void:
	if _online_lobby != null and _online_lobby.visible:
		_online_lobby.show_error(message)
	elif _battle_screen != null and is_instance_valid(_battle_screen):
		_battle_screen._set_feedback(message, true)


func _on_online_disconnected(reason: String) -> void:
	if _online_lobby != null and _online_lobby.visible:
		_online_lobby.show_error("与服务器断开连接：" + reason)
	elif _battle_screen != null and is_instance_valid(_battle_screen):
		_battle_screen._set_feedback("与服务器断开连接：" + reason, true)


func _on_online_match_started(payload: Dictionary) -> void:
	var match_id := str(payload.get("match_id", ""))
	var local_seat := int(payload.get("local_seat", 0))
	var initial_view: Variant = payload.get("view", {})
	if not initial_view is Dictionary or initial_view.is_empty():
		_on_online_error("服务器未返回有效对局视图")
		return
	if _online_lobby != null:
		_online_lobby.close()
	if _controller != null and _controller.has_method("detach"):
		_controller.detach()
	_controller = RemoteControllerScript.new(_online_client, match_id, local_seat, initial_view)
	_audio.setup_controller(_controller)
	_current_match_mode = "room" if str(_pending_online.get("action", "")).begins_with("room") else "matchmaking"
	_clear_screens()
	_battle_screen = BattleScreenScene.instantiate()
	Factory.set_anchors(_battle_screen, 0, 0, 1, 1)
	add_child(_battle_screen)
	_battle_screen.return_requested.connect(_show_start_screen)
	_battle_screen.match_finished.connect(_on_match_finished)
	_battle_screen.setup(_controller, _db, [], -1.0, local_seat)


func _deck_display_name(deck_id: String) -> String:
	var raw_id := deck_id.trim_prefix("user:")
	var service: YXDeckConfigService = _user_deck_service if deck_id.begins_with("user:") else _deck_service
	if service != null:
		for item in service.list_decks():
			if str(item.get("id", "")) == raw_id:
				return str(item.get("name", deck_id))
	return deck_id


func _on_start_requested(hero_id: String, deck_id: String) -> void:
	# 玩家1 用所选英雄/卡组，玩家2 用另一英雄的预组（本地热座用不同预组）。
	var p0_deck: Array = []
	if deck_id.begins_with("user:") and _user_deck_service != null:
		p0_deck = _user_deck_service.get_cards(deck_id.trim_prefix("user:"))
	else:
		p0_deck = _deck_service.get_cards(deck_id)
	if p0_deck.is_empty():
		_show_error("所选卡组无法读取")
		return
	var p1_hero := _pick_opponent_hero(hero_id)
	var p1_deck_id: String = ""
	var candidates: Array = _deck_service.get_decks_for_hero(p1_hero)
	if not candidates.is_empty():
		p1_deck_id = str(candidates[0])
	else:
		var all: Array = []
		for key in _deck_service.decks:
			all.append(str(key))
		all.sort()
		p1_deck_id = all[0]
	var p1_deck: Array = _deck_service.get_cards(p1_deck_id)

	_controller = ControllerScript.new(_db)
	var ok := _controller.start_match(
		[hero_id, p1_hero], [p0_deck, p1_deck], _seed, 0, true
	)
	if not ok:
		_show_error("对局启动失败：" + _controller.last_error)
		return
	_audio.setup_controller(_controller)

	_current_match_mode = "local"
	_clear_screens()
	_battle_screen = BattleScreenScene.instantiate()
	Factory.set_anchors(_battle_screen, 0, 0, 1, 1)
	add_child(_battle_screen)
	_battle_screen.return_requested.connect(_show_start_screen)
	_battle_screen.match_finished.connect(_on_match_finished)
	_battle_screen.setup(_controller, _db)


func _on_ai_start_requested(
	hero_id: String,
	deck_id: String,
	ai_hero_id: String,
	ai_deck_id: String
) -> void:
	var p0_deck := _read_deck_cards(deck_id)
	if p0_deck.is_empty():
		_show_error("所选卡组无法读取")
		return

	var ai_deck_class := _deck_class(ai_deck_id)
	var opponent_hero := ai_hero_id
	if opponent_hero.is_empty():
		opponent_hero = _random_hero(ai_deck_class, hero_id)
	elif not ai_deck_class.is_empty() and _hero_class(opponent_hero) != ai_deck_class:
		_show_error("AI 英雄与 AI 卡组职业不匹配")
		return

	var opponent_deck_id := ai_deck_id
	if opponent_deck_id.is_empty():
		opponent_deck_id = _random_deck_for_hero(opponent_hero)
	if opponent_deck_id.is_empty():
		_show_error("AI 卡组无法读取")
		return
	var p1_deck := _read_deck_cards(opponent_deck_id)
	if p1_deck.is_empty():
		_show_error("AI 卡组无法读取")
		return

	_controller = ControllerScript.new(_db)
	var ok := _controller.start_match(
		[hero_id, opponent_hero], [p0_deck, p1_deck], _seed, 0, true
	)
	if not ok:
		_show_error("人机对局启动失败：" + _controller.last_error)
		return
	_audio.setup_controller(_controller)

	_current_match_mode = "ai"
	_clear_screens()
	_battle_screen = BattleScreenScene.instantiate()
	Factory.set_anchors(_battle_screen, 0, 0, 1, 1)
	add_child(_battle_screen)
	_battle_screen.return_requested.connect(_show_start_screen)
	_battle_screen.match_finished.connect(_on_match_finished)
	_battle_screen.setup(_controller, _db, [1], ai_action_delay)


func _read_deck_cards(deck_id: String) -> Array:
	if deck_id.is_empty():
		return []
	if deck_id.begins_with("user:") and _user_deck_service != null:
		return _user_deck_service.get_cards(deck_id.trim_prefix("user:"))
	return _deck_service.get_cards(deck_id)


func _deck_class(deck_id: String) -> String:
	if deck_id.is_empty():
		return ""
	var raw_id := deck_id.trim_prefix("user:")
	var service: YXDeckConfigService = _user_deck_service if deck_id.begins_with("user:") else _deck_service
	if service == null:
		return ""
	for overview in service.list_decks():
		if str(overview.get("id", "")) == raw_id:
			return str(overview.get("hero_class", ""))
	return ""


func _hero_class(hero_id: String) -> String:
	var hero := _db.get_hero(hero_id)
	return hero.hero_class if hero != null else ""


func _random_hero(preferred_class: String, exclude_hero: String) -> String:
	var ids: Array = []
	for hero_id in _db.heroes:
		if not preferred_class.is_empty() and _hero_class(str(hero_id)) != preferred_class:
			continue
		ids.append(str(hero_id))
	ids.sort()
	if ids.is_empty():
		return _pick_opponent_hero(exclude_hero)
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	return str(ids[rng.randi_range(0, ids.size() - 1)])


func _random_deck_for_hero(hero_id: String) -> String:
	var candidates: Array = _deck_service.get_decks_for_hero(hero_id)
	if candidates.is_empty():
		var all: Array = []
		for key in _deck_service.decks:
			var deck_class := _hero_class(hero_id)
			if deck_class.is_empty() or _deck_class(str(key)) == deck_class:
				all.append(str(key))
		all.sort()
		candidates = all
	if candidates.is_empty():
		return ""
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	return str(candidates[rng.randi_range(0, candidates.size() - 1)])


func _pick_opponent_hero(exclude_hero: String) -> String:
	## 为玩家2 选一个不同的英雄，保证双人对战英雄不重复。
	var ids: Array = []
	for hero_id in _db.heroes:
		ids.append(str(hero_id))
	ids.sort()
	for hero_id in ids:
		if hero_id != exclude_hero:
			return hero_id
	return ids[0]
