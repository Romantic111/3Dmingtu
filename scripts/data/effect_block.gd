class_name YXEffectBlock
extends Resource
## 对应规范的效果块：trigger/condition/target/actions/duration/limit。
## raw 保留原始数据；actions 与 else_actions 保存 target 继承后的规范化副本。

var owner_id: String = ""
var owner_type: String = ""
var in_skill: bool = false
var trigger: String = ""
var condition: Variant = null
var target: Variant = null
var actions: Array = []
var else_actions: Array = []
var duration: String = ""
var limit: Dictionary = {}
var x_range: Array = []
var custom_script: bool = false
var raw: Dictionary = {}

static func from_dict(data: Dictionary, card_id: String, card_type: String, skill_effect: bool = false) -> YXEffectBlock:
	var block = YXEffectBlock.new()
	block.owner_id = card_id
	block.owner_type = card_type
	block.in_skill = skill_effect
	block.raw = data.duplicate(true)
	block.trigger = str(data.get("trigger", ""))
	block.condition = data.get("condition", null)
	block.target = data.get("target", null)
	block.duration = str(data.get("duration", ""))
	block.limit = data.get("limit", {}).duplicate(true)
	block.x_range = []
	for value in data.get("x_range", []):
		block.x_range.append(int(value))
	block.custom_script = bool(data.get("custom_script", false))
	var effect_target = data.get("target", null)
	for action in data.get("actions", []):
		block.actions.append(normalize_action(action, effect_target, card_id, card_type, skill_effect))
	for action in data.get("else_actions", []):
		block.else_actions.append(normalize_action(action, effect_target, card_id, card_type, skill_effect))
	return block

static func normalize_action(action: Dictionary, effect_target: Variant, card_id: String, card_type: String, skill_effect: bool) -> Dictionary:
	var result = action.duplicate(true)
	# v0.1.1：effect_target 是显式继承；未写 target 时按同一规则继承。
	var action_target = result.get("target", null)
	if action_target is String and action_target == "effect_target":
		result["target"] = _duplicate_variant(effect_target)
	elif not result.has("target") and effect_target != null:
		result["target"] = _duplicate_variant(effect_target)
	elif not result.has("target"):
		# 裁定：随从默认 self；法术/技能默认 chosen。装备与英雄被动保留 null。
		if card_type == "minion":
			result["target"] = "self"
		elif card_type == "spell" or skill_effect:
			result["target"] = "chosen"

	# 引魂咒是临时杀币严格上限例外；其余临时杀币默认允许满额溢出。
	if result.get("type", "") == "gain_coin" and result.get("kind", "") == "temp":
		if card_id == "spl_yinhun_zhou":
			result["cap_rule"] = "strict_no_overflow"
			result["strict_no_overflow"] = true
		elif not result.has("cap_rule"):
			result["cap_rule"] = "strict_no_overflow"
			result["strict_no_overflow"] = false

	# 嵌套动作仍继承同一个效果块 target。
	if result.has("options") and result["options"] is Array:
		var normalized_options: Array = []
		for option in result["options"]:
			if option is Array:
				var option_actions: Array = []
				for nested in option:
					option_actions.append(normalize_action(nested, effect_target, card_id, card_type, skill_effect))
				normalized_options.append(option_actions)
			elif option is Dictionary:
				normalized_options.append(normalize_action(option, effect_target, card_id, card_type, skill_effect))
		result["options"] = normalized_options
	if result.get("then", null) is Array:
		var then_actions: Array = []
		for nested in result["then"]:
			then_actions.append(normalize_action(nested, effect_target, card_id, card_type, skill_effect))
		result["then"] = then_actions
	if result.get("effect", null) is Dictionary:
		var nested_effect = result["effect"].duplicate(true)
		var nested_actions: Array = []
		for nested in nested_effect.get("actions", []):
			nested_actions.append(normalize_action(nested, effect_target, card_id, card_type, skill_effect))
		nested_effect["actions"] = nested_actions
		result["effect"] = nested_effect
	return result

static func _duplicate_variant(value: Variant) -> Variant:
	if value is Dictionary or value is Array:
		return value.duplicate(true)
	return value
