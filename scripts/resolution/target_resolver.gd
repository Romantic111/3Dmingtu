class_name YXTargetResolver
extends RefCounted
## 动作目标解析器。把效果语言中的 target（字符串或对象）解析为运行时实体列表。
## 纯逻辑：返回 YXMinionState / YXPlayerState 实体，由动作处理器决定如何使用。
## 目标存活复检由 YXActionSequence 在多段动作之间负责，本解析器只做一次解析。


var state: YXGameState = null
var errors: Array[String] = []


func _init(game_state: YXGameState) -> void:
	state = game_state


func resolve(target: Variant, context: Dictionary) -> Array:
	## 依据 target 描述与事件上下文解析目标实体列表。
	var owner_index := int(context.get("owner_index", state.active_index))
	var source = context.get("source", null)
	if target == null:
		# 无 target 时默认取 source（随从默认 self 的兜底）。
		return _as_list(source)

	if target is String:
		return _resolve_enum(target, owner_index, source, context)

	if target is Dictionary:
		return _resolve_descriptor(target, owner_index, source, context)

	errors.append("无法解析的 target 类型：" + str(target))
	return []


func _as_list(value: Variant) -> Array:
	if value == null:
		return []
	if value is Array:
		return value.duplicate()
	return [value]


func _resolve_enum(target: String, owner_index: int, source: Variant, context: Dictionary) -> Array:
	match target:
		"self":
			return _as_list(source)
		"effect_target":
			# v0.1.1 target 继承：effect_target 指向效果块 target。
			var effect = context.get("effect", null)
			if effect != null and effect.target != null:
				return resolve(effect.target, context)
			return _as_list(source)
		"chosen", "chosen_hero", "chosen_minion", "chosen_friendly_minion", "chosen_friendly_character":
			return _as_list(context.get("chosen", null))
		"opposite_of_chosen":
			return _resolve_opposite(context)
		"adjacent_of_chosen":
			return _resolve_adjacent(context)
		"own_hero":
			return [state.players[owner_index]]
		"enemy_hero", "opponent_hero":
			return [state.players[state.opponent_index(owner_index)]]
		"opponent":
			return [state.players[state.opponent_index(owner_index)]]
		"random_enemy_minion":
			var options := _battlefield_minions(state.opponent_index(owner_index)).filter(func(m): return not m.is_dead() and not m.removed)
			return [] if options.is_empty() else [options[state.rng.next_int(0, options.size() - 1)]]
		"all_other_minions", "all_other_characters", "all_other_friendly_minions":
			var targets := _battlefield_minions(owner_index) if target == "all_other_friendly_minions" else _all_minions()
			if target == "all_other_characters":
				targets.append_array(state.players)
			targets.erase(source)
			return targets
		"all_characters":
			return _all_minions() + Array(state.players)
		"all_friendly_characters":
			return _battlefield_minions(owner_index) + [state.players[owner_index]]
		"all_minions":
			return _all_minions()
		"all_enemy_minions":
			return _battlefield_minions(state.opponent_index(owner_index))
		"all_friendly_minions":
			return _battlefield_minions(owner_index)
		"own_hand", "drawn_card", "opponent_played_card":
			# 这些目标由具体动作处理器从 context 取牌，不返回实体。
			return []
		_:
			errors.append("未知 target 枚举：" + target)
			return []


func _resolve_descriptor(descriptor: Dictionary, owner_index: int, source: Variant, context: Dictionary) -> Array:
	## 对象型 target：{"scope": "...", "filter": "..."}。
	var scope := str(descriptor.get("scope", "chosen"))
	var filter_name: Variant = descriptor.get("filter", "")
	var candidates: Array = []
	match scope:
		"chosen":
			candidates = _as_list(context.get("chosen", null))
		"event_source":
			candidates = _as_list(source)
		"all":
			candidates = _all_minions()
		"all_other_minions":
			candidates = _all_minions()
			candidates.erase(source)
		_:
			errors.append("未知 target scope：" + scope)
			return []
	if filter_name is String and filter_name.is_empty():
		return candidates
	var filtered := filtered_candidates(candidates, filter_name, owner_index)
	# “其他龙”必须排除效果来源自身。
	if filter_name is String and filter_name == "friendly_other_dragon":
		filtered.erase(source)
	return filtered


func filtered_candidates(candidates: Array, filter_name: Variant, owner_index: int) -> Array:
	## 按 filter 名字过滤随从实体。
	var result: Array = []
	for candidate in candidates:
		if not candidate is YXMinionState:
			continue
		var minion: YXMinionState = candidate
		var keep := false
		if filter_name is Dictionary:
			var power := state.minion_attack(minion)
			if power <= int(filter_name.get("attack_<=", power)) and power >= int(filter_name.get("attack_>=", power)) and (not filter_name.has("tribe") or minion.card_def.tribe == filter_name["tribe"]):
				result.append(minion)
			continue
		match filter_name:
			"friendly_dragon":
				keep = minion.owner_index == owner_index and minion.card_def.tribe == "dragon"
			"friendly_other_dragon":
				keep = minion.owner_index == owner_index and minion.card_def.tribe == "dragon"
			"hunzhong_on_board":
				keep = minion.card_def.id == "tok_hunzhong"
			"enemy_minion":
				keep = minion.owner_index == state.opponent_index(owner_index)
			"friendly_minion":
				keep = minion.owner_index == owner_index
			"combo_wounded_enemy":
				keep = minion.owner_index != owner_index and minion.health < minion.max_health and state.players[owner_index].cards_played_this_turn > 0
			"friendly_beast", "friendly_demon":
				keep = minion.owner_index == owner_index and minion.card_def.tribe == filter_name.trim_prefix("friendly_")
			"healthy_minion":
				keep = minion.health == minion.max_health
			"wounded_minion":
				keep = minion.health < minion.max_health
			"frozen_minion":
				keep = minion.frozen
			"weak_enemy_minion":
				keep = minion.owner_index != owner_index and state.minion_attack(minion) <= 2
			"borrowable_enemy_beast":
				keep = minion.owner_index != owner_index and minion.card_def.tribe == "beast" and state.players[owner_index].has_empty_battlefield_slot()
			"minion":
				keep = true
			_:
				keep = true
		if keep:
			result.append(candidate)
	return result


func _all_minions() -> Array:
	var result: Array = []
	for player in state.players:
		for minion in player.battlefield:
			if minion is YXMinionState:
				result.append(minion)
	return result


func _battlefield_minions(player_index: int) -> Array:
	var result: Array = []
	for minion in state.players[player_index].battlefield:
		if minion is YXMinionState:
			result.append(minion)
	return result


func _resolve_opposite(context: Dictionary) -> Array:
	## 正对面：镜像槽位对齐，无对应位置则不存在。
	var chosen = context.get("chosen", null)
	if not chosen is YXMinionState:
		return []
	var target_index := int(context.get("chosen_slot", chosen.slot))
	var enemy := state.players[state.opponent_index(chosen.owner_index)]
	if target_index < 0 or target_index >= YXPlayerState.BATTLEFIELD_SLOTS:
		return []
	var opposite = enemy.battlefield[target_index]
	if opposite is YXMinionState:
		return [opposite]
	return []


func _resolve_adjacent(context: Dictionary) -> Array:
	## 相邻：chosen 左右两侧的友方随从。
	var chosen = context.get("chosen", null)
	if not chosen is YXMinionState:
		return []
	var result: Array = []
	var player := state.players[chosen.owner_index]
	for offset in [-1, 1]:
		var slot: int = int(chosen.slot) + int(offset)
		if slot >= 0 and slot < YXPlayerState.BATTLEFIELD_SLOTS:
			var neighbor = player.battlefield[slot]
			if neighbor is YXMinionState:
				result.append(neighbor)
	return result
