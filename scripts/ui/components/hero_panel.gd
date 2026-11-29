extends Panel
## 英雄卡显示公开头像、名称和战斗数值。

signal detail_requested(player: Dictionary, source: String, persistent: bool)
signal detail_released

const Factory = preload("res://scripts/ui/ui_factory.gd")
const A = preload("res://scripts/ui/asset_registry.gd")
const P = preload("res://scripts/ui/px_theme.gd")
const T = preload("res://scripts/ui/interaction_tuning.gd")
const AttackOutline = preload("res://scripts/ui/components/attack_outline.gd")

const CARD_SIZE := Vector2(126, 120)
const ART_POS := Vector2(6, 6)
const ART_SIZE := Vector2(114, 90)
const HEALTH_GEM_POS := Vector2(5, 5)
const HEALTH_GEM_SIZE := Vector2(32, 28)

var _target_frame: Panel = null
var _player: Dictionary = {}
var _pressed: bool = false
var _press_elapsed: float = 0.0
var _press_position: Vector2 = Vector2.ZERO
var _detail_held: bool = false


func _ready() -> void:
	gui_input.connect(_on_detail_input)


func setup(
	player: Dictionary,
	active: bool,
	legal_target: bool = false,
	attack_status: Dictionary = {}
) -> void:
	Factory.clear_children(self)
	_player = player.duplicate(true)
	var status: Array[String] = []
	var secrets := int(player.get("secret_count", 0))
	if secrets > 0:
		status.append("奥秘 · %d" % secrets)
	for rule in player.get("card_rules", []):
		status.append("%s%s" % [rule["name"], " · 进度%d" % int(rule["progress"]) if not bool(rule["hidden"]) else ""])
	tooltip_text = "\n".join(status)
	set_meta("attack_state", str(attack_status.get("state", "")))
	set_meta("attack_reason", str(attack_status.get("reason", "")))
	modulate = Color(0.6, 0.6, 0.6, 1.0) if bool(attack_status.get("dimmed", false)) else Color.WHITE
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	if active and (player.get("equipment", null) is Dictionary or int(player.get("temporary_attack", 0)) > 0):
		mouse_default_cursor_shape = Control.CURSOR_CROSS if bool(attack_status.get("can_attack", false)) else Control.CURSOR_FORBIDDEN
	var card_style := StyleBoxFlat.new()
	card_style.bg_color = P.C_BG_DARK
	card_style.set_border_width_all(2)
	card_style.border_color = P.C_MENU_GOLD if active else P.C_MENU_LINE
	add_theme_stylebox_override("panel", card_style)

	var art := Factory.hero_portrait(str(player.get("hero_portrait_id", player.get("hero_id", ""))), Vector2.ZERO)
	art.name = "HeroIllustration"
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	add_child(art)
	_place(art, Rect2(ART_POS, ART_SIZE))

	var frame := Factory.art_rect(A.texture("res://assets/ui/holopix/hero/battle-hero-frame.png"), Vector2.ZERO)
	frame.name = "HeroCardFrame"
	frame.stretch_mode = TextureRect.STRETCH_SCALE
	add_child(frame)
	Factory.set_anchors(frame, 0, 0, 1, 1)

	var attack_frame := AttackOutline.new()
	attack_frame.name = "HeroAttackReadyFrame"
	add_child(attack_frame)
	Factory.set_anchors(attack_frame, 0, 0, 1, 1)
	attack_frame.set_ready(bool(attack_status.get("can_attack", false)))

	_add_health(player)
	_add_armor(player)
	_add_weapon_attack(player)

	var name_label := Factory.display_label(str(player.get("hero_name", "")), P.CJK_12, P.C_BONE)
	name_label.name = "HeroName"
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_label.clip_text = true
	add_child(name_label)
	_place(name_label, Rect2(4, 96, 118, 19))

	_target_frame = Panel.new()
	_target_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var target_style := StyleBoxFlat.new()
	target_style.bg_color = Color(0, 0, 0, 0)
	target_style.border_color = P.C_MENU_DANGER
	target_style.set_border_width_all(2)
	_target_frame.add_theme_stylebox_override("panel", target_style)
	_target_frame.visible = legal_target
	add_child(_target_frame)
	Factory.set_anchors(_target_frame, 0, 0, 1, 1)


func _add_health(player: Dictionary) -> void:
	var gem := Panel.new()
	gem.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.10, 0.03, 0.03, 0.94)
	style.border_color = P.C_BLOOD
	style.set_border_width_all(2)
	gem.add_theme_stylebox_override("panel", style)
	add_child(gem)
	_place(gem, Rect2(HEALTH_GEM_POS, HEALTH_GEM_SIZE))
	var digits := Factory.cjk_label(str(maxi(0, int(player.get("health", 0)))), P.CJK_24, P.C_MENU_DANGER)
	digits.name = "HealthLabel"
	digits.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	digits.add_theme_constant_override("outline_size", 3)
	digits.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	digits.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	digits.set_anchors_preset(Control.PRESET_FULL_RECT)
	gem.add_child(digits)


func _add_armor(player: Dictionary) -> void:
	var armor := int(player.get("armor", 0))
	if armor > 0 or player.get("equipment", null) is Dictionary:
		_add_combat_badge(armor, Vector2(88, 73), "armor", "Armor", P.C_MANA)


func _add_weapon_attack(player: Dictionary) -> void:
	var equipment: Variant = player.get("equipment", null)
	var attack := int(player.get("temporary_attack", 0)) + (int(equipment.get("attack", 0)) if equipment is Dictionary else 0)
	if attack > 0 or equipment is Dictionary:
		_add_combat_badge(attack, Vector2(6, 73), "attack", "Weapon", P.C_MENU_GOLD)


func _add_combat_badge(value: int, origin: Vector2, icon_id: String, node_prefix: String, tint: Color) -> void:
	var badge := Factory.panel(Color("141019"), tint, 1)
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(badge)
	_place(badge, Rect2(origin, Vector2(32, 18)))
	var icon := Factory.art_rect(A.icon(icon_id), Vector2.ZERO, tint)
	icon.name = node_prefix + "Icon"
	add_child(icon)
	_place(icon, Rect2(origin + Vector2(2, 3), Vector2(11, 12)))
	var digits := Factory.cjk_label(str(value), P.CJK_12, P.C_BONE)
	digits.name = node_prefix + "Label"
	digits.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	digits.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	add_child(digits)
	_place(digits, Rect2(origin + Vector2(12, 0), Vector2(19, 18)))


func _place(control: Control, rect: Rect2) -> void:
	var top_left := rect.position / CARD_SIZE
	var bottom_right := rect.end / CARD_SIZE
	Factory.set_anchors(control, top_left.x, top_left.y, bottom_right.x, bottom_right.y)


func _on_detail_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
		_emit_detail(true)
		get_viewport().set_input_as_handled()
		return
	if (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed) \
	or (event is InputEventScreenTouch and event.pressed):
		_pressed = true
		_detail_held = false
		_press_elapsed = 0.0
		_press_position = _event_position(event)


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
		_emit_detail(false)


func _emit_detail(persistent: bool) -> void:
	detail_requested.emit(_player, "hero:%d" % int(_player.get("index", -1)), persistent)


func _event_position(event: InputEvent) -> Vector2:
	if event is InputEventMouseButton or event is InputEventMouseMotion:
		return event.global_position
	return event.position
