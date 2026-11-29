extends Node
## UI 事件音效；按日志 seq 去重，不修改控制器或结算状态。

const A = preload("res://scripts/ui/asset_registry.gd")

const UI_SOUNDS := {
	"click": "res://assets/audio/ui/click_001.ogg",
	"error": "res://assets/audio/ui/error_001.ogg",
	"open": "res://assets/audio/ui/open_001.ogg",
	"close": "res://assets/audio/ui/close_001.ogg",
	"turn_start": "res://assets/audio/ui/confirmation_001.ogg",
	"turn_end": "res://assets/audio/ui/bong_001.ogg",
}
const EVENT_SOUNDS := {
	"draw_card": "res://assets/audio/cards/card-slide-1.ogg",
	"minion_summoned": "res://assets/audio/cards/card-place-1.ogg",
	"hero_power_used": "res://assets/audio/skills/bookOpen.ogg",
	"attack_declared": "res://assets/audio/combat/impactPunch_medium_000.ogg",
	"hero_damaged": "res://assets/audio/combat/impactGeneric_light_000.ogg",
	"minion_damaged": "res://assets/audio/combat/impactGeneric_light_000.ogg",
	"minion_died": "res://assets/audio/combat/impactBell_heavy_000.ogg",
	"minion_death": "res://assets/audio/combat/impactBell_heavy_000.ogg",
	"coins_gained": "res://assets/audio/cards/chips-handle-1.ogg",
}

static var current: Node = null
var _controller: YXMatchController = null
var _players: Array[AudioStreamPlayer] = []
var _seen_seq: Dictionary = {}
var _pending_open := false


func _ready() -> void:
	current = self
	for _i in 8:
		var player := AudioStreamPlayer.new()
		player.volume_db = -14.0
		add_child(player)
		_players.append(player)


func _exit_tree() -> void:
	for player in _players:
		if is_instance_valid(player):
			player.stop()
			player.stream = null
	if current == self:
		current = null
	if _controller != null:
		_controller.unsubscribe(Callable(self, "_on_engine_event"))


func clear_controller() -> void:
	if _controller != null:
		_controller.unsubscribe(Callable(self, "_on_engine_event"))
		_controller = null
	_pending_open = false


func setup_controller(controller: YXMatchController) -> void:
	clear_controller()
	_controller = controller
	_seen_seq.clear()
	for entry in _controller.get_log_entries():
		_seen_seq[int(entry.get("seq", -1))] = true
	_controller.subscribe(Callable(self, "_on_engine_event"))


static func play_click() -> void:
	play_ui("click")


static func play_error() -> void:
	play_ui("error")


static func play_ui(kind: String) -> void:
	if current == null or not is_instance_valid(current):
		return
	current._play_stream(A.audio(UI_SOUNDS.get(kind, UI_SOUNDS["click"])))


func _on_engine_event(event: String, payload: Dictionary) -> void:
	if event == "state_changed":
		for entry in payload.get("logs", []):
			_play_log(entry)
		var view: Dictionary = payload.get("view", {})
		var active := bool(view.get("pending_interaction", {}).get("active", false))
		if _pending_open and not active:
			play_ui("close")
		_pending_open = active
	elif event == "discover_offered" or event == "choice_offered":
		_pending_open = true
		play_ui("open")
	elif event == "handoff":
		play_ui("turn_end")
	elif event == "handoff_acknowledged":
		play_ui("turn_start")
	elif event == "game_over":
		var view: Dictionary = payload.get("view", {})
		var winner := int(view.get("winner_index", -1))
		var viewer := int(view.get("viewer", 0))
		var path := "res://assets/audio/ui/jingles/Steel jingles/jingles_STEEL00.ogg"
		if winner >= 0 and winner != viewer:
			path = "res://assets/audio/ui/jingles/8-Bit jingles/jingles_NES00.ogg"
		_play_stream(A.audio(path))


func _play_log(entry: Dictionary) -> void:
	var seq := int(entry.get("seq", -1))
	if _seen_seq.has(seq):
		return
	_seen_seq[seq] = true
	var event := str(entry.get("event", ""))
	if EVENT_SOUNDS.has(event):
		_play_stream(A.audio(EVENT_SOUNDS[event]))
	elif event == "phase_enter" and str(entry.get("data", {}).get("phase", "")) == "ready":
		play_ui("turn_start")


func _play_stream(stream: AudioStream) -> void:
	if stream == null or DisplayServer.get_name() == "headless":
		return
	for player in _players:
		if not player.playing:
			player.stream = stream
			player.play()
			return
