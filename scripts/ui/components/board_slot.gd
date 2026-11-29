extends Panel
## 战场落点承载随从六边形、交互反馈与详情。

signal detail_requested(minion: Dictionary, reason: String, source: String, persistent: bool)
signal detail_released
signal attack_hover_requested(instance_id: int)
signal attack_hover_ended(instance_id: int)

const Factory = preload("res://scripts/ui/ui_factory.gd")
const P = preload("res://scripts/ui/px_theme.gd")
const T = preload("res://scripts/ui/interaction_tuning.gd")
const CardView = preload("res://scripts/ui/components/card_view.gd")

const CARD_SIZE := Vector2(90, 86)

var _minion: Dictionary = {}
var _attack_status: Dictionary = {}
var _interactive: bool = false
var _pressed: bool = false
var _press_elapsed: float = 0.0
var _press_position: Vector2 = Vector2.ZERO
var _detail_held: bool = false


func _ready() -> void:
	gui_input.connect(_on_detail_input)
	mouse_exited.connect(_on_mouse_exited)
	resized.connect(_resize_card)


func setup_slot(slot_index: int) -> void:
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	set_meta("slot", slot_index)


func render_slot(
	minion: Variant,
	selected_attacker: bool,
	legal_target: bool,
	can_summon: bool,
	attack_status: Dictionary = {},
	interactive: bool = false,
	chosen_slot: bool = false
) -> void:
	Factory.clear_children(self)
	modulate = Color.WHITE
	_minion = minion.duplicate(true) if minion is Dictionary else {}
	_attack_status = attack_status.duplicate(true)
	_interactive = interactive
	set_meta("attack_state", str(attack_status.get("state", "")))
	set_meta("attack_reason", str(attack_status.get("reason", "")))
	if minion is Dictionary:
		var card := CardView.new()
		card.setup_battlefield(minion, selected_attacker, legal_target, attack_status)
		card.set_meta("instance_id", int(minion.get("instance_id", -1)))
		add_child(card)
		card.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
		card.offset_left = -CARD_SIZE.x * 0.5
		card.offset_top = -CARD_SIZE.y * 0.5
		card.offset_right = CARD_SIZE.x * 0.5
		card.offset_bottom = CARD_SIZE.y * 0.5
		card.pivot_offset = CARD_SIZE * 0.5
		_resize_card()
		if interactive:
			mouse_default_cursor_shape = Control.CURSOR_CROSS if bool(attack_status.get("can_attack", false)) else Control.CURSOR_FORBIDDEN
		else:
			mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	else:
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	if _minion.is_empty():
		var text := "落点" if chosen_slot else ("＋" if can_summon else "·")
		var marker := Factory.cjk_label(text, P.CJK_24, P.C_MENU_GOLD if can_summon else P.C_MENU_LINE)
		marker.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		marker.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		add_child(marker)
		marker.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)



func _resize_card() -> void:
	if get_child_count() == 0 or not get_child(0) is CardView:
		return
	var factor := minf(1.0, minf(size.x / CARD_SIZE.x, size.y / CARD_SIZE.y))
	(get_child(0) as Control).scale = Vector2.ONE * factor


func _on_detail_input(event: InputEvent) -> void:
	if _minion.is_empty():
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
		_emit_detail(event.global_position, true)
		get_viewport().set_input_as_handled()
		return
	if (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed) \
	or (event is InputEventScreenTouch and event.pressed):
		_pressed = true
		_detail_held = false
		_press_elapsed = 0.0
		_press_position = _event_position(event)
		if _interactive and bool(_attack_status.get("can_attack", false)):
			attack_hover_requested.emit(int(_minion.get("instance_id", -1)))


func _input(event: InputEvent) -> void:
	if not _pressed:
		return
	if event is InputEventMouseMotion or event is InputEventScreenDrag:
		if _event_position(event).distance_to(_press_position) >= T.DRAG_START_THRESHOLD_PIXELS:
			_pressed = false
			_press_elapsed = 0.0
	elif (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed) \
	or (event is InputEventScreenTouch and not event.pressed):
		_pressed = false
		if _detail_held:
			detail_released.emit()
		_detail_held = false


func _process(delta: float) -> void:
	if not _pressed or _detail_held:
		return
	_press_elapsed += delta
	if _press_elapsed >= T.LONG_PRESS_SECONDS:
		_detail_held = true
		_emit_detail(_press_position, false)


func _emit_detail(pointer_position: Vector2, persistent: bool) -> void:
	detail_requested.emit(_minion, str(_attack_status.get("reason", "")), "minion:%d" % int(_minion.get("instance_id", -1)), persistent)


func _on_mouse_exited() -> void:
	if not _minion.is_empty():
		attack_hover_ended.emit(int(_minion.get("instance_id", -1)))


func _event_position(event: InputEvent) -> Vector2:
	if event is InputEventMouseButton or event is InputEventMouseMotion:
		return event.global_position
	return event.position
