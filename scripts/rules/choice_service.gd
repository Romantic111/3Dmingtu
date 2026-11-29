class_name YXChoiceService
extends RefCounted
## 抉择分支可用性服务。引擎输出每个分支的 available 与 disabled_reason，
## UI 只负责展示，不自行推断合法性。


var conditions: YXConditionEvaluator
var errors: Array[String] = []


func _init(condition_evaluator: YXConditionEvaluator) -> void:
	conditions = condition_evaluator


func build_options(
	action: Dictionary,
	state: YXGameState,
	owner_index: int,
	context: Dictionary = {}
) -> Array:
	## 输出 choose_one 分支列表：index / available / disabled_reason / option。
	var options: Array = action.get("options", [])
	var result: Array = []
	if not options is Array:
		errors.append("choose_one 的 options 必须是数组")
		return result
	var labels: Array = action.get("option_labels", [])
	var option_requirements: Dictionary = context.get("option_requirements", {})
	for index in options.size():
		var option = options[index]
		var requirement: Variant = null
		var disabled_reason := ""
		if option is Dictionary and option.has("requires"):
			requirement = option["requires"]
			disabled_reason = str(option.get("disabled_reason", ""))
		var context_key := str(index)
		if option_requirements.has(context_key):
			var configured = option_requirements[context_key]
			if configured is Dictionary:
				requirement = configured.get("condition", null)
				disabled_reason = str(configured.get("reason", disabled_reason))
		var available := true
		if requirement != null:
			available = conditions.evaluate(requirement, state, owner_index, context.get("source", null), context)
			if conditions.errors.size() > 0:
				errors.append_array(conditions.errors)
				conditions.errors.clear()
			if not available and disabled_reason.is_empty():
				disabled_reason = "分支条件不满足"
		result.append({
			"index": index,
			"label": str(labels[index]) if index < labels.size() else "选择此效果",
			"available": available,
			"disabled_reason": "" if available else disabled_reason,
			"option": option,
		})
	return result


func has_available(options: Array) -> bool:
	for option in options:
		if option is Dictionary and bool(option.get("available", false)):
			return true
	return false
