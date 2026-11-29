class_name YXDataLayerTests
extends RefCounted

const DatabaseScript = preload("res://scripts/data/card_database.gd")
const ValidatorScript = preload("res://scripts/data/schema_validator.gd")
const EffectFormatter = preload("res://scripts/ui/effect_formatter.gd")
const AssertScript = preload("res://tests/assert.gd")
const LIBRARY_PATH = "res://data/card_library_v0.1.2.json"

func run() -> int:
	var a = AssertScript.new()
	var db = DatabaseScript.load_from_path(LIBRARY_PATH)
	for message in db.errors:
		print("[DATA ERROR] ", message)
	a.check(db.valid, "v0.1.2 启动校验通过")
	if not db.valid:
		return a.finish()
	print(db.startup_summary())
	print("卡库 SHA256：", FileAccess.get_sha256(LIBRARY_PATH))

	_test_counts(a, db)
	_test_skill_text(a, db)
	_test_minion_text(a, db)
	_test_spell_text(a, db)
	_test_collectible_and_classes(a, db)
	_test_tokens(a, db)
	_test_target_inheritance(a, db)
	_test_coin_modes(a, db)
	_test_raw_preservation(a, db)
	_test_strict_negative_cases(a)
	return a.finish()

func _test_counts(a, db) -> void:
	a.equal(db.heroes.size(), 9, "英雄数量为 9")
	a.equal(db.cards.size(), 294, "卡库含145张随从、147张法术和2张装备")
	a.equal(db.tokens.size(), 20, "内嵌衍生随从数量为20")
	a.equal(db.source_counts.get("total"), 323, "总条目为323")
	a.equal(db.system_cards.size(), 1, "系统牌只有哈气")
	var haqi = db.get_card("sys_haqi")
	a.not_null(haqi, "哈气已内嵌")
	a.equal(haqi.cost, 0, "哈气为 0 费")
	a.check(not haqi.collectible, "哈气不进构筑池")

func _test_skill_text(a, db) -> void:
	var expected := {
		"hero_jisi": "本局限三次，你可以使用X枚杀币，发现敌方牌库中费用为X的牌，将其镜像并洗入你的牌堆。",
		"hero_huangquan": "发现一张你牌库中的随从牌的1/1镜像。每当你使用一张随从牌后，刷新此技能。",
		"hero_xiaoyan": "对所有随从造成1点伤害。",
		"hero_leikesa": "造成2点伤害。如果你本回合使用过两张随从牌，则改为造成4点伤害。",
		"hero_leien": "抉择：召唤一只1/2并具有嘲讽的熊；或召唤一只2/1并具有冲锋的豹。",
		"hero_hulatang": "获得2费，下回合少获得3费。",
		"hero_zhukuli": "为对手召唤一只2/2的狐狸，然后为你召唤一个4/4的白马。",
		"hero_aoruilian": "造成1点伤害，每有一个友方随从，伤害+1。",
	}
	a.equal(db.source_baseline, "v0.1.2", "数据层报告 v0.1.2 基线")
	for hero_id in expected:
		var hero = db.get_hero(str(hero_id))
		a.not_null(hero, "技能文案英雄存在：" + hero_id)
		if hero != null:
			a.equal(str(hero.skill.get("text", "")), str(expected[hero_id]), "技能玩家文本：" + hero_id)


func _test_minion_text(a, db) -> void:
	var minions := 0
	var missing: Array[String] = []
	for card in db.cards.values():
		if card.card_type != "minion" or not card.collectible:
			continue
		minions += 1
		var text := str(card.raw.get("text", "")).strip_edges()
		if text.is_empty():
			missing.append(card.id)
	a.equal(minions, 145, "可收集随从数量为145")
	a.check(missing.is_empty(), "全部可收集随从都有玩家文本，缺失：" + ", ".join(missing))
	a.check(str(db.get_card("min_shizhezhe").raw.get("text", "")).find("战吼") >= 0, "示例随从文本包含战吼描述")

	EffectFormatter.reset_missing_description_report()
	for card in db.cards.values():
		if card.card_type != "minion" or not card.collectible:
			continue
		var details := EffectFormatter.card_details(card)
		a.check(not details.contains("描述缺失"), "详情不是描述缺失：" + card.id)
		a.check(not details.contains("effects") and not details.contains("actions"), "详情不序列化效果结构：" + card.id)
	a.equal(EffectFormatter.missing_description_count, 0, "全量渲染无缺文上报")


func _test_spell_text(a, db) -> void:
	var spells := 0
	var missing: Array[String] = []
	for card in db.cards.values():
		if card.card_type != "spell" or not card.collectible:
			continue
		spells += 1
		if str(card.raw.get("text", "")).strip_edges().is_empty():
			missing.append(card.id)
	a.equal(spells, 145, "147张法术中有145张可构筑")
	a.check(missing.is_empty(), "全部可收集法术都有玩家文本，缺失：" + ", ".join(missing))
	a.equal(str(db.get_card("spl_hunhuo_dianran").raw.get("text", "")), "抉择：召唤一个1/1的魂种；或抽一张牌。", "示例法术文本与法术大全一致")

	EffectFormatter.reset_missing_description_report()
	for card in db.cards.values():
		if card.card_type != "spell" or not card.collectible:
			continue
		var details := EffectFormatter.card_details(card)
		a.check(not details.contains("描述缺失"), "法术详情不是描述缺失：" + card.id)
		a.check(not details.contains("effects") and not details.contains("actions"), "法术详情不序列化效果结构：" + card.id)
	a.equal(EffectFormatter.missing_description_count, 0, "法术全量渲染无缺文上报")


func _test_collectible_and_classes(a, db) -> void:
	var multi = db.get_card("spl_liangbai_jushang")
	a.check(multi.is_multi_class(), "两败俱伤是多职业卡")
	a.check(multi.supports_class("warlock"), "术士可构筑两败俱伤")
	a.check(multi.supports_class("druid"), "德鲁伊可构筑两败俱伤")
	a.check(not multi.supports_class("hunter"), "猎人不可构筑两败俱伤")
	a.check(not db.get_card("equip_siwangzhiyidietie").collectible, "死亡之翼的铁颚本阶段不可收集")
	a.check(not db.get_card("equip_junhengzhijian").collectible, "均衡之剪本阶段不可收集")
	a.check(db.get_card("equip_junhengzhijian").classes == ["neutral"], "均衡之剪属于中立")
	a.check(db.get_card("equip_siwangzhiyidietie").classes == ["warrior"], "死亡之翼的铁颚属于战士")
	for card in db.get_collectible_cards():
		a.check(card.card_type != "equipment", "构筑池排除装备：" + card.id)

func _test_tokens(a, db) -> void:
	var aliases = [
		"hunzhong", "wolf", "imp", "bear_taunt", "panther_charge", "fox", "horse",
		"wolf_4_4_charge", "wolf_3_2_rush", "wolf_2_2", "giant_wolf_6_6",
		"demon_5_5", "demon_3_3",
	]
	for reference in aliases:
		var resolved = db.resolve_token_id(reference)
		a.check(not resolved.is_empty() and db.get_token(resolved) != null, "token 别名有效：" + reference)
	var growth = db.get_token("tok_hunzhong").growth_rule
	a.check(growth.get("retroactive") == true, "已在场的魂种也成长")
	a.equal(growth.get("applies_to"), "all_soul_seeds", "全场魂种一起成长")
	var beast_pool = db.get_random_beast_pool()
	a.check(not beast_pool.is_empty(), "random_beast 随机池非空")
	for card in beast_pool:
		a.check(card.collectible and card.card_type == "minion" and card.tribe == "beast", "野兽池成员合法：" + card.id)

func _test_target_inheritance(a, db) -> void:
	var wind = db.get_card("min_fengyinlong").effects[0].actions[0]
	a.check(wind.target is Dictionary and wind.target.get("scope") == "chosen", "风吟龙继承单个友方龙目标")
	a.equal(wind.target.get("filter"), "friendly_dragon", "风吟龙目标过滤器正确")
	var third = db.get_card("min_sandaihuolongwang").effects[0].actions[0]
	a.check(third.target is Dictionary and third.target.get("scope") == "all", "三代火龙王继承全体目标")
	a.equal(third.target.get("filter"), "friendly_other_dragon", "三代火龙王强化其他龙")
	var light = db.get_card("min_guangzhidihuangzhanlong").effects[0].actions[0]
	a.equal(light.target.get("filter"), "friendly_other_dragon", "光之帝皇战龙强化其他龙")
	a.equal(light.get("health"), 1, "光之帝皇战龙保留 +1 生命")
	var night = db.get_card("min_yesha").effects[0].actions[0]
	a.equal(night.target, "self", "无效果目标的随从动作默认 self")
	var soul_fire = db.get_card("spl_hunhuo_dianran").effects[0].actions[0]
	a.equal(soul_fire.target, "chosen", "无法术效果目标时默认 chosen")
	var hero_bonus = db.get_hero("hero_aoruilian").skill_effects[0].actions[1]
	a.equal(hero_bonus.target, "chosen", "英雄技能动作默认 chosen")
	var hero_passive = db.get_hero("hero_huangquan").effects[0].actions[0]
	a.check(not hero_passive.has("target"), "英雄被动不错误套用技能 chosen")
	var equipment_action = db.get_card("equip_siwangzhiyidietie").effects[0].actions[1]
	a.check(not equipment_action.has("target"), "装备无通用默认 target")

func _test_coin_modes(a, db) -> void:
	var strict = db.get_card("spl_yinhun_zhou").effects[0].actions[1]
	a.equal(strict.get("cap_rule"), "strict_no_overflow", "引魂咒使用严格上限模式")
	a.check(strict.get("strict_no_overflow") == true, "引魂咒显式 strict_no_overflow:true")
	var bounty = db.get_card("min_shangjinfabuyuan").effects[1].actions[0]
	a.equal(bounty.get("cap_rule"), "strict_no_overflow", "通用临时杀币不突破最大上限")
	a.check(bounty.get("strict_no_overflow") == false, "通用临时杀币显式关闭严格模式")
	var haqi = db.get_card("sys_haqi").effects[0].actions[0]
	a.equal(haqi.get("cap_rule"), "allow_overflow", "哈气允许满额临时杀币")
	var star = db.get_hero("hero_jisi")
	a.equal(star.skill_effects[0].x_range, [1, 12], "星祈卡牌 X 范围为 1…12")
	a.equal(star.skill.get("limit", {}).get("count"), 3, "星祈整局限 3 次")

func _test_raw_preservation(a, db) -> void:
	var wind = db.get_card("min_fengyinlong")
	a.equal(wind.raw.effects[0].actions[0].target, "effect_target", "raw 保留 v0.1.2 原始继承标记")
	var sha = FileAccess.get_sha256(LIBRARY_PATH)
	a.equal(sha.length(), 64, "卡库文件可计算 SHA256，供交付比对")

func _test_strict_negative_cases(a) -> void:
	var validator = ValidatorScript.new()
	validator._validate_action({"type": "unregistered_action"}, "test.actions[0]", "test_card", null)
	a.has_error_containing(validator.errors, "未知 action.type：unregistered_action", "未知 action.type 必须报错")
	validator = ValidatorScript.new()
	validator._validate_effect({"trigger": "made_up", "actions": []}, "test.effects[0]", "test_card", "minion", false)
	a.has_error_containing(validator.errors, "未知 trigger：made_up", "未知 trigger 必须报错")
	validator = ValidatorScript.new()
	validator._validate_action({"type": "summon", "token": "missing_token"}, "test.actions[0]", "test_card", null)
	a.has_error_containing(validator.errors, "未知衍生牌引用：missing_token", "未知 token 引用必须报错")
	validator = ValidatorScript.new()
	validator._validate_action({"type": "buff", "target": "effect_target"}, "test.actions[0]", "test_card", null)
	a.has_error_containing(validator.errors, "要求所在效果块提供 target", "无来源的 effect_target 必须报错")
	validator = ValidatorScript.new()
	validator._validate_action({"type": "mark", "duration": "own_next_2_turns"}, "test.actions[0]", "spl_shaoshi_xiuxi", null)
	a.check(validator.errors.is_empty(), "注册表内扩展 duration 正常通过")
	validator = ValidatorScript.new()
	validator._validate_action({"type": "mark", "duration": "made_up_duration"}, "test.actions[0]", "test_card", null)
	a.has_error_containing(validator.errors, "未知 duration：made_up_duration", "未注册 duration 必须报错")
	validator = ValidatorScript.new()
	validator._validate_effect({"trigger": "passive", "actions": [], "custom_script": true}, "test.effects[0]", "min_youlang", "minion", false)
	a.has_error_containing(validator.errors, "此卡不允许特判", "非许可卡牌不得声明 custom_script")
