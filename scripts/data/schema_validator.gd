class_name YXSchemaValidator
extends RefCounted
## 启动期严格校验。未知枚举不会静默跳过，错误包含完整数据路径。

const Vocab = preload("res://scripts/data/effect_vocabulary.gd")
const Aliases = preload("res://scripts/data/token_aliases.gd")

const EXPECTED_COUNTS = {
	"heroes": 10,
	"minions": 146,
	"spells": 147,
	"equipment": 2,
	"tokens": 24,
}

var errors: Array[String] = []
var warnings: Array[String] = []
var _ids: Dictionary = {}
var _token_ids: Dictionary = {}
var _equipment_ids: Dictionary = {}
var _custom_seen: Dictionary = {}

func validate_root(root: Dictionary) -> bool:
	errors.clear()
	warnings.clear()
	_ids.clear()
	_token_ids.clear()
	_equipment_ids.clear()
	_custom_seen.clear()
	if str(root.get("version", "")) != "0.1":
		_error("root.version", "期望内部效果结构版本 0.1")

	# 第一遍：结构与 ID，后续引用校验依赖完整 ID 集。
	for group in EXPECTED_COUNTS:
		var entries = root.get(group, null)
		if not entries is Array:
			_error("root." + group, "必须是数组")
			continue
		if entries.size() != EXPECTED_COUNTS[group]:
			_error("root." + group, "数量应为 %d，实际 %d" % [EXPECTED_COUNTS[group], entries.size()])
		for index in entries.size():
			var path = "%s[%d]" % [group, index]
			if not entries[index] is Dictionary:
				_error(path, "必须是对象")
				continue
			_validate_common(entries[index], group, path)

	# 第二遍：效果、动作和跨实体引用。
	for group in EXPECTED_COUNTS:
		var entries = root.get(group, [])
		if not entries is Array:
			continue
		for index in entries.size():
			if not entries[index] is Dictionary:
				continue
			var entry: Dictionary = entries[index]
			var card_id = str(entry.get("id", ""))
			var path = "%s[%d]" % [group, index]
			if group == "heroes":
				var skill = entry.get("skill", {})
				if skill is Dictionary:
					_validate_effects(skill.get("effects", []), path + ".skill.effects", card_id, "hero", true)
					_validate_limit(skill.get("limit", null), path + ".skill.limit")
				_validate_effects(entry.get("effects", []), path + ".effects", card_id, "hero", false)
			else:
				var card_type = _singular_type(group)
				_validate_effects(entry.get("effects", []), path + ".effects", card_id, card_type, false)
	for card_id in Vocab.CUSTOM_SCRIPT_CARD_IDS:
		if not _custom_seen.has(card_id):
			_error(card_id, "规范要求的 custom_script 标记缺失")
	return errors.is_empty()

func _validate_common(entry: Dictionary, group: String, path: String) -> void:
	var card_id = str(entry.get("id", ""))
	if card_id.is_empty():
		_error(path + ".id", "不能为空")
	elif _ids.has(card_id):
		_error(path + ".id", "重复 ID：" + card_id)
	else:
		_ids[card_id] = group
	if group == "tokens":
		_token_ids[card_id] = true
	elif group == "equipment":
		_equipment_ids[card_id] = true
	if str(entry.get("name", "")).is_empty():
		_error(path + ".name", "不能为空")
	if entry.has("collectible") and not entry["collectible"] is bool:
		_error(path + ".collectible", "必须是布尔值")

	if group == "heroes":
		if not Vocab.CLASSES.has(str(entry.get("cls", ""))):
			_error(path + ".cls", "未知职业")
		if not _is_positive_integer(entry.get("health", null)):
			_error(path + ".health", "必须是正整数")
		if not entry.get("skill", null) is Dictionary:
			_error(path + ".skill", "必须是对象")
		return

	if not _is_nonnegative_integer(entry.get("cost", null)):
		_error(path + ".cost", "必须是非负整数")
	if group != "tokens":
		if not Vocab.RARITIES.has(str(entry.get("rarity", ""))):
			_error(path + ".rarity", "未知品质")
		var classes = entry.get("classes", null)
		if not classes is Array or classes.is_empty():
			_error(path + ".classes", "必须是非空数组")
		else:
			for class_value in classes:
				if Vocab.CLASSES.has(str(class_value)):
					continue
				# 两件装备的职业待补，按裁定保留 TBD 且运行时不可收集。
				if group == "equipment" and class_value == "TBD":
					continue
				_error(path + ".classes", "未知职业：" + str(class_value))
	else:
		if entry.get("collectible", null) != false:
			_error(path + ".collectible", "衍生随从必须 collectible:false")
		if int(entry.get("cost", -1)) != 0:
			_error(path + ".cost", "衍生随从必须为 0 费")

	if group == "minions" or group == "tokens":
		if not Vocab.TRIBES.has(str(entry.get("tribe", ""))):
			_error(path + ".tribe", "未知种族")
		if not _is_nonnegative_integer(entry.get("attack", null)):
			_error(path + ".attack", "必须是非负整数")
		if not _is_positive_integer(entry.get("health", null)):
			_error(path + ".health", "必须是正整数")
	elif group == "spells":
		if not Vocab.SCHOOLS.has(str(entry.get("school", ""))):
			_error(path + ".school", "未知法术派系")
	elif group == "equipment":
		if not _is_nonnegative_integer(entry.get("attack", null)):
			_error(path + ".attack", "必须是非负整数")
		if not _is_positive_integer(entry.get("durability", null)):
			_error(path + ".durability", "必须是正整数")

	var keywords = entry.get("keywords", [])
	if not keywords is Array:
		_error(path + ".keywords", "必须是数组")
	else:
		for keyword in keywords:
			if not Vocab.KEYWORDS.has(str(keyword)):
				_error(path + ".keywords", "未知关键词：" + str(keyword))
	var growth = entry.get("growth_rule", null)
	if growth != null:
		if not growth is Dictionary:
			_error(path + ".growth_rule", "必须是对象")
		elif growth.get("retroactive", null) != true or growth.get("applies_to", "") != "all_soul_seeds":
			_error(path + ".growth_rule", "魂种成长必须应用于全场")

func _validate_effects(effects: Variant, path: String, card_id: String, card_type: String, in_skill: bool) -> void:
	if not effects is Array:
		_error(path, "必须是数组")
		return
	for index in effects.size():
		if not effects[index] is Dictionary:
			_error("%s[%d]" % [path, index], "必须是对象")
			continue
		_validate_effect(effects[index], "%s[%d]" % [path, index], card_id, card_type, in_skill)

func _validate_effect(effect: Dictionary, path: String, card_id: String, card_type: String, in_skill: bool) -> void:
	var trigger = str(effect.get("trigger", ""))
	if not Vocab.is_trigger(trigger):
		_error(path + ".trigger", "未知 trigger：" + trigger)
	var effect_target = effect.get("target", null)
	if effect_target != null:
		_validate_target(effect_target, path + ".target")
	if effect.get("condition", null) != null:
		_validate_condition(effect["condition"], path + ".condition")
	if effect.has("duration") and not Vocab.is_duration(str(effect["duration"])):
		_error(path + ".duration", "未知 duration：" + str(effect["duration"]))
	_validate_limit(effect.get("limit", null), path + ".limit")
	if effect.has("x_range"):
		var values = effect["x_range"]
		if not values is Array or values.size() != 2 or not _is_integer(values[0]) or not _is_integer(values[1]):
			_error(path + ".x_range", "必须是两个整数")
		elif int(values[0]) < 1 or int(values[1]) > 12 or int(values[0]) > int(values[1]):
			_error(path + ".x_range", "范围必须位于 1…12 且递增")
	if effect.has("custom_script"):
		if not effect["custom_script"] is bool:
			_error(path + ".custom_script", "必须是布尔值")
		elif effect["custom_script"]:
			if not Vocab.CUSTOM_SCRIPT_CARD_IDS.has(card_id):
				_error(path + ".custom_script", "此卡不允许特判：" + card_id)
			else:
				_custom_seen[card_id] = true
	_validate_action_array(effect.get("actions", null), path + ".actions", card_id, effect_target)
	if effect.has("else_actions"):
		_validate_action_array(effect["else_actions"], path + ".else_actions", card_id, effect_target)

func _validate_action_array(actions: Variant, path: String, card_id: String, effect_target: Variant) -> void:
	if not actions is Array:
		_error(path, "必须是数组")
		return
	for index in actions.size():
		if not actions[index] is Dictionary:
			_error("%s[%d]" % [path, index], "动作必须是对象")
			continue
		_validate_action(actions[index], "%s[%d]" % [path, index], card_id, effect_target)

func _validate_action(action: Dictionary, path: String, card_id: String, effect_target: Variant) -> void:
	var action_type = str(action.get("type", ""))
	if not Vocab.is_action_type(action_type):
		_error(path + ".type", "未知 action.type：" + action_type)
	if action_type == "on_play_choose_card_add_remaining_options_copy" and card_id != "min_xuedingledemaomao":
		_error(path + ".type", "剩余抉择合并动作只能用于薛定谔的猫")
	if action.has("target"):
		var action_target = action["target"]
		if action_target is String and action_target == "effect_target" and effect_target == null:
			_error(path + ".target", "effect_target 要求所在效果块提供 target")
		elif not (action_target is String and action_target == "effect_target"):
			_validate_target(action_target, path + ".target")
	if action.has("condition_in_action"):
		_validate_condition(action["condition_in_action"], path + ".condition_in_action")
	if action.has("duration") and not Vocab.is_duration(str(action["duration"])):
		_error(path + ".duration", "未知 duration：" + str(action["duration"]))
	if action.has("cap_rule") and not Vocab.CAP_RULES.has(str(action["cap_rule"])):
		_error(path + ".cap_rule", "未知杀币上限模式")
	if action.has("strict_no_overflow") and not action["strict_no_overflow"] is bool:
		_error(path + ".strict_no_overflow", "必须是布尔值")
	if action_type == "borrow_minion" and action.has("turns") and not _is_positive_integer(action["turns"]):
		_error(path + ".turns", "必须是正整数")
	if action_type == "gain_coin" and action.has("kind") and not ["temp", "coin_gain"].has(str(action["kind"])):
		_error(path + ".kind", "未知杀币类型")
	if action_type == "gain_keyword" and not Vocab.KEYWORDS.has(str(action.get("keyword", ""))):
		_error(path + ".keyword", "未知关键词")
	if action_type == "summon":
		var reference = str(action.get("token", ""))
		if reference.is_empty():
			_error(path + ".token", "召唤动作缺少 token")
		elif not Aliases.is_random_pool(reference) and not _token_ids.has(Aliases.resolve(reference)):
			_error(path + ".token", "未知衍生牌引用：" + reference)
		if action.has("side") and not ["own", "enemy"].has(str(action["side"])):
			_error(path + ".side", "side 只能是 own/enemy")
	if action_type == "equip" and not _equipment_ids.has(str(action.get("card", ""))):
		_error(path + ".card", "未知装备引用")
	if action_type == "choose_mode_upgrade":
		if not Vocab.CHOOSE_MODES.has(str(action.get("mode", ""))):
			_error(path + ".mode", "未知抉择升级模式")
		if not Vocab.CHOOSE_SCOPES.has(str(action.get("scope", ""))):
			_error(path + ".scope", "未知抉择升级范围")
	if action_type == "discover" or action_type == "discover_mirror":
		var pool = action.get("pool", null)
		if not pool is Dictionary:
			_error(path + ".pool", "发现动作缺少卡池")
		else:
			if not ["enemy_deck", "own_deck", "collectible"].has(str(pool.get("source", ""))):
				_error(path + ".pool.source", "未知发现来源")
			if pool.has("filter"):
				_validate_pool_filter(pool["filter"], path + ".pool.filter")
		if not ["hand", "own_deck"].has(str(action.get("send", ""))):
			_error(path + ".send", "发现结果只能置入手牌或洗入自己牌库")
	if action.has("send") and action_type != "discover" and action_type != "discover_mirror":
		if not ["hand", "own_discard"].has(str(action["send"])):
			_error(path + ".send", "未知区域")
	if action.has("options"):
		var options = action["options"]
		if not options is Array:
			_error(path + ".options", "必须是数组")
		else:
			for index in options.size():
				var option_path = "%s.options[%d]" % [path, index]
				if options[index] is Array:
					_validate_action_array(options[index], option_path, card_id, effect_target)
				elif options[index] is Dictionary:
					_validate_action(options[index], option_path, card_id, effect_target)
				else:
					_error(option_path, "分支必须是动作或动作数组")
	if action.has("then"):
		_validate_action_array(action["then"], path + ".then", card_id, effect_target)
	if action.has("effect"):
		if not action["effect"] is Dictionary:
			_error(path + ".effect", "嵌套效果必须是对象")
		else:
			_validate_effect(action["effect"], path + ".effect", card_id, "nested", false)

func _validate_condition(condition: Variant, path: String) -> void:
	if not condition is Dictionary:
		_error(path, "必须是对象")
		return
	var condition_type = str(condition.get("type", ""))
	if not Vocab.CONDITION_TYPES.has(condition_type):
		_error(path + ".type", "未知 condition：" + condition_type)
	if condition.has("tribe") and not Vocab.TRIBES.has(str(condition["tribe"])):
		_error(path + ".tribe", "未知种族")

func _validate_target(target: Variant, path: String) -> void:
	if target is String:
		if not Vocab.TARGETS.has(target):
			_error(path, "未知 target：" + target)
		return
	if not target is Dictionary:
		_error(path, "target 必须是字符串或对象")
		return
	if not Vocab.TARGET_SCOPES.has(str(target.get("scope", ""))):
		_error(path + ".scope", "未知目标范围")
	if target.has("filter"):
		_validate_pool_filter(target["filter"], path + ".filter")

func _validate_pool_filter(filter_value: Variant, path: String) -> void:
	if filter_value is String:
		if not Vocab.TARGET_FILTERS.has(filter_value):
			_error(path, "未知过滤器：" + filter_value)
		return
	if not filter_value is Dictionary:
		_error(path, "过滤器必须是字符串或对象")
		return
	for key in filter_value:
		if not ["type", "tribe", "cost", "cost_<=", "attack_<=", "attack_>="].has(str(key)):
			_error(path + "." + str(key), "未知过滤字段")
	if filter_value.has("type") and str(filter_value["type"]) not in ["minion", "spell"]:
		_error(path + ".type", "未知卡牌类型过滤")
	if filter_value.has("tribe") and not Vocab.TRIBES.has(str(filter_value["tribe"])):
		_error(path + ".tribe", "未知种族")

func _validate_limit(limit: Variant, path: String) -> void:
	if limit == null:
		return
	if not limit is Dictionary:
		_error(path, "必须是对象")
		return
	if not Vocab.LIMIT_PERIODS.has(str(limit.get("per", ""))):
		_error(path + ".per", "只能是 turn/game")
	if not _is_positive_integer(limit.get("count", null)):
		_error(path + ".count", "必须是正整数")
	if limit.has("shared_by_name") and not limit["shared_by_name"] is bool:
		_error(path + ".shared_by_name", "必须是布尔值")

func _singular_type(group: String) -> String:
	match group:
		"minions", "tokens": return "minion"
		"spells": return "spell"
		"equipment": return "equipment"
	return group

func _is_integer(value: Variant) -> bool:
	return (value is int or value is float) and float(value) == floor(float(value))

func _is_nonnegative_integer(value: Variant) -> bool:
	return _is_integer(value) and int(value) >= 0

func _is_positive_integer(value: Variant) -> bool:
	return _is_integer(value) and int(value) > 0

func _error(path: String, message: String) -> void:
	errors.append(path + "：" + message)

static func deep_equal(left: Variant, right: Variant) -> bool:
	if left is Dictionary and right is Dictionary:
		if left.size() != right.size():
			return false
		for key in left:
			if not right.has(key) or not deep_equal(left[key], right[key]):
				return false
		return true
	if left is Array and right is Array:
		if left.size() != right.size():
			return false
		for index in left.size():
			if not deep_equal(left[index], right[index]):
				return false
		return true
	return left == right
