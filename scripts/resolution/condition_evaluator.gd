class_name YXConditionEvaluator
extends RefCounted
## 条件求值器。只负责判断 condition 槽位，不执行动作。
## 未知条件返回 false 并记录错误，避免静默放行。


var errors: Array[String] = []


func evaluate(
	condition: Variant,
	state: YXGameState,
	owner_index: int,
	source: Variant = null,
	context: Dictionary = {}
) -> bool:
	## condition 为 null 时视为无条件满足。
	if condition == null:
		return true
	if not condition is Dictionary:
		errors.append("条件必须是对象")
		return false
	var condition_type := str(condition.get("type", ""))
	match condition_type:
		"used_hero_power_this_turn":
			return state.players[owner_index].hero_power_used_this_turn
		"played_choose_card_this_turn":
			return state.players[owner_index].played_choose_card_this_turn
		"dealt_spell_damage_this_turn":
			return state.players[owner_index].dealt_spell_damage_this_turn
		"minions_played_this_turn":
			var threshold: int = int(condition.get(">=", 0))
			return state.players[owner_index].minions_played_this_turn >= threshold
		"own_hero_health":
			var limit: int = int(condition.get("<=", 0))
			return state.players[owner_index].health <= limit
		"other_dragon_on_board":
			return _has_other_tribe(state, owner_index, source, "dragon")
		"controls_tribe":
			var tribe := str(condition.get("tribe", ""))
			return _controls_tribe(state, owner_index, tribe)
		"friendly_minion_gained_attack":
			return bool(context.get("friendly_minion_gained_attack", false))
		"all_friendly_minions_symmetric":
			return _all_friendly_minions_symmetric(state, owner_index)
		"played_other_card_this_turn":
			return state.players[owner_index].cards_played_this_turn > 0
		"has_weapon":
			return state.players[owner_index].equipment != null
		"chosen_frozen":
			var chosen = context.get("chosen")
			return chosen is YXMinionState and chosen.frozen
		"card_corrupted":
			var card = context.get("card")
			return card is YXCardInstance and card.corrupted
		"chosen_died":
			return bool(context.get("chosen_died", false))
		"chosen_in_center":
			return int(context.get("chosen_slot", -1)) in YXPlayerState.CENTER_SLOTS
		"x_range":
			var x := int(context.get("x", 0))
			var values: Array = condition.get("range", [1, 12])
			return x >= int(values[0]) and x <= int(values[1])
		_:
			errors.append("未知条件类型：" + condition_type)
			return false


func _has_other_tribe(state: YXGameState, owner_index: int, source: Variant, tribe: String) -> bool:
	## “其他某种族”默认指己方战场除来源随从外的同种族随从。
	for minion in state.players[owner_index].battlefield:
		if minion == null or not minion is YXMinionState:
			continue
		if source != null and minion == source:
			continue
		if minion.card_def.tribe == tribe:
			return true
	return false


func _controls_tribe(state: YXGameState, owner_index: int, tribe: String) -> bool:
	if tribe.is_empty():
		errors.append("controls_tribe 缺少 tribe")
		return false
	for minion in state.players[owner_index].battlefield:
		if minion == null or not minion is YXMinionState:
			continue
		if minion.card_def.tribe == tribe:
			return true
	return false


func _all_friendly_minions_symmetric(state: YXGameState, owner_index: int) -> bool:
	## 空场满足；非空时所有友方随从攻击与生命相同。
	var found := false
	for minion in state.players[owner_index].battlefield:
		if minion == null or not minion is YXMinionState:
			continue
		found = true
		if minion.attack != minion.health:
			return false
	return true
