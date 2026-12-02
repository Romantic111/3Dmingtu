extends Control
## 扇形手牌区：节点按实例复用，所有补间只作用于 UI transform。

signal card_clicked(instance_id: int)
signal card_drag_started(instance_id: int)
signal card_drag_moved(instance_id: int, pointer_position: Vector2, aiming: bool)
signal card_drag_ended(instance_id: int, pointer_position: Vector2, aiming: bool)
signal card_detail_requested(instance_id: int, pointer_position: Vector2, persistent: bool)
signal card_detail_released(instance_id: int)
signal card_hover_started(instance_id: int, card_rect: Rect2)
signal card_hover_ended(instance_id: int)
signal card_landed(instance_id: int)
signal played_card_landed(instance_id: int)

const T = preload("res://scripts/ui/interaction_tuning.gd")
const P = preload("res://scripts/ui/px_theme.gd")
const Factory = preload("res://scripts/ui/ui_factory.gd")
const CardView = preload("res://scripts/ui/components/card_view.gd")

var _cards: Dictionary = {}
var _order: Array[int] = []
var _tweens: Dictionary = {}
var _targets: Dictionary = {}
var _landing: Dictionary = {}
var _prepared_plays: Dictionary = {}
var _flights: Dictionary = {}
var _empty_label: Label = null
var _hovered_instance: int = -1
var _pointer_instance: int = -1
var _pointer_position: Vector2 = Vector2.ZERO
var _press_position: Vector2 = Vector2.ZERO
var _press_elapsed: float = 0.0
var _dragging: bool = false
var _aiming: bool = false
var _aiming_legal: bool = false
var _detail_held: bool = false
var _detail_suspended_instance: int = -1
var _suppress_click: bool = false
var _drag_center: Vector2 = Vector2.ZERO
var _drag_grab_offset: Vector2 = Vector2.ZERO
var _last_drag_target: Vector2 = Vector2.ZERO
var _sweep_remaining: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_empty_label = Factory.cjk_label("（无手牌）", P.CJK_12, P.C_BONE_DIM)
	_empty_label.set_anchors_preset(Control.PRESET_CENTER)
	_empty_label.position = Vector2(-42, -8)
	add_child(_empty_label)
	resized.connect(func():
		if not _order.is_empty() and not _dragging:
			_layout_cards(false))


func render_cards(hand: Array, selected_instance: int, handoff: bool, over: bool, incoming_ids: Array[int] = []) -> void:
	var visible_hand: Array = [] if handoff or over else hand
	var retained: Array[int] = []
	for data in visible_hand:
		if data is Dictionary:
			retained.append(int(data.get("instance_id", -1)))
	var vacated_index := -1
	for iid in _order.duplicate():
		if not retained.has(iid):
			if _prepared_plays.has(iid):
				vacated_index = _order.find(iid)
			_remove_card(iid)
	_order = retained
	var new_ids: Array[int] = []
	for data in visible_hand:
		if not data is Dictionary:
			continue
		var iid := int(data.get("instance_id", -1))
		var card: Button = _cards.get(iid)
		if card == null:
			card = CardView.new()
			card.setup(data)
			card.size = Vector2(T.CARD_WIDTH, T.CARD_HEIGHT)
			card.pivot_offset = card.size * 0.5
			card.set_meta("instance_id", iid)
			card.gui_input.connect(func(event: InputEvent): _on_card_gui_input(iid, event))
			card.mouse_entered.connect(func(): _on_card_hover(iid))
			card.mouse_exited.connect(func(): _on_card_hover_exited(iid))
			card.pressed.connect(func(): _on_card_pressed(iid))
			_cards[iid] = card
			add_child(card)
			if incoming_ids.has(iid):
				new_ids.append(iid)
		card.set_selected(iid == selected_instance)
		card.set_playable(bool(data.get("playable", false)))
		card.disabled = false
		card.set_meta("playable", bool(data.get("playable", false)))
	_empty_label.visible = _order.is_empty()
	_empty_label.text = "（手牌不可见）" if handoff else "（无手牌）"
	if _order.is_empty():
		_reset_pointer()
		if _hovered_instance >= 0:
			var prev := _hovered_instance
			_hovered_instance = -1
			card_hover_ended.emit(prev)
	if size.x < 10.0:
		call_deferred("_layout_cards", false)
		return
	_layout_cards(true, new_ids, -1, vacated_index)


func _remove_card(iid: int) -> void:
	if _pointer_instance == iid:
		_reset_pointer()
	if _hovered_instance == iid:
		_hovered_instance = -1
		card_hover_ended.emit(iid)
	if _tweens.has(iid):
		var tween: Tween = _tweens[iid]
		if tween != null and tween.is_valid():
			tween.kill()
		_tweens.erase(iid)
	_landing.erase(iid)
	_targets.erase(iid)
	var card: Control = _cards.get(iid)
	if card != null:
		if _prepared_plays.has(iid):
			_fly_played_card(iid, card, _prepared_plays[iid])
		else:
			card.hide()
			card.queue_free()
	_prepared_plays.erase(iid)
	_cards.erase(iid)


func prepare_play(iid: int, destination: Vector2) -> void:
	if _cards.has(iid):
		_prepared_plays[iid] = destination


func clear_prepared_play(iid: int) -> void:
	_prepared_plays.erase(iid)


func is_flying(iid: int) -> bool:
	return _flights.has(iid)


func _fly_played_card(iid: int, card: Button, global_destination: Vector2) -> void:
	_flights[iid] = card
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.set_selected(false)
	card.set_aiming(false, false)
	card.modulate = Color.WHITE
	card.z_index = 240
	var start := card.position + card.pivot_offset
	var finish := _to_hand_local(global_destination)
	var apex := start.lerp(finish, 0.5) - Vector2(0.0, T.PLAY_ARC_HEIGHT)
	var original_rotation := card.rotation_degrees
	var original_scale := card.scale
	var tween := create_tween()
	tween.tween_method(func(progress: float):
		var a := start.lerp(apex, progress)
		var b := apex.lerp(finish, progress)
		card.position = a.lerp(b, progress) - card.pivot_offset
		card.rotation_degrees = lerpf(original_rotation, 0.0, progress)
		card.scale = original_scale.lerp(Vector2.ONE * 0.52, progress)
		card.modulate.a = 1.0 - smoothstep(0.72, 1.0, progress),
		0.0, 1.0, T.PLAY_FLIGHT_SECONDS)
	tween.tween_callback(func():
		_flights.erase(iid)
		card.queue_free()
		played_card_landed.emit(iid)
	)


func _layout_cards(animate: bool = true, new_ids: Array[int] = [], return_origin: int = -1, vacated_index: int = -1) -> void:
	if _order.is_empty():
		return
	var count := _order.size()
	var available := maxf(1.0, size.x - T.HAND_SIDE_MARGIN * 2.0)
	var width := minf(T.CARD_WIDTH, available)
	var height := minf(T.CARD_HEIGHT, maxf(64.0, size.y - T.FAN_MAX_DROP_PIXELS - 8.0))
	var max_spacing := (available - width) / maxf(1.0, count - 1)
	var preferred_spacing := width * 0.76 if count >= 5 else width + T.CARD_GAP
	var spacing := minf(preferred_spacing, max_spacing)
	# 真扇形：弧心在手牌区中心正下方远处，半径按屏高取常量。
	var screen_height := get_viewport_rect().size.y
	var radius := maxf(T.FAN_ARC_MIN_RADIUS, screen_height * T.FAN_ARC_RADIUS_SCREEN_RATIO)
	var step := spacing / radius
	var max_half := deg_to_rad(T.FAN_MAX_SPREAD_DEGREES) * 0.5
	if count > 1:
		step = minf(step, max_half * 2.0 / float(count - 1))
	var half_span := step * float(count - 1) * 0.5
	var center_x := size.x * 0.5
	var edge_center_y := size.y - 4.0 - height * 0.5
	var edge_cos := cos(half_span)
	var max_rise := radius * (1.0 - edge_cos)
	var vertical_scale := minf(1.0, T.FAN_MAX_DROP_PIXELS / maxf(1.0, max_rise))
	var return_ranks := _return_ranks(return_origin)
	for index in count:
		var iid := _order[index]
		var card: Button = _cards[iid]
		var previous: Dictionary = _targets.get(iid, {})
		var had_target := not previous.is_empty()
		card.custom_minimum_size = Vector2(width, height)
		card.size = Vector2(width, height)
		card.pivot_offset = card.size * 0.5
		var offset_angle := (float(index) - float(count - 1) * 0.5) * step
		var target_position := Vector2(
			center_x + radius * sin(offset_angle),
			edge_center_y - radius * (cos(offset_angle) - edge_cos) * vertical_scale
		) - card.size * 0.5
		var target_rotation := rad_to_deg(offset_angle)
		var target_scale := Vector2.ONE
		var z := index
		if iid == _hovered_instance and not _dragging:
			target_position.y -= T.HOVER_LIFT_PIXELS
			target_rotation = 0.0
			target_scale = Vector2.ONE * T.HOVER_SCALE
			z = 100
		elif _hovered_instance >= 0 and not _dragging:
			var hover_index := _order.find(_hovered_instance)
			var distance := absi(index - hover_index)
			if distance <= T.HOVER_NEIGHBOR_RANGE:
				var direction := -1.0 if index < hover_index else 1.0
				var weight := 1.0 - float(distance - 1) / float(T.HOVER_NEIGHBOR_RANGE + 1)
				target_position.x += direction * T.HOVER_NEIGHBOR_GAP_PIXELS * weight
				z = 90 - distance
		card.z_index = 220 if _dragging and iid == _pointer_instance else z
		_targets[iid] = {"position": target_position, "rotation": target_rotation, "scale": target_scale}
		if _dragging and iid == _pointer_instance:
			continue
		if previous == _targets[iid] and _tweens.has(iid) and return_origin < 0 and vacated_index < 0:
			continue
		if new_ids.has(iid):
			card.position = _to_hand_local(get_viewport_rect().end + Vector2(18, 18))
			card.rotation_degrees = T.DRAW_TILT_DEGREES
			card.scale = Vector2.ONE * 0.82
			_animate_to_target(iid, T.DRAW_FLIGHT_SECONDS, 0.0, true)
		elif animate and had_target:
			var rank := absi(index - vacated_index) if vacated_index >= 0 else int(return_ranks.get(iid, 0))
			var delay := float(rank) * T.RETURN_STAGGER_SECONDS
			var duration := T.PLAY_REFLOW_SECONDS if vacated_index >= 0 else T.HOVER_TWEEN_SECONDS
			_animate_to_target(iid, duration, delay, false, return_origin >= 0 or vacated_index >= 0)
		else:
			_apply_target(iid)


func _return_ranks(origin: int) -> Dictionary:
	var ranks := {}
	if origin < 0 or not _order.has(origin):
		return ranks
	var center := _order.find(origin)
	var ripple: Array[int] = [origin]
	for distance in range(1, _order.size()):
		if center - distance >= 0:
			ripple.append(_order[center - distance])
		if center + distance < _order.size():
			ripple.append(_order[center + distance])
	for rank in ripple.size():
		ranks[ripple[rank]] = rank
	return ranks


func _animate_to_target(iid: int, duration: float, delay: float, landing: bool, overshoot: bool = false) -> void:
	if _tweens.has(iid):
		var old_tween: Tween = _tweens[iid]
		if old_tween != null and old_tween.is_valid():
			old_tween.kill()
	var card: Button = _cards.get(iid)
	if card == null or not _targets.has(iid):
		return
	var target: Dictionary = _targets[iid]
	var tween := create_tween()
	_tweens[iid] = tween
	if delay > 0.0:
		tween.tween_interval(delay)
	tween.set_parallel(true)
	tween.tween_property(card, "position", target["position"], duration).set_trans(
		Tween.TRANS_BACK if overshoot else Tween.TRANS_CUBIC
	).set_ease(Tween.EASE_OUT)
	tween.tween_property(card, "rotation_degrees", target["rotation"], duration).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(card, "scale", target["scale"], duration).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.set_parallel(false)
	if landing:
		tween.tween_callback(func(): _begin_landing(iid))
		tween.tween_interval(T.LANDING_FREEZE_SECONDS)
		tween.tween_callback(func(): _landing.erase(iid))
	tween.tween_callback(func(): _tweens.erase(iid))


func _apply_target(iid: int) -> void:
	var card: Button = _cards.get(iid)
	if card == null or not _targets.has(iid):
		return
	var target: Dictionary = _targets[iid]
	card.position = target["position"]
	card.rotation_degrees = target["rotation"]
	card.scale = target["scale"]


func _begin_landing(iid: int) -> void:
	_landing[iid] = true
	card_landed.emit(iid)


func _on_card_hover(iid: int) -> void:
	if _dragging or _pointer_instance >= 0 or _landing.has(iid):
		return
	_hovered_instance = iid
	_layout_cards(true)
	card_hover_started.emit(iid, _card_hover_rect(iid))


func _on_card_hover_exited(iid: int) -> void:
	if _hovered_instance == iid and not _dragging:
		_hovered_instance = -1
		_layout_cards(true)
		card_hover_ended.emit(iid)


func _card_hover_rect(iid: int) -> Rect2:
	var card: Button = _cards.get(iid)
	if card == null:
		return Rect2()
	var target: Dictionary = _targets.get(iid, {})
	if target.has("position"):
		var local_pos: Vector2 = target["position"]
		var global_pos := get_global_transform_with_canvas() * local_pos
		return Rect2(global_pos, card.size)
	return card.get_global_rect()


func _on_card_gui_input(iid: int, event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
		_suppress_click = true
		card_detail_requested.emit(iid, event.global_position, true)
		get_viewport().set_input_as_handled()
		return
	if (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed) \
	or (event is InputEventScreenTouch and event.pressed):
		pointer_press(iid, _event_position(event))


func _input(event: InputEvent) -> void:
	if _pointer_instance < 0:
		return
	if event is InputEventMouseMotion or event is InputEventScreenDrag:
		pointer_move(_event_position(event))
	elif (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed) \
	or (event is InputEventScreenTouch and not event.pressed):
		pointer_release(_event_position(event), event is InputEventScreenTouch)


func _event_position(event: InputEvent) -> Vector2:
	if event is InputEventMouseButton or event is InputEventMouseMotion:
		return event.global_position
	return event.position


func pointer_press(iid: int, pointer_position: Vector2) -> void:
	if not _cards.has(iid) or _landing.has(iid) or _pointer_instance >= 0 or _detail_suspended_instance == iid:
		return
	_pointer_instance = iid
	_hovered_instance = iid
	_layout_cards(true)
	_pointer_position = pointer_position
	_press_position = pointer_position
	_press_elapsed = 0.0
	_dragging = false
	_aiming = false
	_detail_held = false
	_suppress_click = false


func pointer_move(pointer_position: Vector2) -> void:
	if _pointer_instance < 0:
		return
	_pointer_position = pointer_position
	if not _dragging and not _detail_held \
	and pointer_position.distance_to(_press_position) >= T.DRAG_START_THRESHOLD_PIXELS:
		_begin_drag()


func pointer_release(pointer_position: Vector2, touch_release: bool = false) -> void:
	if _pointer_instance < 0:
		return
	var iid := _pointer_instance
	_pointer_position = pointer_position
	_suppress_click = _dragging or _detail_held
	if _dragging:
		var aimed_at_release := pointer_position.y < global_position.y - T.AIM_THRESHOLD_PIXELS
		card_drag_ended.emit(iid, pointer_position, aimed_at_release)
	elif _detail_held:
		card_detail_released.emit(iid)
	_pointer_instance = -1
	_dragging = false
	_aiming = false
	_detail_held = false
	_press_elapsed = 0.0
	if touch_release and _hovered_instance == iid:
		_hovered_instance = -1
		_layout_cards(true)


func _begin_drag() -> void:
	_dragging = true
	_detail_held = false
	_suppress_click = true
	if _hovered_instance >= 0:
		var prev := _hovered_instance
		_hovered_instance = -1
		card_hover_ended.emit(prev)
	_sweep_remaining = 0.0
	var card: Button = _cards[_pointer_instance]
	var tween: Tween = _tweens.get(_pointer_instance)
	if tween != null and tween.is_valid():
		tween.kill()
		_tweens.erase(_pointer_instance)
	_drag_grab_offset = card.global_position + card.size * 0.5 - _press_position
	_drag_center = card.global_position + card.size * 0.5
	_last_drag_target = _pointer_position + _drag_grab_offset
	card.z_index = 220
	card_drag_started.emit(_pointer_instance)
	_layout_cards(true)


func _process(delta: float) -> void:
	if _pointer_instance < 0 or not _cards.has(_pointer_instance):
		return
	if not _dragging:
		if not _detail_held and _pointer_position.distance_to(_press_position) < T.DRAG_START_THRESHOLD_PIXELS:
			_press_elapsed += delta
			if _press_elapsed >= T.LONG_PRESS_SECONDS:
				_detail_held = true
				_suppress_click = true
				card_detail_requested.emit(_pointer_instance, _pointer_position, false)
		return
	var card: Button = _cards[_pointer_instance]
	var desired := _pointer_position + _drag_grab_offset
	var weight := 1.0 - exp(-delta / T.DRAG_LAG_SECONDS)
	_drag_center = _drag_center.lerp(desired, weight)
	card.position = _to_hand_local(_drag_center) - card.size * 0.5
	var velocity_x := (desired.x - _last_drag_target.x) / maxf(delta, 0.0001)
	_last_drag_target = desired
	var target_tilt := clampf(velocity_x * T.DRAG_TILT_PER_PIXEL_SECOND, -T.DRAG_MAX_TILT_DEGREES, T.DRAG_MAX_TILT_DEGREES)
	card.rotation_degrees = lerpf(card.rotation_degrees, target_tilt, weight)
	_aiming = _pointer_position.y < global_position.y - T.AIM_THRESHOLD_PIXELS
	card.set_aiming(_aiming, _aiming_legal)
	card.scale = card.scale.lerp(Vector2.ONE * (T.AIM_SCALE if _aiming else T.HOVER_SCALE), weight)
	_sweep_remaining -= delta
	if _sweep_remaining <= 0.0:
		card.play_drag_sweep()
		_sweep_remaining = T.SWEEP_INTERVAL_SECONDS
	card_drag_moved.emit(_pointer_instance, _pointer_position, _aiming)


func _on_card_pressed(iid: int) -> void:
	if _suppress_click:
		_suppress_click = false
		return
	if not _dragging and not _detail_held:
		card_clicked.emit(iid)


func cancel_drag() -> void:
	if _pointer_instance < 0:
		return
	var iid := _pointer_instance
	_reset_pointer()
	animate_return(iid)


func animate_return(origin: int) -> void:
	_aiming = false
	_aiming_legal = false
	_hovered_instance = -1
	for iid in _cards:
		_cards[iid].set_aiming(false, false)
	_layout_cards(true, [], origin)


func set_aim_legality(legal: bool) -> void:
	_aiming_legal = legal
	if _cards.has(_pointer_instance):
		_cards[_pointer_instance].set_aiming(_aiming, legal)


func set_detail_suspended(iid: int) -> void:
	_detail_suspended_instance = iid


func clear_detail_suspension() -> void:
	_detail_suspended_instance = -1


func get_card(iid: int) -> Button:
	return _cards.get(iid)


func is_dragging() -> bool:
	return _dragging


func is_aiming() -> bool:
	return _aiming


func _reset_pointer() -> void:
	_pointer_instance = -1
	_dragging = false
	_aiming = false
	_detail_held = false
	_press_elapsed = 0.0


func _to_hand_local(global_point: Vector2) -> Vector2:
	return get_global_transform_with_canvas().affine_inverse() * global_point
