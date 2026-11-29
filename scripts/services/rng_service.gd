class_name YXRngService
extends RefCounted
## 权威随机数服务：全局唯一入口，支持种子注入，测试可复现。
## 规则引擎不得直接 new RandomNumberGenerator，必须通过本服务获取随机结果。

var _rng := RandomNumberGenerator.new()
var seed_value: int = 0
var step_count: int = 0


func set_seed(value: int) -> void:
	## 注入种子并重置步数计数；每次注入都从头开始可复现序列。
	seed_value = value
	step_count = 0
	_rng.seed = value


func next_int(min_value: int, max_value: int) -> int:
	## 返回 [min_value, max_value] 闭区间随机整数。
	assert(min_value <= max_value, "随机区间非法")
	step_count += 1
	return _rng.randi_range(min_value, max_value)


func pick(options: Array) -> Variant:
	## 从数组随机取一项；空数组返回 null。
	if options.is_empty():
		return null
	return options[next_int(0, options.size() - 1)]


func shuffle(values: Array) -> Array:
	## 权威洗牌；输入数组不会被修改，返回新数组。
	var result := values.duplicate()
	for index in range(result.size() - 1, 0, -1):
		var swap_index := next_int(0, index)
		var tmp = result[index]
		result[index] = result[swap_index]
		result[swap_index] = tmp
	return result


func coin_flip() -> bool:
	## 等概率布尔随机。
	return next_int(0, 1) == 1


func current_step() -> int:
	## 返回已消耗的随机步数，供日志 rng_step 字段使用。
	return step_count
