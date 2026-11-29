class_name YXDeckConfigService
extends RefCounted
## 外部预组卡组配置服务。
##
## 预组卡组写死在 data/decks.json，不在代码里硬编码；本服务负责加载 + 严格校验：
## - 每套恰好 30 张；
## - 同名卡 ≤ 2；同名传说 ≤ 1（不同名传说各可带 1 张，数量不限）；
## - 所有卡 id 存在于卡库且可收集；
## - 卡组职业与其 hero_id 的英雄职业匹配（或中立卡）。
##
## 纯逻辑 RefCounted，不引用 Node / Control。

const DECK_SIZE := 30
const MAX_SAME_NAME := 2
const DEFAULT_PATH := "res://data/decks.json"

var decks: Dictionary = {}   # deck_id -> {id, name, hero_id, hero_class, cards:Array[String]}
var errors: Array[String] = []
var valid: bool = false
var source_path: String = ""


static func load_from_path(path: String, db: YXCardDatabase) -> YXDeckConfigService:
	var service := YXDeckConfigService.new()
	service.source_path = path
	service._load(path, db)
	return service


static func validate_decks(raw_decks: Array, db: YXCardDatabase) -> YXDeckConfigService:
	var service := YXDeckConfigService.new()
	service._load_decks(raw_decks, db)
	return service


func _load(path: String, db: YXCardDatabase) -> void:
	if db == null or not db.valid:
		errors.append("卡组配置需要校验通过的数据层")
		return
	if not FileAccess.file_exists(path):
		errors.append("卡组配置文件不存在：" + path)
		return
	var text := FileAccess.get_file_as_string(path)
	var json := JSON.new()
	if json.parse(text) != OK:
		errors.append("卡组 JSON 解析失败：第 %d 行 %s" % [json.get_error_line(), json.get_error_message()])
		return
	if not json.data is Dictionary:
		errors.append("卡组配置根节点必须是对象")
		return
	var root: Dictionary = json.data
	var raw_decks: Variant = root.get("decks", [])
	if not raw_decks is Array:
		errors.append("卡组列表必须是数组")
		return
	_load_decks(raw_decks, db)


func _load_decks(raw_decks: Array, db: YXCardDatabase) -> void:
	if db == null or not db.valid:
		errors.append("卡组配置需要校验通过的数据层")
		return
	if raw_decks.is_empty():
		errors.append("卡组配置不含任何预组")
		return
	for raw in raw_decks:
		_parse_deck(raw, db)

	valid = errors.is_empty()


func _parse_deck(raw: Variant, db: YXCardDatabase) -> void:
	if not raw is Dictionary:
		errors.append("卡组条目必须是对象")
		return
	var deck_id := str(raw.get("id", ""))
	if deck_id.is_empty():
		errors.append("卡组缺少 id")
		return
	if decks.has(deck_id):
		errors.append("卡组 id 重复：" + deck_id)
		return
	var hero_id := str(raw.get("hero_id", ""))
	var hero := db.get_hero(hero_id)
	if hero == null:
		errors.append("卡组 %s 的英雄不存在：%s" % [deck_id, hero_id])
		return
	var hero_class := hero.hero_class

	var raw_cards: Dictionary = raw.get("cards", {})
	if raw_cards.is_empty():
		errors.append("卡组 %s 没有卡" % deck_id)
		return
	var previous_errors := errors.size()
	var expanded: Array[String] = []
	var name_counts: Dictionary = {}
	for card_id in raw_cards.keys():
		var def := db.get_card(str(card_id))
		if def == null:
			errors.append("卡组 %s 含未知卡牌：%s" % [deck_id, str(card_id)])
			continue
		if not def.collectible:
			errors.append("卡组 %s 含不可收集卡：%s" % [deck_id, str(card_id)])
			continue
		var count := int(raw_cards[card_id])
		if count <= 0:
			errors.append("卡组 %s 卡牌数量非法：%s x %d" % [deck_id, str(card_id), count])
			continue
		if count > MAX_SAME_NAME:
			errors.append("卡组 %s 同名超过 %d：%s x %d" % [deck_id, MAX_SAME_NAME, str(card_id), count])
			continue
		if not def.supports_class(hero_class):
			errors.append("卡组 %s 卡牌 %s 不属于职业 %s" % [deck_id, str(card_id), hero_class])
			continue
		# 传说限“同名 1 张”，不同名传说互不影响。
		if def.rarity == "legendary" and count > 1:
			errors.append("卡组 %s 同名传说卡只能带1张：%s ×%d" % [deck_id, def.name, count])
			continue
		for _i in count:
			expanded.append(str(card_id))

	if expanded.size() != DECK_SIZE:
		errors.append("卡组 %s 张数不是 %d：实际 %d" % [deck_id, DECK_SIZE, expanded.size()])
		return
	if errors.size() != previous_errors:
		return

	var profile := priest_spell_profile(hero_class, expanded, db)
	var restriction := priest_spell_error(profile)
	if not restriction.is_empty():
		errors.append("卡组 %s %s" % [deck_id, restriction])
		return
	decks[deck_id] = {
		"id": deck_id,
		"name": str(raw.get("name", deck_id)),
		"hero_id": hero_id,
		"hero_class": hero_class,
		"shadow_priest": profile["shadow"],
		"cards": expanded,
	}


func get_deck(deck_id: String) -> Dictionary:
	return decks.get(deck_id, {})


func get_cards(deck_id: String) -> Array:
	## 返回卡 id 数组副本，供 start_match 使用。
	var deck: Dictionary = get_deck(deck_id)
	var cards: Array = deck.get("cards", [])
	return cards.duplicate()


func get_decks_for_hero(hero_id: String) -> Array:
	## 返回该英雄可使用的预组 id 列表。
	var result: Array = []
	for deck_id in decks:
		if str(decks[deck_id].get("hero_id", "")) == hero_id:
			result.append(deck_id)
	result.sort()
	return result


func list_decks() -> Array:
	## 概览列表，供开局界面渲染（纯字典，不含引擎对象）。
	var result: Array = []
	for deck_id in decks:
		var deck: Dictionary = decks[deck_id]
		result.append({
			"id": deck_id,
			"name": deck.get("name", deck_id),
			"hero_id": deck.get("hero_id", ""),
			"hero_class": deck.get("hero_class", ""),
			"shadow_priest": deck.get("shadow_priest", false),
			"card_count": (deck.get("cards", []) as Array).size(),
		})
	result.sort_custom(func(a, b): return str(a["id"]) < str(b["id"]))
	return result


static func priest_spell_profile(hero_class: String, cards: Array, db: YXCardDatabase) -> Dictionary:
	var profile := {"shadow": false, "holy": false}
	if hero_class != "priest":
		return profile
	for id in cards:
		var def := db.get_card(str(id))
		if def == null or def.card_type != "spell":
			continue
		if def.school == "shadow" or def.school == "holy":
			profile[def.school] = true
	return profile


static func priest_spell_error(profile: Dictionary) -> String:
	return "暗牧卡组不能携带神圣法术，请移除神圣或暗影法术" if profile["shadow"] and profile["holy"] else ""
