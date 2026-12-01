extends RefCounted
## 战斗日志的 UI 显示翻译；不修改引擎 JSONL 字段或内容。

const PHASE_NAMES := {
	"": "对局设置",
	"ready": "准备阶段",
	"mulligan": "起手调度",
	"start": "开始阶段",
	"draw": "抽牌阶段",
	"main": "主要阶段",
	"end": "结束阶段",
	"cleanup": "清除阶段",
}

const CLASS_NAMES := {
	"neutral": "中立",
	"druid": "德鲁伊",
	"hunter": "猎人",
	"warrior": "战士",
	"priest": "牧师",
	"mage": "法师",
	"rogue": "盗贼",
	"shaman": "萨满",
	"ranger": "游侠",
	"warlock": "术士",
}

const KEYWORD_NAMES := {
	"counterspell": "反制",
	"silence": "沉默",
	"choose_one": "抉择",
	"charge": "冲锋",
	"taunt": "嘲讽",
	"rush": "突袭",
	"stealth": "潜行",
	"flying": "飞行",
	"frozen": "冻结",
	"reborn": "复生",
	"deathrattle": "亡语",
	"windfury": "风怒",
	"random_minion_attack": "随机攻击随从",
	"corrupt": "腐蚀",
	"secret": "奥秘",
	"quest": "任务",
	"questline": "任务线",
	"sidequest": "支线任务",
	"twinspell": "双生法术",
	"cast_when_drawn": "抽到时施放",
	"trample": "践踏",
	"elusive": "扰魔",
	"battlecry": "战吼",
}

const EVENT_NAMES := {
	"atomic_begin": "原子结算开始",
	"atomic_end": "原子结算结束",
	"match_start": "对局开始",
	"deck_shuffle": "牌库洗牌",
	"draw_card": "抽牌",
	"card_created": "获得卡牌",
	"phase_enter": "进入阶段",
	"fatigue": "疲劳伤害",
	"hand_overflow": "手牌溢出",
	"temp_coins_cleared": "回合清除",
	"card_played": "打出卡牌",
	"card_rule_triggered": "卡牌效果触发",
	"death_choice": "亡语选择",
	"on_draw": "抽到时施放",
	"hero_power_used": "使用英雄技能",
	"attack_declared": "宣告攻击",
	"stealth_removed": "潜行解除",
	"hero_damaged": "英雄受伤",
	"minion_damaged": "随从受伤",
	"summon_failed": "召唤失败",
	"minion_summoned": "召唤随从",
	"minion_buffed": "随从增益",
	"armor_gained": "获得护甲",
	"minion_frozen": "随从冻结",
	"coins_gained": "获得杀币",
	"trigger_settled": "效果结算",
	"minion_removed": "随从移除",
	"minion_reborn": "随从复生",
	"minion_died": "随从死亡",
	"on_play": "出牌触发",
	"after_play_minion": "打出随从后",
	"opponent_play_card": "对手出牌",
	"hero_power": "英雄技能",
	"battlecry": "战吼",
	"deathrattle": "亡语",
	"on_attack_minion": "攻击随从",
	"on_friendly_kill_marked": "友方消灭标记目标",
	"passive": "被动效果",
}

const ACTION_NAMES := {
	"begin": "开始",
	"end": "结束",
	"shuffle_deck": "洗混牌库",
	"grant_haqi": "获得【哈气】",
	"enter_phase": "进入阶段",
	"clear_temp_coins": "清除临时杀币",
	"play_spell": "使用法术",
	"play_secret": "布置隐藏效果",
	"resolve_card_rule": "结算卡牌效果",
	"offer_death_choice": "选择亡语效果",
	"mirror_summon": "召唤镜像",
	"use_hero_power": "使用英雄技能",
	"minion_attack": "发起攻击",
	"hero_attack": "英雄发起攻击",
	"attack_breaks_stealth": "攻击后失去潜行",
	"slot_occupied": "战场位置已被占用",
	"board_full": "战场满员，召唤失败",
	"trigger_dispatch": "触发效果",
	"effect_settlement": "效果结算完成",
	"remove_bypasses_death": "移除，不触发亡语与复生",
}

const SOURCE_NAMES := {
	"system": "系统",
	"effect": "卡牌效果",
	"choice": "抉择",
}

const TRIGGER_NAMES := {
	"on_play": "出牌效果",
	"after_play_minion": "打出随从后效果",
	"opponent_play_card": "对手出牌效果",
	"hero_power": "英雄技能",
	"battlecry": "战吼",
	"deathrattle": "亡语",
	"on_attack_minion": "攻击随从效果",
	"on_friendly_kill_marked": "消灭标记目标效果",
	"passive": "被动效果",
}


static func catalog_from_database(database: YXCardDatabase) -> Dictionary:
	var catalog := {}
	if database == null:
		return catalog
	for group in [database.cards, database.tokens, database.system_cards, database.heroes]:
		for entry_id in group:
			catalog[str(entry_id)] = str(group[entry_id].name)
	return catalog


static func phase_name(phase: String) -> String:
	return str(PHASE_NAMES.get(phase, phase))


static func keyword_name(keyword: String) -> String:
	return str(KEYWORD_NAMES.get(keyword, keyword))


static func hero_class_name(class_id: String) -> String:
	return str(CLASS_NAMES.get(class_id, class_id))


static func build_name_index(entries: Array, catalog: Dictionary) -> Dictionary:
	var instances := {}
	for entry in entries:
		if not entry is Dictionary:
			continue
		var data: Dictionary = entry.get("data", {})
		var source_id := str(entry.get("source_id", ""))
		var card_id := str(data.get("card_id", ""))
		if card_id.is_empty() and catalog.has(source_id):
			card_id = source_id
		if card_id.is_empty() or not catalog.has(card_id):
			continue
		for key in ["instance_id", "attacker_instance"]:
			if data.has(key):
				instances[str(int(data[key]))] = str(catalog[card_id])
	return instances


static func localize_entry(
	entry: Dictionary,
	catalog: Dictionary = {},
	hero_names: Array = [],
	instances: Dictionary = {}
) -> Dictionary:
	var missing: Array[String] = []
	var phase := _mapped(PHASE_NAMES, str(entry.get("phase", "")), "phase", missing)
	var event_id := str(entry.get("event", ""))
	var event_name := _mapped(EVENT_NAMES, event_id, "event", missing)
	var data: Dictionary = entry.get("data", {})
	var source := _source_name(entry, catalog, instances, missing)
	var action := _action_text(entry, catalog, instances, missing)
	var target := _target_name(event_id, entry.get("targets", []), data, hero_names, instances)
	var text := "[%s] %s" % [phase, event_name]
	if not source.is_empty():
		text += " · " + source
	if not action.is_empty():
		text += "\n" + action
	if not target.is_empty():
		text += " → " + target
	return {"text": text, "untranslated": missing}


static func _mapped(mapping: Dictionary, key: String, category: String, missing: Array[String]) -> String:
	if mapping.has(key):
		return str(mapping[key])
	missing.append(category + ":" + key)
	return key


static func _source_name(
	entry: Dictionary,
	catalog: Dictionary,
	instances: Dictionary,
	missing: Array[String]
) -> String:
	var source_id := str(entry.get("source_id", ""))
	var event_id := str(entry.get("event", ""))
	if event_id == "atomic_begin" or event_id == "atomic_end":
		return _instruction_name(source_id, catalog, instances, missing)
	if SOURCE_NAMES.has(source_id):
		return str(SOURCE_NAMES[source_id])
	if catalog.has(source_id):
		return str(catalog[source_id])
	if source_id.is_empty():
		missing.append("source:")
		return ""
	missing.append("source:" + source_id)
	return source_id


static func _instruction_name(
	instruction: String,
	catalog: Dictionary,
	instances: Dictionary,
	missing: Array[String]
) -> String:
	if instruction == "start_match":
		return "对局设置"
	if instruction == "choice_pick":
		return "选择抉择分支"
	if instruction.begins_with("advance_phase:"):
		var transition := instruction.trim_prefix("advance_phase:").split("->")
		if transition.size() == 2:
			var from_phase := _mapped(PHASE_NAMES, transition[0], "phase", missing)
			var to_phase := _mapped(PHASE_NAMES, transition[1], "phase", missing)
			return "%s → %s" % [from_phase, to_phase]
	if instruction.begins_with("start_turn:"):
		return "开始玩家 %s 的回合" % instruction.trim_prefix("start_turn:")
	if instruction.begins_with("attack:"):
		var instance_id := instruction.trim_prefix("attack:")
		return "%s 攻击" % str(instances.get(instance_id, "随从"))
	if instruction.begins_with("summon:"):
		var card_id := instruction.trim_prefix("summon:")
		if catalog.has(card_id):
			return "召唤【%s】" % str(catalog[card_id])
		return "召唤随从"
	if instruction.begins_with("play_spell:"):
		return "打出法术"
	if instruction.begins_with("hero_power:"):
		var hero_id := instruction.trim_prefix("hero_power:")
		return "%s 使用技能" % str(catalog.get(hero_id, "英雄"))
	missing.append("instruction:" + instruction)
	return instruction


static func _action_text(
	entry: Dictionary,
	catalog: Dictionary,
	instances: Dictionary,
	missing: Array[String]
) -> String:
	var action := str(entry.get("action", ""))
	var data: Dictionary = entry.get("data", {})
	match action:
		"damage", "damage_action", "minion_attacks_hero":
			return "造成%d点伤害" % _amount(data)
		"damage_random_action":
			return "随机造成%d点伤害" % _amount(data)
		"fatigue_damage":
			return "造成%d点疲劳伤害" % _amount(data)
		"mutual_minion_damage":
			var dealt := int(data.get("defender_health_before", 0)) - int(data.get("defender_health_after", 0))
			var received := int(data.get("attacker_health_before", 0)) - int(data.get("attacker_health_after", 0))
			return "造成%d点伤害，受到%d点伤害" % [dealt, received]
		"heal":
			return "恢复%d点生命" % _amount(data)
		"buff", "buff_action":
			return "获得%s/%s" % [_signed(data.get("attack", 0)), _signed(data.get("health", 0))]
		"summon", "summon_minion", "summon_action":
			return "召唤【%s】" % _card_name(data, catalog, instances)
		"draw", "initial_draw", "draw_phase", "draw_action":
			var count := int(data.get("value", 1))
			var card_name := _card_name(data, catalog, instances, "")
			var text := "抽一张牌" if count <= 1 else "抽%d张牌" % count
			if not card_name.is_empty():
				text += "：【%s】" % card_name
			return text
		"discard", "hand_limit_overflow":
			return "弃掉【%s】" % _card_name(data, catalog, instances)
		"destroy", "no_effect_death_cleanup", "death_to_discard":
			return "消灭【%s】" % _card_name(data, catalog, instances)
		"freeze", "freeze_action":
			return "冻结"
		"gain_coin", "gain_coin_action":
			var temporary := str(data.get("kind", "")) == "temp" or bool(data.get("temporary", false))
			return "获得%d枚杀币%s" % [_amount(data), "（临时）" if temporary else ""]
		"gain_armor", "gain_armor_action":
			return "获得%d点护甲" % _amount(data)
		"equip":
			return "使用装备牌【%s】" % _card_name(data, catalog, instances)
		"mark":
			return "标记"
		"choose_one":
			return "抉择"
		"discover":
			return "发现"
		"revive":
			return "复活"
		"determine_first_player":
			return "玩家 %d 成为先手" % int(data.get("first_player", 0))
		"enter_phase":
			return "进入%s" % _mapped(PHASE_NAMES, str(data.get("phase", "")), "phase", missing)
		"clear_temp_coins":
			var unfrozen: Array = data.get("unfrozen", [])
			return "清除临时杀币；解除 %d 个随从的冻结" % unfrozen.size()
		"play_spell":
			return "使用【%s】" % _card_name(data, catalog, instances)
		"use_hero_power":
			return "消耗%d枚杀币使用技能" % int(data.get("cost", 0))
		"minion_reborn":
			return "复生，恢复为%d点生命" % int(data.get("health", 1))
		"trigger_dispatch":
			return "触发%s" % _mapped(TRIGGER_NAMES, str(data.get("trigger", "")), "trigger", missing)
		"effect_settlement":
			return "结算%d个动作，跳过%d个" % [int(data.get("actions", 0)), int(data.get("skipped", 0))]
		"remove_bypasses_death":
			return "移除【%s】，不触发亡语与复生" % _card_name(data, catalog, instances)
	return _mapped(ACTION_NAMES, action, "action", missing)


static func _target_name(
	event_id: String,
	targets: Array,
	data: Dictionary,
	hero_names: Array,
	instances: Dictionary
) -> String:
	if event_id == "attack_declared":
		if str(data.get("target_type", "minion")) == "hero":
			return _hero_name(targets, hero_names)
		return str(instances.get(str(data.get("defender_instance", -1)), "随从"))
	if event_id in ["hero_damaged", "armor_gained", "coins_gained", "fatigue", "draw_card", "card_created", "temp_coins_cleared"]:
		return _hero_name(targets, hero_names)
	if event_id in ["minion_damaged", "minion_buffed", "minion_frozen", "stealth_removed"]:
		var instance_id := int(data.get("defender_instance", data.get("instance_id", -1)))
		return str(instances.get(str(instance_id), "随从"))
	return ""


static func _hero_name(targets: Array, hero_names: Array) -> String:
	if targets.is_empty():
		return "英雄"
	var index := int(targets.back())
	if index >= 0 and index < hero_names.size() and not str(hero_names[index]).is_empty():
		return str(hero_names[index])
	return "英雄"


static func _card_name(
	data: Dictionary,
	catalog: Dictionary,
	instances: Dictionary,
	fallback: String = "随从"
) -> String:
	var card_id := str(data.get("card_id", data.get("token", "")))
	if catalog.has(card_id):
		return str(catalog[card_id])
	if data.has("instance_id"):
		var instance_id := str(int(data["instance_id"]))
		if instances.has(instance_id):
			return str(instances[instance_id])
	return fallback


static func _amount(data: Dictionary) -> int:
	return int(data.get("value", data.get("damage", 0)))


static func _signed(value: Variant) -> String:
	var number := int(value)
	return "%+d" % number


static func school_name(id: String) -> String:
	return str({"arcane": "奥术", "fire": "火焰", "frost": "冰霜", "holy": "神圣", "nature": "自然", "shadow": "暗影", "fel": "邪能"}.get(id, id))
