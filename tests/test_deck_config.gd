class_name YXDeckConfigTests
extends RefCounted
## 里程碑 4 · 任务 23：外部预组卡组配置加载与校验测试（无 UI）。

const DatabaseScript = preload("res://scripts/data/card_database.gd")
const DeckConfigScript = preload("res://scripts/services/deck_config_service.gd")
const AssertScript = preload("res://tests/assert.gd")
const LIBRARY_PATH = "res://data/card_library_v0.1.2.json"
const DECKS_PATH = "res://data/decks.json"
const TMP_LEGENDARY_PATH = "user://test_legendary_rule.json"


func run() -> int:
	var a = AssertScript.new()
	var db = DatabaseScript.load_from_path(LIBRARY_PATH)
	a.check(db.valid, "卡组测试依赖数据层校验通过")
	if not db.valid:
		return a.finish()

	var decks = DeckConfigScript.load_from_path(DECKS_PATH, db)
	a.check(decks.valid, "预组配置校验通过：" + ", ".join(decks.errors))
	if not decks.valid:
		return a.finish()

	_test_deck_count_and_compliance(a, decks, db)
	_test_legendary_rule(a, db)
	_test_hero_filter(a, decks, db)
	_test_priest_presets(a, decks, db)
	_test_reject_bad_files(a, db)
	return a.finish()


func _test_deck_count_and_compliance(a, decks, db) -> void:
	a.equal(decks.decks.size(), 11, "十位英雄共有十一套预组")
	var all_ids: Array = []
	for hero in db.heroes.values():
		all_ids.append(hero.id)
	for deck_id in decks.decks:
		var deck = decks.get_deck(deck_id)
		var cards: Array = deck["cards"]
		a.equal(cards.size(), 30, deck_id + " 恰好 30 张")
		a.check(all_ids.has(deck["hero_id"]), deck_id + " 英雄 id 合法")

		var name_counts: Dictionary = {}
		var legendary_names: Dictionary = {}
		for card_id in cards:
			name_counts[card_id] = int(name_counts.get(card_id, 0)) + 1
			var def = db.get_card(card_id)
			a.not_null(def, deck_id + " 卡牌 " + card_id + " 存在")
			if def != null:
				a.check(def.collectible, deck_id + " 卡牌 " + card_id + " 可收集")
				a.check(def.supports_class(deck["hero_class"]), deck_id + " 卡牌 " + card_id + " 职业匹配")
				if def.rarity == "legendary":
					legendary_names[card_id] = true
		var max_dup := 0
		for cid in name_counts:
			max_dup = max(max_dup, int(name_counts[cid]))
		a.check(max_dup <= 2, deck_id + " 同名 ≤ 2（实际 %d）" % max_dup)
		var legendary_names_ok := true
		for cid in legendary_names:
			if int(name_counts.get(cid, 0)) > 1:
				legendary_names_ok = false
		a.check(legendary_names_ok, deck_id + " 同名传说 ≤ 1")


func _test_legendary_rule(a, db) -> void:
	## 传说按“同名限 1”校验：不同名传说可各带 1 张，总数不限。
	var base_decks = DeckConfigScript.load_from_path(DECKS_PATH, db)
	var base_cards: Array = base_decks.get_cards("deck_jisi")
	var legendaries: Array = []
	for def in db.get_collectible_cards():
		if def.rarity == "legendary" and def.supports_class("warlock"):
			legendaries.append(def.id)
		if legendaries.size() == 3:
			break
	a.equal(legendaries.size(), 3, "同职业可用传说 ≥ 3 张")

	var three := _deck_with_legendaries(base_cards, legendaries, db)
	a.equal(three.size(), 30, "三传说测试卡组恰好 30 张")
	_write_deck_file(three, "legend_ok")
	var ok_service = DeckConfigScript.load_from_path(TMP_LEGENDARY_PATH, db)
	a.check(ok_service.valid, "三种不同名传说各 1 张合法：" + ", ".join(ok_service.errors))
	var total_cap_error := false
	for msg in ok_service.errors:
		if str(msg).contains("传说超过"):
			total_cap_error = true
	a.check(not total_cap_error, "已取消传说总数限制")

	var same := _deck_with_legendaries(base_cards, [legendaries[0], legendaries[0]], db)
	_write_deck_file(same, "legend_dup")
	var bad_service = DeckConfigScript.load_from_path(TMP_LEGENDARY_PATH, db)
	a.check(not bad_service.valid, "同名传说 ×2 被拒绝")
	var has_name_error := false
	for msg in bad_service.errors:
		if str(msg).contains("同名传说卡只能带1张"):
			has_name_error = true
	a.check(has_name_error, "错误文案为“同名传说卡只能带1张”")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TMP_LEGENDARY_PATH))


func _deck_with_legendaries(base_cards: Array, legendary_ids: Array, db) -> Array:
	## 以预组为底，剔除原有传说，再放入指定传说，保持 30 张。
	var chosen := {}
	for card_id in legendary_ids:
		chosen[str(card_id)] = true
	var result: Array = []
	for card_id in base_cards:
		var def = db.get_card(str(card_id))
		if def.rarity == "legendary":
			continue
		result.append(str(card_id))
	var target := DeckConfigScript.DECK_SIZE - legendary_ids.size()
	while result.size() > target:
		result.pop_back()
	for card_id in legendary_ids:
		result.append(str(card_id))
	return result


func _write_deck_file(cards: Array, deck_id: String) -> void:
	var counts := {}
	for card_id in cards:
		counts[card_id] = int(counts.get(card_id, 0)) + 1
	var root := {
		"version": "1.0",
		"source_baseline": "v0.1.2",
		"decks": [{
			"id": deck_id,
			"name": "传说规则测试",
			"hero_id": "hero_jisi",
			"hero_class": "warlock",
			"cards": counts,
		}],
	}
	var f := FileAccess.open(TMP_LEGENDARY_PATH, FileAccess.WRITE)
	f.store_string(JSON.stringify(root))
	f.close()


func _test_hero_filter(a, decks, db) -> void:
	for hero in db.heroes.values():
		var ids: Array = decks.get_decks_for_hero(hero.id)
		a.check(ids.size() >= 1, "英雄 %s 至少有 1 套可用预组" % hero.id)
	var overview: Array = decks.list_decks()
	a.equal(overview.size(), 11, "概览列表含十一套预组")
	a.check(overview[0] is Dictionary, "概览条目为纯字典")


func _test_priest_presets(a, decks, db: YXCardDatabase) -> void:
	a.equal(decks.get_decks_for_hero("hero_feitong"), ["deck_feitong", "deck_feitong_shadow"], "绯瞳有两套可选预组")
	for entry in [["deck_feitong", false], ["deck_feitong_shadow", true]]:
		var cards: Array = decks.get_cards(entry[0])
		var profile := DeckConfigScript.priest_spell_profile("priest", cards, db)
		a.equal(profile["holy"], not entry[1], str(entry[0]) + " 神圣派系状态匹配")
		a.equal(profile["shadow"], entry[1], str(entry[0]) + " 暗影派系状态匹配")
		var match_controller := YXMatchController.new(db)
		var started := match_controller.start_match(["hero_feitong", "hero_feitong"], [cards, cards], 1129, 0, false)
		a.check(started, str(entry[0]) + " 可进入对局")
		if started:
			a.equal(match_controller.state.players[0].shadow_priest, entry[1], str(entry[0]) + " 开局转换与构筑状态一致")


func _test_reject_bad_files(a, db) -> void:
	# 空根 / 缺卡等非法配置必须被拒绝，证明校验不是摆设。
	var tmp := "res://data/_tmp_bad_decks.json"
	var bad = {
		"decks": [{
			"id": "bad_1", "name": "非法", "hero_id": "hero_jisi",
			"cards": {"min_youlang": 1},
		}]
	}
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	f.store_string(JSON.stringify(bad))
	f.close()

	var loaded = DeckConfigScript.load_from_path(tmp, db)
	a.check(not loaded.valid, "张数不足 30 的卡组被拒绝")
	var has_size_error := false
	for msg in loaded.errors:
		if msg.contains("张数不是 30"):
			has_size_error = true
	a.check(has_size_error, "错误信息指明张数问题")

	DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp))
