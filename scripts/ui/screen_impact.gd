extends Node
## 落地冲击只修改 Camera2D.offset；不使用引擎全局时间缩放，也不锁输入。

const T = preload("res://scripts/ui/interaction_tuning.gd")

var camera: Camera2D = null
var _elapsed: float = 0.0
var _active: bool = false
var impact_count: int = 0


func _process(delta: float) -> void:
	if not _active:
		return
	_elapsed += delta
	if camera == null or not is_instance_valid(camera) or _elapsed >= T.CAMERA_SHAKE_SECONDS:
		_stop()
		return
	var strength := 1.0 - _elapsed / T.CAMERA_SHAKE_SECONDS
	var phase := _elapsed * T.CAMERA_SHAKE_FREQUENCY
	camera.offset = (Vector2(sin(phase), cos(phase * 1.27)) * T.CAMERA_SHAKE_AMPLITUDE_PIXELS * strength).limit_length(T.CAMERA_SHAKE_AMPLITUDE_PIXELS)


func shake() -> void:
	_elapsed = 0.0
	_active = true
	impact_count += 1


func _stop() -> void:
	_active = false
	_elapsed = 0.0
	if camera != null and is_instance_valid(camera):
		camera.offset = Vector2.ZERO
