extends RefCounted
## 详情区域只显示卡库提供的玩家文本；缺失时上报，绝不序列化效果结构。

const LogLocalization = preload("res://scripts/ui/log_localization.gd")

static var missing_description_count: int = 0
static var _reported_missing: Dictionary = {}


static func reset_missing_description_report() -> void:
	missing_description_count = 0
	_reported_missing.clear()


static func skill_text(skill: Dictionary, hero_id: String) -> String:
	return _player_text(skill, hero_id + ".skill")


static func card_text(def: YXCardDef) -> String:
	if def.id.begins_with("tok_") and not def.raw.has("text"):
		return str(def.growth_rule.get("formula", "衍生随从"))
	return _player_text(def.raw, def.id)


static func card_details(def: YXCardDef) -> String:
	if def == null:
		return "描述缺失"
	var lines: Array[String] = []
	lines.append("%s · %d费" % [def.name, def.cost])
	var class_names: Array[String] = []
	for class_id in def.classes:
		class_names.append(LogLocalization.hero_class_name(str(class_id)))
	lines.append("职业：" + "、".join(class_names))
	if def.card_type == "minion":
		lines.append("随从 · 攻击 %d / 生命 %d" % [def.attack, def.health])
	elif def.card_type == "spell":
		lines.append("法术 · " + LogLocalization.school_name(def.school))
	else:
		lines.append("装备 · 耐久 %d" % def.durability)
	if not def.keywords.is_empty():
		var keywords: Array[String] = []
		for keyword in def.keywords:
			keywords.append(LogLocalization.keyword_name(str(keyword)))
		lines.append("关键词：" + "、".join(keywords))
	lines.append("效果：" + card_text(def))
	return "\n".join(lines)


static func _player_text(raw: Dictionary, owner_id: String) -> String:
	var text := str(raw.get("text", "")).strip_edges()
	if not text.is_empty():
		return text
	_report_missing(owner_id)
	return "描述缺失"


static func _report_missing(owner_id: String) -> void:
	if _reported_missing.has(owner_id):
		return
	_reported_missing[owner_id] = true
	missing_description_count += 1
	print("REPORT missing_text count=%d id=%s" % [missing_description_count, owner_id])
