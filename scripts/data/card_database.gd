class_name YXCardDatabase
extends RefCounted
## 数据层唯一入口。读取外部卡库，衍生随从与内嵌定义交叉校验。

const CardDefScript = preload("res://scripts/data/card_def.gd")
const HeroDefScript = preload("res://scripts/data/hero_def.gd")
const ValidatorScript = preload("res://scripts/data/schema_validator.gd")
const TokenCatalog = preload("res://scripts/data/token_catalog.gd")
const TokenAliases = preload("res://scripts/data/token_aliases.gd")
const SystemCards = preload("res://scripts/data/system_cards.gd")

var cards: Dictionary = {}
var heroes: Dictionary = {}
var tokens: Dictionary = {}
var system_cards: Dictionary = {}
var errors: Array[String] = []
var warnings: Array[String] = []
var valid: bool = false
var source_path: String = ""
var source_baseline: String = "v0.1.2"
var source_counts: Dictionary = {}

static func load_from_path(path: String) -> YXCardDatabase:
	var db = YXCardDatabase.new()
	db.source_path = path
	if not FileAccess.file_exists(path):
		db.errors.append("卡库文件不存在：" + path)
		return db
	var text = FileAccess.get_file_as_string(path)
	var json = JSON.new()
	var parse_result = json.parse(text)
	if parse_result != OK:
		db.errors.append("JSON 解析失败：第 %d 行，%s" % [json.get_error_line(), json.get_error_message()])
		return db
	if not json.data is Dictionary:
		db.errors.append("卡库根节点必须是对象")
		return db
	var root: Dictionary = json.data
	var validator = ValidatorScript.new()
	validator.validate_root(root)
	db.errors.append_array(validator.errors)
	db.warnings.append_array(validator.warnings)
	if not db.errors.is_empty():
		return db
	db._build(root)
	return db

func _build(root: Dictionary) -> void:
	# 内嵌 token 与交付 JSON 逐字段比对，防止复制后发生语义漂移。
	var raw_tokens: Dictionary = {}
	for raw_token in root.get("tokens", []):
		raw_tokens[raw_token["id"]] = raw_token
	for raw_token in TokenCatalog.TOKEN_DEFS:
		var token_id = raw_token["id"]
		if not raw_tokens.has(token_id):
			errors.append("内嵌 token 在 JSON 中缺失：" + token_id)
			continue
		if not ValidatorScript.deep_equal(raw_token, raw_tokens[token_id]):
			errors.append("内嵌 token 与 JSON 语义不一致：" + token_id)
		tokens[token_id] = CardDefScript.from_dict(raw_token, "minion", true)
	if not errors.is_empty():
		return

	for raw_hero in root.get("heroes", []):
		var hero = HeroDefScript.from_dict(raw_hero)
		heroes[hero.id] = hero
	for group in ["minions", "spells", "equipment"]:
		var card_type = "minion" if group == "minions" else ("spell" if group == "spells" else "equipment")
		for raw_card in root.get(group, []):
			# 用户裁定：两件装备本阶段不进构筑池，但不修改原 JSON。
			var card = CardDefScript.from_dict(raw_card, card_type, group == "equipment")
			cards[card.id] = card
	var haqi = CardDefScript.from_dict(SystemCards.HAQI, "spell", true)
	system_cards[haqi.id] = haqi
	source_counts = {
		"heroes": heroes.size(),
		"minions": root["minions"].size(),
		"spells": root["spells"].size(),
		"equipment": root["equipment"].size(),
		"tokens": tokens.size(),
		"total": heroes.size() + cards.size() + tokens.size(),
	}
	valid = errors.is_empty()

func get_card(card_id: String) -> YXCardDef:
	if cards.has(card_id):
		return cards[card_id]
	if tokens.has(card_id):
		return tokens[card_id]
	if system_cards.has(card_id):
		return system_cards[card_id]
	return null

func get_hero(hero_id: String) -> YXHeroDef:
	return heroes.get(hero_id, null)

func get_token(token_id: String) -> YXCardDef:
	return tokens.get(token_id, null)

func resolve_token_id(reference: String) -> String:
	var resolved = TokenAliases.resolve(reference)
	return resolved if tokens.has(resolved) else ""

func is_random_pool(reference: String) -> bool:
	return TokenAliases.is_random_pool(reference)

func get_collectible_cards() -> Array[YXCardDef]:
	var result: Array[YXCardDef] = []
	for card in cards.values():
		if card.collectible:
			result.append(card)
	result.sort_custom(func(a, b): return a.id < b.id)
	return result

func get_random_beast_pool() -> Array[YXCardDef]:
	var result: Array[YXCardDef] = []
	for card in get_collectible_cards():
		if card.card_type == "minion" and card.tribe == "beast":
			result.append(card)
	return result

func startup_summary() -> String:
	if not valid:
		return "数据层校验失败：%d 个错误" % errors.size()
	return "%s 加载成功：%d 英雄 / %d 随从 / %d 法术 / %d 装备 / %d 衍生，共 %d 条；另有系统牌哈气" % [
		source_baseline, source_counts.get("heroes", 0), source_counts.get("minions", 0),
		source_counts.get("spells", 0), source_counts.get("equipment", 0),
		source_counts.get("tokens", 0), source_counts.get("total", 0),
	]
