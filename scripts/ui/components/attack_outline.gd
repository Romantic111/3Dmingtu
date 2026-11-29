extends Control
## 可攻击功能色：2px 亮绿框与轻微呼吸，不用于装饰辉光。

const P = preload("res://scripts/ui/px_theme.gd")

var _ready_to_attack: bool = false
var _elapsed: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = _ready_to_attack


func set_ready(value: bool) -> void:
	_ready_to_attack = value
	visible = value
	if not value:
		position = Vector2.ZERO
		modulate.a = 1.0
	queue_redraw()


func _process(delta: float) -> void:
	if not _ready_to_attack:
		return
	_elapsed += delta
	position.y = sin(_elapsed * 2.8) * 1.5
	modulate.a = 0.84 + sin(_elapsed * 3.6) * 0.16


func _draw() -> void:
	if _ready_to_attack:
		draw_rect(Rect2(Vector2.ONE, size - Vector2(2, 2)), P.C_ATTACK_READY, false, 2.0)
