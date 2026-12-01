class_name YXEffectExecutor
extends RefCounted
## 真实动作执行器（里程碑 3）。把效果语言的核心动作处理器注册到 YXActionRegistry，
## 使 battlecry / deathrattle 从“仅登记延迟”转为真实执行。
##
## 目标链：target_resolver 解析目标 → YXActionSequence 做多段目标复检 →
## 本执行器的处理器真正改变 GameState → 伤害结果登记到 death_handler。
## 所有动作只操作 RefCounted 状态，不引用 Node / Control。


var state: YXGameState = null
var queue: YXEventQueue = null
var registry: YXActionRegistry = null
var resolver: YXTargetResolver = null
var deaths: YXDeathHandler = null
var db: YXCardDatabase = null
var discover: YXDiscoverService = null
var choice: YXChoiceService = null
var pending_interaction: Dictionary = {}
var mandatory_choices: Array[Dictionary] = []
var errors: Array[String] = []
var random_minion_attack: Callable
var _minion_tactics = preload("res://scripts/resolution/minion_tactics.gd").new(self)


func _init(
	game_state: YXGameState,
	event_queue: YXEventQueue,
	action_registry: YXActionRegistry,
	death_handler: YXDeathHandler,
	database: YXCardDatabase
) -> void:
	state = game_state
	queue = event_queue
	registry = action_registry
	registry.defer_card_actions = _defer_card_actions
	deaths = death_handler
	db = database
	resolver = YXTargetResolver.new(state)
	_register_actions()


func _register_actions() -> void:
	registry.register("fill_with_hakimi", _act_fill_with_hakimi)
	registry.register("minion_tactic", _minion_tactics.apply)
	for passive in ["attack_hero_armor_strip", "no_solo_hero_attack", "minion_only_first_attack", "healing_to_damage_capped", "beast_rush_aura"]:
		registry.register(passive, _act_aura_until_next_turn)
	registry.register("feitong_wisdom", _act_feitong_wisdom)
	registry.register("attack_from_health", _act_attack_from_health)
	registry.register("copy_enemy_deck", _act_copy_enemy_deck)
	registry.register("shadow_hero_power", _act_shadow_hero_power)
	registry.register("return_minions", _act_return_minions)
	registry.register("silence_minions", _act_silence_minions)
	registry.register("damage_by_health", _act_damage_by_health)
	registry.register("control_minion", _act_control_minion)
	registry.register("increase_coin_cap", _act_increase_coin_cap)
	registry.register("blade_flurry", _act_blade_flurry)
	registry.register("summon_random_tribe", _act_summon_random_tribe)
	registry.register("double_stats", _act_double_stats)
	registry.register("heal_full", _act_heal_full)
	registry.register("reflect_damage", _act_reflect_damage)
	registry.register("damage_restriction", _act_damage_restriction)
	registry.register("spell_damage_aura", _act_spell_damage_aura)
	registry.register("hero_attack_buff", _act_hero_attack_buff)
	registry.register("reduce_coin_cap", _act_reduce_coin_cap)
	registry.register("reduce_coins", _act_reduce_coins)
	registry.register("aura_until_next_turn", _act_aura_until_next_turn)
	registry.register("random_card_from_discard", _act_random_card_from_discard)
	registry.register("random_card_from_deck", _act_random_card_from_deck)
	registry.register("reincarnation_fire", _act_reincarnation_fire)
	registry.register("explosion_rift", _act_explosion_rift)
	registry.register("death_choice", _act_death_choice)
	registry.register("missiles", _act_missiles)
	registry.register("generate_pool", _act_generate_pool)
	registry.register("draw_filtered", _act_draw_filtered)
	registry.register("spell_discount", _act_spell_discount)
	registry.register("deck_spell_discount", _act_deck_spell_discount)
	registry.register("arm_card_rule", _act_arm_card_rule)
	registry.register("transform_minion", _act_transform_minion)
	registry.register("twin_spell", _act_twin_spell)
	registry.register("freeze_neighbors", _act_freeze_neighbors)
	registry.register("draw_on_kill", _act_draw_on_kill)
	registry.register("damage_drawn_cost", _act_damage_drawn_cost)
	registry.register("shuffle_named", _act_shuffle_named)
	registry.register("borrow_minion", _act_borrow_minion)
	registry.register("shadowflame", _act_shadowflame)
	registry.register("road_damage", _act_road_damage)
	registry.register("set_stat", _act_set_stat)
	## 显式注册本里程碑支持的动作。未知/未注册动作仍会被注册表拒绝。
	registry.register("damage", Callable(self, "_act_damage"))
	registry.register("damage_random", Callable(self, "_act_damage_random"))
	registry.register("summon", Callable(self, "_act_summon"))
	registry.register("draw", Callable(self, "_act_draw"))
	registry.register("buff", Callable(self, "_act_buff"))
	registry.register("heal", Callable(self, "_act_heal"))
	registry.register("destroy", Callable(self, "_act_destroy"))
	registry.register("gain_armor", Callable(self, "_act_gain_armor"))
	registry.register("freeze", Callable(self, "_act_freeze"))
	registry.register("discover_mirror", Callable(self, "_act_discover_mirror"))
	registry.register("choose_one", Callable(self, "_act_choose_one"))
	registry.register("gain_coin", Callable(self, "_act_gain_coin"))
	registry.register("delayed_debuff", Callable(self, "_act_delayed_debuff"))
	registry.register("reset_hero_power", Callable(self, "_act_reset_hero_power"))
	registry.register("damage_bonus_per_friendly_minion", Callable(self, "_act_damage_bonus_per_friendly_minion"))
	# 非指向性战吼补齐（问题单1）：发现、弃牌、标记、关键词、装备与复合动作。
	registry.register("discover", Callable(self, "_act_discover"))
	registry.register("discard", Callable(self, "_act_discard"))
	registry.register("mark", Callable(self, "_act_mark"))
	registry.register("gain_keyword", Callable(self, "_act_gain_keyword"))
	registry.register("equip", Callable(self, "_act_equip"))
	registry.register("if_drawn_tribe", Callable(self, "_act_if_drawn_tribe"))
	registry.register("reduce_cost", Callable(self, "_act_reduce_cost"))
	registry.register("if_kill", Callable(self, "_act_if_kill"))
	registry.register("buff_per_kill", Callable(self, "_act_buff_per_kill"))
	registry.register("buff_per_damage_dealt", Callable(self, "_act_buff_per_damage_dealt"))
	registry.register("skill_cost_next", Callable(self, "_act_skill_cost_next"))
	registry.register("spell_damage_next_skill", Callable(self, "_act_spell_damage_next_skill"))
	registry.register("choose_mode_upgrade", Callable(self, "_act_choose_mode_upgrade"))
	registry.register("repeat_first_choose_effect_this_turn", Callable(self, "_act_repeat_first_choose_effect_this_turn"))


func _owner(context: Dictionary) -> int:
	return int(context.get("owner_index", state.active_index))


func _source_id(context: Dictionary) -> String:
	return str(context.get("source_id", "effect"))


func _act_damage(action: Dictionary, context: Dictionary) -> Dictionary:
	## 指向性/批量伤害。逐目标独立结算；随从死亡登记到死亡阶段。
	var base_value := int(action.get("value", 0))
	var owner := state.players[_owner(context)]
	if owner.damage_is_restricted():
		context["_last_damage"] = {"dealt": 0, "kills": 0}
		return {"ok": true}
	var bonus := owner.spell_damage + state.board_passive_total(owner.player_index, "spell_damage_aura") if bool(context.get("spell_context", false)) else 0
	var awaiting_before := mandatory_choices.size()
	# 技能伤害加成（火灵学徒）：同一技能上下文中只消费一次，由控制器在技能结算后清空。
	if int(context.get("skill_damage_bonus", 0)) > 0 and not bool(context.get("_skill_bonus_consumed", false)):
		bonus += int(context["skill_damage_bonus"])
		context["_skill_bonus_consumed"] = true
	var targets: Array = context["_damage_targets"] if context.has("_damage_targets") else resolver.resolve(action.get("target", "chosen"), context)
	if resolver.errors.size() > 0:
		errors.append_array(resolver.errors)
		resolver.errors.clear()
	var damaged: Array = []
	var dealt_total := 0
	var kill_count := 0
	var killed_players: Array[int] = []
	var damage_happened := false
	var per_target: Dictionary = context.get("_damage_amounts", {})
	for target in targets:
		var value := int(per_target.get(target, base_value)) + bonus
		if target is YXMinionState:
			value += int(context.get("skill_minion_damage_bonus", 0))
			var minion: YXMinionState = target
			if minion.is_dead() or minion.removed:
				continue
			var before := minion.health
			note_spell_target(minion, context, value != 0)
			state.damage_minion(minion, value)
			damage_happened = damage_happened or value > 0
			dealt_total += min(value, before)
			damaged.append({
				"kind": "minion", "instance_id": minion.instance_id,
				"before": before, "after": minion.health,
			})
			queue.emit(
				"minion_damaged", _source_id(context), "damage_action",
				[minion.owner_index],
				{"instance_id": minion.instance_id, "value": value,
				 "before": before, "after": minion.health}
			)
			if minion.is_dead():
				kill_count += 1
				killed_players.append(minion.owner_index)
				if bool(context.get("_revive_damaged", false)):
					minion.health = 1
					minion.summoning_sick = true
					minion.reborn_attack_lock = true
					minion.attacks_this_turn = minion.attack_limit()
				else:
					deaths.register_death(minion)
		elif target is YXPlayerState:
			var player: YXPlayerState = target
			var hp_before := player.health
			var armor_before := player.armor
			var life_loss := player.take_damage(value, owner.player_index)
			dealt_total += life_loss + armor_before - player.armor
			damage_happened = damage_happened or life_loss > 0 or armor_before > player.armor
			damaged.append({
				"kind": "hero", "player": player.player_index,
				"health_before": hp_before, "health_after": player.health,
				"armor_before": armor_before, "armor_after": player.armor,
			})
			queue.emit(
				"hero_damaged", _source_id(context), "damage_action",
				[player.player_index],
				{"value": value, "health_before": hp_before, "health_after": player.health,
				 "armor_before": armor_before, "armor_after": player.armor}
			)
	# 伤害可能致死：在当前原子内推进死亡阶段（含亡语嵌套）。
	deaths.process_deaths()
	# 复合战吼（if_kill / buff_per_kill / buff_per_damage_dealt）读取本次伤害结果。
	context["_last_damage"] = {"dealt": dealt_total, "kills": kill_count}
	var source = context.get("source")
	if damage_happened and source is YXMinionState and source.stealth:
		source.remove_stealth()
	if bool(context.get("spell_context", false)) and dealt_total > 0:
		state.players[_owner(context)].dealt_spell_damage_this_turn = true
	if damaged.is_empty():
		return {"ok": false, "reason": "伤害动作没有合法目标", "targets": 0}
	var result := {"ok": true, "value": base_value + bonus, "targets": damaged,
		"dealt": dealt_total, "kills": kill_count, "killed_players": killed_players}
	if mandatory_choices.size() > awaiting_before:
		result["resume_actions"] = []
	return result


func _act_damage_random(action: Dictionary, context: Dictionary) -> Dictionary:
	## 随机伤害：权威 RNG 选目标。target_filter 由解析器过滤。
	var value := int(action.get("value", 0))
	var hits := int(action.get("hits", 1))
	var descriptor := {
		"scope": "all",
		"filter": str(action.get("target_filter", "minion")),
	}
	var owner := _owner(context)
	var candidates := resolver.filtered_candidates(resolver.resolve(descriptor, context), str(descriptor["filter"]), owner)
	var total := 0
	for _hit in hits:
		var alive: Array = []
		for candidate in candidates:
			if candidate is YXMinionState and not candidate.is_dead() and not candidate.removed:
				alive.append(candidate)
		if alive.is_empty():
			break
		var picked: YXMinionState = alive[state.rng.next_int(0, alive.size() - 1)]
		var before := picked.health
		state.damage_minion(picked, value)
		total += 1
		queue.emit(
			"minion_damaged", _source_id(context), "damage_random_action",
			[picked.owner_index],
			{"instance_id": picked.instance_id, "value": value,
			 "before": before, "after": picked.health, "random": true}
		)
		if picked.is_dead():
			deaths.register_death(picked)
	deaths.process_deaths()
	return {"ok": total > 0, "hits": total, "value": value}


func _act_summon(action: Dictionary, context: Dictionary) -> Dictionary:
	## 召唤衍生牌。token 走别名解析；random_beast 走可收集野兽随从池；
	## 魂种按方案A全局成长（第 N 次召唤 N/N）。满场则召唤失败并消失。
	var owner := _owner(context)
	var summon_owner := state.opponent_index(owner) if str(action.get("side", "own")) == "enemy" else owner
	var times := int(action.get("times", 1))
	var reference := str(action.get("token", ""))
	var player := state.players[summon_owner]
	var summoned: Array = []
	for _i in times:
		if not player.has_empty_battlefield_slot():
			queue.emit(
				"summon_failed", _source_id(context), "board_full",
				[summon_owner], {"token": reference, "reason": "战场满员"}
			)
			continue
		var existing := context.get("_summon_card") as YXCardInstance
		var def: YXCardDef = _resolve_summon_def(reference) if existing == null else existing.card_def
		if def == null:
			errors.append("召唤动作无法解析衍生牌：" + reference)
			continue
		var slot := _first_empty_slot(player)
		var instance := existing
		if instance == null:
			instance = state.make_card(def, summon_owner, "battlefield")
		instance.zone = "battlefield"
		var minion := YXMinionState.create(def, summon_owner, slot, instance.instance_id)
		minion.card_instance = instance
		state.record_entry(minion)
		minion.apply_corruption()
		if def.id == "tok_hunzhong":
			for seat in state.players:
				for seed_minion in seat.battlefield:
					if seed_minion is YXMinionState and seed_minion.card_def.id == "tok_hunzhong":
						seed_minion.attack += 1
						seed_minion.health += 1
						seed_minion.max_health += 1
			state.hunzhong_summon_count += 1
			var growth: int = state.hunzhong_summon_count
			minion.attack = growth
			minion.health = growth
			minion.max_health = growth
		# 动态属性：百兽之王按本回合已使用的抉择牌数量决定身材。
		if str(action.get("dynamic_stats", "")) == "choose_cards_played_this_turn":
			var dynamic_value := player.choose_cards_played_this_turn
			minion.attack = dynamic_value
			minion.health = dynamic_value
			minion.max_health = dynamic_value
		# 召唤附带的属性修正（如炎帝降世 +1/+1）。
		var bonus: Variant = action.get("bonus", null)
		if bonus is Dictionary:
			var atk_bonus := int(bonus.get("attack", 0))
			var hp_bonus := int(bonus.get("health", 0))
			minion.attack += atk_bonus
			minion.health += hp_bonus
			minion.max_health += hp_bonus
		# 召唤附带关键词（如魂灯守望者的嘲讽）。
		if bool(action.get("taunt", false)) and not minion.keywords.has("taunt"):
			minion.keywords.append("taunt")
		# 位置由动作显式指定时覆盖（测试/UI 可传 target_slot）。
		if action.has("slot"):
			var requested := int(action["slot"])
			if requested >= 0 and requested < YXPlayerState.BATTLEFIELD_SLOTS and player.battlefield[requested] == null:
				slot = requested
				minion.slot = requested
		player.battlefield[slot] = minion
		if deaths.dispatcher != null:
			deaths.dispatcher.register_entity_effects(minion)
		player.minions_played_this_turn += 1
		queue.emit(
			"minion_summoned", _source_id(context), "summon_action",
			[summon_owner],
			{"slot": slot, "instance_id": minion.instance_id, "card_id": def.id,
			 "attack": minion.attack, "health": minion.health}
		)
		summoned.append(minion.instance_id)
	return {"ok": not summoned.is_empty(), "summoned": summoned, "token": reference}


func summon_from_zone(card: YXCardInstance, context: Dictionary) -> void:
	var local := context.duplicate()
	local["_summon_card"] = card
	_act_summon({"token": card.get_id(), "times": 1}, local)


func _act_fill_with_hakimi(_action: Dictionary, context: Dictionary) -> Dictionary:
	var player := state.players[_owner(context)]
	var summoned: Array[YXMinionState] = []
	for slot in player.battlefield.size():
		if player.battlefield[slot] != null:
			continue
		var token := "tok_hakimi_%d" % state.rng.next_int(1, 3)
		var result := _act_summon({"token": token, "slot": slot}, context)
		if result.ok:
			summoned.append(player.battlefield[slot])
	if random_minion_attack.is_valid():
		for minion in summoned:
			random_minion_attack.call(minion, true)
	return {"ok": true}


func _resolve_summon_def(reference: String) -> YXCardDef:
	if db == null:
		return null
	if reference == "random_beast" or db.is_random_pool(reference):
		var pool := db.get_random_beast_pool()
		if pool.is_empty():
			return null
		return pool[state.rng.next_int(0, pool.size() - 1)]
	var token_id := db.resolve_token_id(reference)
	if token_id.is_empty():
		# 直接就是卡 id（测试卡具可能引用普通随从）。
		var direct := db.get_card(reference)
		return direct
	return db.get_token(token_id)


var on_draw: Callable


func _act_draw(action: Dictionary, context: Dictionary) -> Dictionary:
	var owner := _owner(context)
	var value := int(action.get("value", 1))
	var player := state.players[owner]
	var drawn: Array = []
	context.erase("_last_drawn_card")
	for index in value:
		var card := player.draw_top()
		if card == null:
			queue.emit(
				"fatigue", _source_id(context), "fatigue_damage",
				[owner], {"count": player.fatigue_count, "damage": player.fatigue_count}
			)
			continue
		var route := player.add_drawn_card(card, true)
		drawn.append({"instance_id": card.instance_id, "zone": route})
		# 供 if_drawn_tribe / reduce_cost 读取本次抽到的牌。
		context["_last_drawn_card"] = card
		queue.emit(
			"draw_card", _source_id(context), "draw_action",
			[owner], {"instance_id": card.instance_id, "card_id": card.get_id(), "zone": route}
		)
		if route == "discard":
			queue.emit(
				"hand_overflow", _source_id(context), "hand_limit_overflow",
				[owner], {"instance_id": card.instance_id, "limit": YXPlayerState.HAND_LIMIT}
			)
		if on_draw.is_valid() and route in ["hand", "auto_cast"]:
			var pending_before := mandatory_choices.size()
			on_draw.call(card)
			if mandatory_choices.size() > pending_before:
				var remaining := value - index - 1
				var remainder := [{"type": "draw", "value": remaining}] if remaining > 0 else []
				return {"ok": true, "drawn": drawn, "resume_actions": remainder}
	return {"ok": true, "drawn": drawn}


func _act_buff(action: Dictionary, context: Dictionary) -> Dictionary:
	var attack_bonus := int(action.get("attack", 0))
	var health_bonus := int(action.get("health", 0))
	var target = action.get("target", "self")
	var targets := resolver.resolve(target, context)
	var buffed: Array = []
	for element in targets:
		if not element is YXMinionState:
			continue
		var minion: YXMinionState = element
		note_spell_target(minion, context, attack_bonus != 0 or health_bonus != 0)
		minion.attack += attack_bonus
		if attack_bonus > 0:
			notify_attack_gain(minion)
		if health_bonus != 0:
			minion.health += health_bonus
			minion.max_health += health_bonus
		buffed.append(minion.instance_id)
		queue.emit(
			"minion_buffed", _source_id(context), "buff_action",
			[minion.owner_index],
			{"instance_id": minion.instance_id, "attack": attack_bonus, "health": health_bonus}
		)
	if buffed.is_empty():
		return {"ok": true, "buffed": []}
	return {"ok": true, "buffed": buffed}


func _act_heal(action: Dictionary, context: Dictionary) -> Dictionary:
	var value := int(action.get("value", 0))
	var targets := resolver.resolve(action.get("target", "own_hero"), context)
	var owner := state.players[_owner(context)]
	var capped := state.board_passive_total(owner.player_index, "healing_to_damage_capped") > 0
	var used := int(owner.revision_turns.get("converted_heals", 0)) if int(owner.revision_turns.get("convert_heal_turn", -1)) == state.turn_number else 0
	if not targets.is_empty() and value > 0 and (state.board_passive_total(owner.player_index, "healing_to_damage") > 0 or (capped and used < 2)):
		owner.revision_turns["convert_heal_turn"] = state.turn_number
		owner.revision_turns["converted_heals"] = used + 1
		var converted := context.duplicate()
		converted["originating_spell"] = bool(context.get("spell_context", false))
		converted.erase("spell_context")
		converted.erase("skill_damage_bonus")
		return _damage_to(targets, value, converted)
	var pending_before := mandatory_choices.size()
	var healed: Array = []
	for target in targets:
		var health_before: int = target.health if target is YXPlayerState or target is YXMinionState else 0
		if target is YXPlayerState:
			var player: YXPlayerState = target
			player.health = min(player.max_health, player.health + value)
			healed.append({"hero": player.player_index, "health": player.health})
		elif target is YXMinionState:
			var minion: YXMinionState = target
			minion.health = min(minion.max_health, minion.health + value)
			note_spell_target(minion, context, minion.health > health_before)
			healed.append({"instance_id": minion.instance_id, "health": minion.health})
		if target is YXPlayerState and target.health > health_before:
			minion_event("friendly_healed", target.player_index)
		elif target is YXMinionState and target.health > health_before:
			minion_event("friendly_healed", target.owner_index)
	var result := {"ok": true, "healed": healed}
	if mandatory_choices.size() > pending_before:
		result["resume_actions"] = []
	return result


func note_spell_target(minion: YXMinionState, context: Dictionary, affected: bool) -> void:
	if affected and minion.owner_index == _owner(context) and (bool(context.get("spell_context", false)) or bool(context.get("originating_spell", false))):
		minion.affected_by_friendly_spell = true


func _act_destroy(action: Dictionary, context: Dictionary) -> Dictionary:
	var targets := resolver.resolve(action.get("target", "chosen"), context)
	var destroyed: Array = []
	for target in targets:
		if target is YXMinionState and not target.is_dead():
			var minion: YXMinionState = target
			minion.health = 0
			destroyed.append(minion.instance_id)
			deaths.register_death(minion)
	var awaiting_before := mandatory_choices.size()
	deaths.process_deaths()
	context["_last_damage"] = {"kills": destroyed.size()}
	var result := {"ok": not destroyed.is_empty(), "destroyed": destroyed}
	if mandatory_choices.size() > awaiting_before:
		result["resume_actions"] = []
	return result


func _act_gain_armor(action: Dictionary, context: Dictionary) -> Dictionary:
	var value := int(action.get("value", 0))
	var player := state.players[_owner(context)]
	player.armor += value
	queue.emit(
		"armor_gained", _source_id(context), "gain_armor_action",
		[player.player_index], {"value": value, "armor": player.armor}
	)
	return {"ok": true, "value": value, "armor": player.armor}


func _act_freeze(action: Dictionary, context: Dictionary) -> Dictionary:
	## 冻结：只作用于随从（英雄不能被冻结）。被冻结随从跳过下一次攻击机会。
	var targets := resolver.resolve(action.get("target", "chosen"), context)
	var frozen: Array = []
	for target in targets:
		if target is YXMinionState:
			var minion: YXMinionState = target
			if minion.is_dead() or minion.removed:
				continue
			minion.frozen = true
			frozen.append(minion.instance_id)
			queue.emit(
				"minion_frozen", _source_id(context), "freeze_action",
				[minion.owner_index],
				{"instance_id": minion.instance_id, "skip_next_attack": true}
			)
		# YXPlayerState（英雄）被解析进来时直接忽略：设计裁定英雄不能被冻结。
	return {"ok": not frozen.is_empty(), "frozen": frozen}


func _first_empty_slot(player: YXPlayerState) -> int:
	for slot in YXPlayerState.BATTLEFIELD_SLOTS:
		if player.battlefield[slot] == null:
			return slot
	return -1


func take_pending_interaction() -> Dictionary:
	var result := pending_interaction.duplicate(true)
	if result.is_empty() and not mandatory_choices.is_empty():
		return mandatory_choices.pop_front()
	pending_interaction.clear()
	return result


func _act_discover(action: Dictionary, context: Dictionary) -> Dictionary:
	## 发现（非镜像）：按 pool 构造候选并挂起交互，由控制器在原子结算后接管。
	if discover == null:
		return {"ok": false, "reason": "发现服务未装配"}
	var owner := _owner(context)
	var pool_spec: Dictionary = action.get("pool", {})
	var pool := _build_discover_pool(pool_spec, owner)
	var candidates := discover.build_candidates(pool, state.rng)
	if candidates.is_empty():
		# 候选池为空不能静默吞掉：记录错误并发出可观测事件。
		var reason := "发现候选池为空：%s / %s" % [
			str(pool_spec.get("source", "")), str(pool_spec.get("filter", ""))]
		errors.append(reason)
		queue.emit(
			"discover_empty", _source_id(context), "discover_action",
			[owner], {"pool": str(pool_spec.get("source", "")), "filter": str(pool_spec.get("filter", ""))}
		)
		return {"ok": false, "reason": reason}
	pending_interaction = {
		"kind": "discover",
		"owner": owner,
		"candidates": candidates,
		"send": str(action.get("send", "hand")),
		"override": action.get("override", {}).duplicate(true),
		"source": context.get("source", null),
		"chosen": context.get("chosen", null),
	}
	return {"ok": true, "candidates": candidates.size()}


func _act_discover_mirror(action: Dictionary, context: Dictionary) -> Dictionary:
	if discover == null:
		return {"ok": false, "reason": "发现服务未装配"}
	var owner := _owner(context)
	var pool_spec: Dictionary = action.get("pool", {})
	var pool := _build_discover_pool(pool_spec, owner)
	var candidates := discover.build_candidates(pool, state.rng)
	if candidates.is_empty():
		var reason := "发现候选池为空：%s / %s" % [
			str(pool_spec.get("source", "")), str(pool_spec.get("filter", ""))]
		errors.append(reason)
		queue.emit(
			"discover_empty", _source_id(context), "discover_mirror_action",
			[owner], {"pool": str(pool_spec.get("source", "")), "filter": str(pool_spec.get("filter", ""))}
		)
		return {"ok": false, "reason": reason}
	pending_interaction = {
		"kind": "discover",
		"owner": owner,
		"candidates": candidates,
		"send": str(action.get("send", "hand")),
		"override": action.get("override", {}).duplicate(true),
		"source": context.get("source", null),
		"chosen": context.get("chosen", null),
	}
	return {"ok": true, "candidates": candidates.size()}


func _build_discover_pool(pool_spec: Dictionary, owner: int) -> Array:
	## 统一发现卡池：可收集牌 / 自己牌库 / 敌方牌库，再按 filter 过滤。
	var source := str(pool_spec.get("source", "own_deck"))
	var pool: Array = []
	match source:
		"collectible":
			if db != null:
				for card in db.get_collectible_cards():
					pool.append(card)
		"own_deck":
			for card in state.players[owner].deck:
				if card is YXCardInstance:
					pool.append(card.card_def)
		"enemy_deck":
			for card in state.players[state.opponent_index(owner)].deck:
				if card is YXCardInstance:
					pool.append(card.card_def)
		_:
			errors.append("未知发现来源：" + source)
			return []
	return _filter_discover_pool(pool, pool_spec.get("filter", ""))


func _filter_discover_pool(pool: Array, filter_spec: Variant) -> Array:
	## filter 支持字符串（"minion"）与对象（type / tribe / cost / cost_<= / attack_<=）。
	if filter_spec == null or (filter_spec is String and filter_spec.is_empty()):
		return pool
	var result: Array = []
	for item in pool:
		var def: YXCardDef = item if item is YXCardDef else null
		if def == null:
			continue
		var keep := true
		if filter_spec is String:
			match str(filter_spec):
				"minion":
					keep = def.card_type == "minion"
				_:
					keep = true
		elif filter_spec is Dictionary:
			var spec: Dictionary = filter_spec
			if spec.has("type"):
				keep = keep and def.card_type == str(spec["type"])
			if spec.has("tribe"):
				keep = keep and def.tribe == str(spec["tribe"])
			if spec.has("cost"):
				var raw_cost: Variant = spec["cost"]
				if raw_cost is int or raw_cost is float:
					keep = keep and def.cost == int(raw_cost)
			if spec.has("cost_<="):
				keep = keep and def.cost <= int(spec["cost_<="])
			if spec.has("attack_<="):
				keep = keep and def.attack <= int(spec["attack_<="])
		else:
			errors.append("未知发现过滤器类型")
			return []
		if keep:
			result.append(def)
	return result


func _act_discard(action: Dictionary, context: Dictionary) -> Dictionary:
	if bool(action.get("chosen_by_player", false)):
		return _choose_discard(action, context)
	## 弃牌：chooser 为 self/opponent；value 缺省表示整手牌。
	var owner := _owner(context)
	var chooser := str(action.get("chooser", "self"))
	var discard_owner := state.opponent_index(owner) if chooser == "opponent" else owner
	var player := state.players[discard_owner]
	var count := int(action.get("value", player.hand.size()))
	if action.has("chooser") and not action.has("value"):
		count = player.hand.size()
	var discarded: Array = []
	for _i in count:
		if player.hand.is_empty():
			break
		var index := state.rng.next_int(0, player.hand.size() - 1) if bool(action.get("random", false)) else player.hand.size() - 1
		var card: YXCardInstance = player.hand.pop_at(index)
		card.zone = "discard"
		player.discard.append(card)
		discarded.append(card.instance_id)
		queue.emit(
			"card_discarded", _source_id(context), "discard_action",
			[discard_owner], {"instance_id": card.instance_id, "card_id": card.get_id()}
		)
	return {"ok": true, "discarded": discarded}


func _act_mark(action: Dictionary, context: Dictionary) -> Dictionary:
	## 标记随从，供 on_friendly_kill_marked 判定。
	var targets := resolver.resolve(action.get("target", {"scope": "all_other_minions"}), context)
	if resolver.errors.size() > 0:
		errors.append_array(resolver.errors)
		resolver.errors.clear()
	var marked: Array = []
	for target in targets:
		if target is YXMinionState and not target.is_dead() and not target.removed:
			target.marked = true
			marked.append(target.instance_id)
	return {"ok": not marked.is_empty(), "marked": marked}


func _act_gain_keyword(action: Dictionary, context: Dictionary) -> Dictionary:
	## 获得关键词。潜行同时置 stealth 标记，参与攻击目标过滤。
	var keyword := str(action.get("keyword", ""))
	var targets := resolver.resolve(action.get("target", "self"), context)
	var applied: Array = []
	for target in targets:
		if not target is YXMinionState or target.is_dead() or target.removed:
			continue
		if not target.keywords.has(keyword):
			target.keywords.append(keyword)
		target.temporary_keywords.erase(keyword)
		if keyword == "stealth":
			target.stealth = true
		elif keyword == "reborn":
			target.reborn = true
			target.reborn_used = false
		applied.append(target.instance_id)
		queue.emit(
			"minion_gained_keyword", _source_id(context), "gain_keyword_action",
			[target.owner_index], {"instance_id": target.instance_id, "keyword": keyword}
		)
	return {"ok": not applied.is_empty(), "applied": applied, "keyword": keyword}


func _act_equip(action: Dictionary, context: Dictionary) -> Dictionary:
	## 装备：把装备牌实例放入玩家装备位，替换旧装备。
	var owner := _owner(context)
	var card_id := str(action.get("card", ""))
	var def: YXCardDef = db.get_card(card_id) if db != null else null
	if def == null:
		errors.append("装备动作无法解析装备牌：" + card_id)
		return {"ok": false, "reason": "未知装备牌：" + card_id}
	var player := state.players[owner]
	if player.equipment != null:
		player.equipment.zone = "discard"
		player.discard.append(player.equipment)
	var instance := state.make_card(def, owner, "equipment")
	player.equipment = instance
	queue.emit(
		"equipment_equipped", _source_id(context), "equip_action",
		[owner], {"card_id": def.id, "attack": def.attack, "durability": def.durability}
	)
	return {"ok": true, "card_id": def.id}


func _act_if_drawn_tribe(action: Dictionary, context: Dictionary) -> Dictionary:
	## 抽牌联动：若最近抽到的牌属于指定种族，执行 then 动作。
	var drawn: Variant = context.get("_last_drawn_card", null)
	if not drawn is YXCardInstance:
		return {"ok": true, "matched": false}
	var tribe := str(action.get("tribe", ""))
	var matched: bool = drawn.card_def != null and drawn.card_def.tribe == tribe
	if matched:
		var then_actions: Array = action.get("then", [])
		YXActionSequence.run(then_actions, registry, context)
	return {"ok": true, "matched": matched}


func _act_reduce_cost(action: Dictionary, context: Dictionary) -> Dictionary:
	## 减费：作用于刚抽到的牌实例（target=drawn_card）。
	var target = action.get("target", "drawn_card")
	if str(target) != "drawn_card":
		return {"ok": true, "reduced": 0}
	var drawn: Variant = context.get("_last_drawn_card", null)
	if not drawn is YXCardInstance or drawn.card_def == null:
		return {"ok": false, "reason": "减费动作没有可作用的抽牌"}
	var value := int(action.get("value", 0))
	var new_cost: int = max(0, drawn.card_def.cost - value)
	drawn.card_def = _copy_def_with_cost(drawn.card_def, new_cost)
	return {"ok": true, "card_id": drawn.card_def.id, "cost": new_cost}


func _copy_def_with_cost(source: YXCardDef, new_cost: int) -> YXCardDef:
	## 复制卡牌定义并改写费用：只影响该实例，不污染全局卡库。
	var copy := YXCardDef.new()
	copy.id = source.id
	copy.name = source.name
	copy.card_type = source.card_type
	copy.rarity = source.rarity
	copy.classes = source.classes.duplicate()
	copy.tribe = source.tribe
	copy.school = source.school
	copy.cost = new_cost
	copy.attack = source.attack
	copy.health = source.health
	copy.durability = source.durability
	copy.collectible = source.collectible
	copy.keywords = source.keywords.duplicate()
	copy.effects = source.effects.duplicate()
	copy.growth_rule = source.growth_rule.duplicate(true)
	copy.raw = source.raw.duplicate(true)
	return copy


func _act_if_kill(action: Dictionary, context: Dictionary) -> Dictionary:
	## 复合战吼：上一次伤害是否击杀随从。
	var last: Dictionary = context.get("_last_damage", {})
	var matched := int(last.get("kills", 0)) > 0
	if matched:
		YXActionSequence.run(action.get("then", []), registry, context)
	return {"ok": true, "matched": matched}


func _act_buff_per_kill(action: Dictionary, context: Dictionary) -> Dictionary:
	## 每击杀一个随从，来源随从获得对应属性。
	var last: Dictionary = context.get("_last_damage", {})
	var count := int(last.get("kills", 0))
	return _buff_source_per_count(action, context, count)


func _act_buff_per_damage_dealt(action: Dictionary, context: Dictionary) -> Dictionary:
	## 每造成 1 点伤害，来源随从获得对应属性。
	var last: Dictionary = context.get("_last_damage", {})
	var count := int(last.get("dealt", 0))
	return _buff_source_per_count(action, context, count)


func _buff_source_per_count(action: Dictionary, context: Dictionary, count: int) -> Dictionary:
	var source: Variant = context.get("source", null)
	if not source is YXMinionState or count <= 0:
		return {"ok": true, "buffed": false, "count": count}
	var minion: YXMinionState = source
	var atk_bonus := int(action.get("attack", 0)) * count
	var hp_bonus := int(action.get("health", 0)) * count
	minion.attack += atk_bonus
	if hp_bonus != 0:
		minion.health += hp_bonus
		minion.max_health += hp_bonus
	queue.emit(
		"minion_buffed", _source_id(context), "buff_per_count_action",
		[minion.owner_index],
		{"instance_id": minion.instance_id, "attack": atk_bonus, "health": hp_bonus, "count": count}
	)
	return {"ok": true, "buffed": true, "count": count, "attack": atk_bonus, "health": hp_bonus}


func _act_skill_cost_next(action: Dictionary, context: Dictionary) -> Dictionary:
	## 下一个技能费用修正（星祈侍从 -1 可叠加）。
	var player := state.players[_owner(context)]
	player.next_skill_cost_delta += int(action.get("value", 0))
	queue.emit(
		"skill_cost_modified", _source_id(context), "skill_cost_next_action",
		[player.player_index], {"delta": player.next_skill_cost_delta}
	)
	return {"ok": true, "delta": player.next_skill_cost_delta}


func _act_spell_damage_next_skill(action: Dictionary, context: Dictionary) -> Dictionary:
	## 下一个技能伤害加成（火灵学徒 +1 可叠加）。
	var player := state.players[_owner(context)]
	player.next_skill_damage_bonus += int(action.get("value", 1))
	queue.emit(
		"skill_damage_modified", _source_id(context), "spell_damage_next_skill_action",
		[player.player_index], {"bonus": player.next_skill_damage_bonus}
	)
	return {"ok": true, "bonus": player.next_skill_damage_bonus}


func _act_choose_mode_upgrade(action: Dictionary, context: Dictionary) -> Dictionary:
	## 抉择模式升级（荒野之主：本局先执行一项再执行另一项）。
	var player := state.players[_owner(context)]
	player.choose_mode_modifier = {
		"mode": str(action.get("mode", "do_both_sequential")),
		"scope": str(action.get("scope", "this_game")),
		"turn": state.turn_number,
	}
	queue.emit(
		"choose_mode_upgraded", _source_id(context), "choose_mode_upgrade_action",
		[player.player_index], player.choose_mode_modifier.duplicate()
	)
	return {"ok": true, "mode": player.choose_mode_modifier["mode"], "scope": player.choose_mode_modifier["scope"]}


func _act_repeat_first_choose_effect_this_turn(action: Dictionary, context: Dictionary) -> Dictionary:
	## 荒野祭司：重复本回合第一个抉择所执行的动作。
	var owner := _owner(context)
	var player := state.players[owner]
	if player.first_choice_turn != state.turn_number or player.first_choice_actions_this_turn.is_empty():
		return {"ok": true, "repeated": false, "reason": "本回合没有可重复的抉择效果"}
	var actions: Array = player.first_choice_actions_this_turn.duplicate(true)
	var choice_context := context.duplicate()
	choice_context["chosen"] = player.first_choice_target
	var results := YXActionSequence.run(actions, registry, choice_context)
	return {"ok": true, "repeated": true, "results": results}


func _act_choose_one(action: Dictionary, context: Dictionary) -> Dictionary:
	if choice == null:
		return {"ok": false, "reason": "抉择服务未装配"}
	var owner := _owner(context)
	var options := choice.build_options(action, state, owner, context)
	if options.is_empty():
		return {"ok": false, "reason": "抉择没有可选分支"}
	for option in options:
		var raw_actions: Variant = option.get("option", [])
		option["actions"] = raw_actions if raw_actions is Array else [raw_actions]
	pending_interaction = {
		"kind": "choice",
		"owner": owner,
		"options": options,
		"spell_context": bool(context.get("spell_context", false)),
		"original_card": context.get("card"),
		"target_after_choice": bool(action.get("target_after_choice", false)),
		"source": context.get("source", null),
		"chosen": context.get("chosen", null),
	}
	return {"ok": true, "options": options.size()}


func _act_gain_coin(action: Dictionary, context: Dictionary) -> Dictionary:
	var player := state.players[_owner(context)]
	var value := maxi(0, int(action.get("value", 0)))
	var temporary := str(action.get("kind", "")) == "temp"
	if not temporary or action.get("cap_rule", "") != "allow_overflow":
		var cap := YXPlayerState.MAX_COIN_CAP
		if bool(action.get("strict_no_overflow", false)):
			cap = player.coin_cap
		value = mini(value, maxi(0, cap - player.available_coins()))
	if temporary:
		player.temp_coins += value
	else:
		player.current_coins += value
	queue.emit(
		"coins_gained", _source_id(context), "gain_coin_action",
		[player.player_index], {"value": value, "kind": str(action.get("kind", "coin_gain"))}
	)
	return {"ok": true, "value": value, "available": player.available_coins()}


func _act_delayed_debuff(action: Dictionary, context: Dictionary) -> Dictionary:
	if str(action.get("when", "")) != "next_turn_coin_gain":
		return {"ok": false, "reason": "不支持的延迟减益时点"}
	var player := state.players[_owner(context)]
	player.coin_gain_penalty += max(0, -int(action.get("value", 0)))
	return {"ok": true, "next_turn_penalty": player.coin_gain_penalty}


func _act_reset_hero_power(action: Dictionary, _context: Dictionary) -> Dictionary:
	var player := state.players[_owner(_context)]
	player.hero_power_used_this_turn = false
	return {"ok": true, "player": player.player_index}


func _act_damage_bonus_per_friendly_minion(action: Dictionary, context: Dictionary) -> Dictionary:
	var owner := _owner(context)
	var count := 0
	for minion in state.players[owner].battlefield:
		if minion is YXMinionState and not minion.is_dead() and not minion.removed:
			count += 1
	var damage := count * int(action.get("value", 1))
	if damage <= 0:
		return {"ok": true, "bonus_damage": 0}
	var damage_action := action.duplicate(true)
	damage_action["value"] = damage
	var result := _act_damage(damage_action, context)
	result["bonus_damage"] = damage
	return result


func _act_set_stat(action: Dictionary, context: Dictionary) -> Dictionary:
	var targets := resolver.resolve(action.get("target", "chosen_minion"), context)
	for target in targets:
		if target is YXMinionState and str(action.get("stat", "")) == "attack":
			var before: int = target.attack
			target.attack = maxi(0, int(action.get("value", 0)))
			target.temporary_attack = 0
			note_spell_target(target, context, target.attack != before)
			if target.attack > before:
				notify_attack_gain(target)
	return {"ok": not targets.is_empty()}


func _act_road_damage(action: Dictionary, context: Dictionary) -> Dictionary:
	var chosen: YXMinionState = context.get("chosen")
	var targets: Array = [chosen]
	targets.append_array(resolver.resolve("opposite_of_chosen", context))
	if chosen.slot in YXPlayerState.CENTER_SLOTS:
		targets.append(state.players[state.opponent_index(_owner(context))])
	return _damage_to(targets, int(action.get("value", 5)), context)


func _damage_to(targets: Array, value: int, context: Dictionary) -> Dictionary:
	context["_damage_targets"] = targets
	var result := _act_damage({"value": value}, context)
	context.erase("_damage_targets")
	return result


func _act_missiles(action: Dictionary, context: Dictionary) -> Dictionary:
	var owner := _owner(context)
	var hits := int(action.get("hits", 1))
	var distinct := int(action.get("distinct_targets", 0))
	if distinct > 0:
		var picks: Array = []
		var candidates := resolver.resolve("all_enemy_minions", context)
		while not candidates.is_empty() and picks.size() < distinct:
			picks.append(candidates.pop_at(state.rng.next_int(0, candidates.size() - 1)))
		var remaining := hits
		var amounts: Dictionary = {}
		for index in picks.size():
			var shares := picks.size() - index - 1
			var amount := int(action.get("per_target", remaining if shares == 0 else state.rng.next_int(1, remaining - shares)))
			remaining -= amount
			amounts[picks[index]] = amount
		context["_damage_amounts"] = amounts
		if not picks.is_empty():
			var settled := _damage_to(picks, 0, context)
			context.erase("_damage_amounts")
			return settled
		context.erase("_damage_amounts")
	else:
		for hit in hits:
			var picks := resolver.resolve("all_enemy_minions", context)
			if bool(action.get("heroes", false)):
				picks.append(state.players[state.opponent_index(owner)])
			if not picks.is_empty():
				var settled := _damage_to([picks[state.rng.next_int(0, picks.size() - 1)]], 1, context)
				if settled.has("resume_actions"):
					var rest := action.duplicate()
					rest["hits"] = hits - hit - 1
					settled["resume_actions"] = [rest] if int(rest["hits"]) > 0 else []
					return settled
	return {"ok": true}


func _act_generate_pool(action: Dictionary, context: Dictionary) -> Dictionary:
	var owner := _owner(context)
	var player := state.players[owner]
	var class_id := str(action.get("class_id", ""))
	var type := str(action.get("card_type", ""))
	var pool: Array = db.get_collectible_cards().filter(func(def: YXCardDef):
		return def.card_type == type and (class_id.is_empty() or def.classes.has(class_id)))
	var count := YXPlayerState.HAND_LIMIT if bool(action.get("fill_hand", false)) else int(action.get("count", 1))
	var added := 0
	while added < count and player.hand.size() < YXPlayerState.HAND_LIMIT and not pool.is_empty():
		var def: YXCardDef = pool[state.rng.next_int(0, pool.size() - 1)]
		var cost := int(action.get("set_cost", def.cost + int(action.get("cost_delta", 0))))
		var card := state.make_card(_copy_def_with_cost(def, maxi(0, cost)), owner, "hand")
		card.expires_at_end = bool(action.get("expires", false))
		player.add_drawn_card(card)
		added += 1
	return {"ok": true, "added": added}


func _act_draw_filtered(action: Dictionary, context: Dictionary) -> Dictionary:
	var player := state.players[_owner(context)]
	var keyword := str(action.get("keyword", ""))
	for index in range(player.deck.size() - 1, -1, -1):
		if player.deck[index].card_def.keywords.has(keyword):
			var card: YXCardInstance = player.deck.pop_at(index)
			player.add_drawn_card(card)
			return {"ok": true, "instance_id": card.instance_id}
	return {"ok": true}


func _act_spell_discount(action: Dictionary, context: Dictionary) -> Dictionary:
	var player := state.players[_owner(context)]
	if bool(action.get("expires_this_turn", false)):
		player.temporary_spell_discount += int(action.get("value", 0))
	else:
		player.next_spell_discount += int(action.get("value", 0))
	return {"ok": true}


func _act_deck_spell_discount(action: Dictionary, context: Dictionary) -> Dictionary:
	for card in state.players[_owner(context)].deck:
		if card.card_def.card_type == "spell":
			card.card_def = _copy_def_with_cost(card.card_def, maxi(0, card.card_def.cost - int(action.get("value", 0))))
	return {"ok": true}


func _act_arm_card_rule(action: Dictionary, context: Dictionary) -> Dictionary:
	var card: YXCardInstance = context.get("card", context.get("source"))
	var player := state.players[_owner(context)]
	player.armed_card_rules.append({
		"rule": str(action.get("rule", "")), "card_id": card.get_id(),
		"hidden": card.card_def.keywords.has("secret") or card.card_def.keywords.has("sidequest"),
		"progress": 0, "stage": 0, "instance_id": card.instance_id,
	})
	return {"ok": true}


func _act_transform_minion(action: Dictionary, context: Dictionary) -> Dictionary:
	var target: YXMinionState = context.get("chosen")
	var def := _resolve_summon_def(str(action.get("token", "")))
	if target == null or def == null:
		return {"ok": false}
	var fresh := YXMinionState.create(def, target.owner_index, target.slot, target.instance_id)
	fresh.card_instance = state.make_card(def, target.card_instance.owner_index if target.card_instance else target.owner_index, "battlefield")
	fresh.summoning_sick = target.summoning_sick
	fresh.attacks_this_turn = target.attacks_this_turn
	fresh.borrowed_slot = target.borrowed_slot
	fresh.borrowed_until_turn = target.borrowed_until_turn
	target.mark_removed()
	state.players[target.owner_index].battlefield[target.slot] = fresh
	return {"ok": true}


func _act_twin_spell(_action: Dictionary, context: Dictionary) -> Dictionary:
	var original: YXCardInstance = context.get("card", context.get("source"))
	if original == null or original.twin_copy:
		return {"ok": true}
	var copy := state.make_card(original.card_def, original.owner_index, "hand")
	copy.twin_copy = true
	state.players[original.owner_index].add_drawn_card(copy)
	return {"ok": true}


func _act_freeze_neighbors(_action: Dictionary, context: Dictionary) -> Dictionary:
	var center := _act_freeze({"target": "chosen_minion"}, context)
	_act_freeze({"target": "adjacent_of_chosen"}, context)
	return center


func _act_draw_on_kill(_action: Dictionary, context: Dictionary) -> Dictionary:
	if int(context.get("_last_damage", {}).get("kills", 0)) > 0:
		return _act_draw({"value": 1}, context)
	return {"ok": true}


func _act_damage_drawn_cost(_action: Dictionary, context: Dictionary) -> Dictionary:
	var card: YXCardInstance = context.get("_last_drawn_card")
	if card == null:
		return {"ok": true}
	return _act_damage({"value": card.card_def.cost, "target": "chosen"}, context)


func _act_shuffle_named(action: Dictionary, context: Dictionary) -> Dictionary:
	var def := db.get_card(str(action.get("card", "")))
	if def == null:
		return {"ok": false}
	var owner := _owner(context)
	var player := state.players[owner]
	for _index in int(action.get("count", 1)):
		player.deck.insert(state.rng.next_int(0, player.deck.size()), state.make_card(def, owner, "deck"))
	return {"ok": true}


func _act_shadowflame(_action: Dictionary, context: Dictionary) -> Dictionary:
	var target: YXMinionState = context.get("chosen")
	var damage := target.attack
	var destroyed := _act_destroy({"target": "chosen_friendly_minion"}, context)
	var scorch := {"type": "damage", "value": damage, "target": "all_enemy_minions"}
	if destroyed.has("resume_actions"):
		destroyed["resume_actions"] = [scorch]
		return destroyed
	return _act_damage(scorch, context)


func _act_borrow_minion(action: Dictionary, context: Dictionary) -> Dictionary:
	var target: YXMinionState = context.get("chosen")
	var owner := _owner(context)
	var slot := _first_empty_slot(state.players[owner])
	if slot < 0 or target == null or target.owner_index == owner:
		return {"ok": false}
	var reclaiming := target.borrowed_slot >= 0
	var rounds := int(action.get("turns", 0))
	target.borrowed_slot = -1 if reclaiming else target.slot
	target.borrowed_until_turn = -1 if reclaiming else state.players[owner].turn_count + rounds
	target.sick_before_borrow = target.summoning_sick
	state.players[target.owner_index].battlefield[target.slot] = null
	target.owner_index = owner
	target.slot = slot
	target.summoning_sick = rounds > 0
	state.players[owner].battlefield[slot] = target
	return {"ok": true}


func _act_death_choice(action: Dictionary, context: Dictionary) -> Dictionary:
	var options: Array = []
	var labels := ["对随机两个敌方随从各造成3点伤害", "对敌方英雄造成5点伤害"]
	for index in action["options"].size():
		options.append({"label": labels[index], "actions": [action["options"][index]], "available": true})
	_queue_mandatory_choice({
		"owner": _owner(context), "source_id": _source_id(context),
		"title": "末影龙 · 选择亡语效果", "options": options,
	})
	return {"ok": true}


func offer_directed_damage(owner: int, source_id: String, title: String, value: int, target_kind: String) -> void:
	_queue_mandatory_choice({
		"owner": owner, "source_id": source_id, "title": "%s · 选择%d点伤害的目标" % [title, value],
		"spell_context": true, "target_kind": target_kind,
		"actions": [{"type": "damage", "value": value, "target": target_kind}],
	})


func _queue_mandatory_choice(interaction: Dictionary) -> void:
	interaction["kind"] = "choice"
	interaction["public"] = true
	mandatory_choices.append(interaction)
	state.pending_mandatory_choices += 1


func add_minion_mirror_to_hand(target: YXMinionState, owner: int) -> void:
	var def := _minion_mirror_def(target)
	state.players[owner].add_drawn_card(state.make_card(def, owner, "hand"))


func summon_mirror(target: YXMinionState, owner: int) -> void:
	var player := state.players[owner]
	var slot := _first_empty_slot(player)
	if slot < 0:
		return
	var def := _minion_mirror_def(target)
	var card := state.make_card(def, owner, "battlefield")
	var copy := YXMinionState.create(def, owner, slot, card.instance_id)
	copy.card_instance = card
	copy.max_health = target.max_health
	copy.frozen = target.frozen
	copy.marked = target.marked
	copy.reborn_used = target.reborn_used
	player.battlefield[slot] = copy
	if deaths.dispatcher != null:
		deaths.dispatcher.register_entity_effects(copy)
	queue.emit("minion_summoned", def.id, "mirror_summon", [owner], {"slot": slot, "instance_id": copy.instance_id})


func _minion_mirror_def(target: YXMinionState) -> YXCardDef:
	var def := _copy_def_with_cost(target.card_def, target.card_def.cost)
	def.attack = state.minion_attack(target)
	def.health = target.health
	def.keywords = target.keywords.duplicate()
	return def


func _act_double_stats(action: Dictionary, context: Dictionary) -> Dictionary:
	for target in resolver.resolve(action.get("target", "chosen_minion"), context):
		if target is YXMinionState:
			target.attack *= 2
			target.health *= 2
			target.max_health *= 2
	return {"ok": true}


func _act_heal_full(action: Dictionary, context: Dictionary) -> Dictionary:
	return _act_heal({"value": state.players[_owner(context)].max_health, "target": action.get("target", "own_hero")}, context)


func _act_reflect_damage(action: Dictionary, context: Dictionary) -> Dictionary:
	return _act_damage({"value": state.players[_owner(context)].last_turn_damage_taken, "target": action["target"]}, context)


func _act_damage_restriction(_action: Dictionary, context: Dictionary) -> Dictionary:
	var player := state.players[_owner(context)]
	player.no_damage_start = player.turn_count + 1
	player.no_damage_end = player.turn_count + 2
	return {"ok": true}


func _act_spell_damage_aura(action: Dictionary, context: Dictionary) -> Dictionary:
	var player := state.players[_owner(context)]
	if bool(action.get("after_restriction", false)):
		player.pending_spell_damage += int(action.get("value", 0))
	else:
		player.spell_damage += int(action.get("value", 0))
	return {"ok": true}


func _act_hero_attack_buff(action: Dictionary, context: Dictionary) -> Dictionary:
	state.players[_owner(context)].temporary_attack += int(action.get("value", 0))
	return {"ok": true}


func _act_reduce_coin_cap(action: Dictionary, context: Dictionary) -> Dictionary:
	var player := state.players[_owner(context)]
	player.coin_cap_reduction += int(action.get("value", 1))
	player.coin_cap = maxi(0, player.coin_cap - int(action.get("value", 1)))
	player.current_coins = mini(player.coin_cap, player.current_coins)
	return {"ok": true}


func _act_reduce_coins(action: Dictionary, context: Dictionary) -> Dictionary:
	var owner := _owner(context)
	if action.get("target") == "opponent":
		owner = state.opponent_index(owner)
	var player := state.players[owner]
	var amount := mini(player.available_coins(), int(action.get("value", 1)))
	player.spend_coins(amount)
	return {"ok": true, "reduced": amount}


func _act_aura_until_next_turn(_action: Dictionary, context: Dictionary) -> Dictionary:
	state.players[_owner(context)].copy_enemy_plays_on_turn = state.turn_number + 1
	return {"ok": true}


func _act_random_card_from_discard(action: Dictionary, context: Dictionary) -> Dictionary:
	var owner := _owner(context)
	var from := owner if action.get("source") == "own" else state.opponent_index(owner)
	return _act_random_card_from_zone(state.players[from].discard, action, owner)


func _act_random_card_from_deck(action: Dictionary, context: Dictionary) -> Dictionary:
	var owner := _owner(context)
	var from := owner if action.get("source") == "own" else state.opponent_index(owner)
	return _act_random_card_from_zone(state.players[from].deck, action, owner)


func _act_random_card_from_zone(zone: Array[YXCardInstance], action: Dictionary, owner: int) -> Dictionary:
	if zone.is_empty():
		return {"ok": true}
	var card: YXCardInstance = zone.pop_at(state.rng.next_int(0, zone.size() - 1))
	var player := state.players[owner]
	card.owner_index = owner
	if action.get("send", "hand") == "own_discard":
		card.zone = "discard"
		player.discard.append(card)
	else:
		player.add_drawn_card(card)
	return {"ok": true}


func _act_reincarnation_fire(action: Dictionary, context: Dictionary) -> Dictionary:
	var resolved := context.duplicate()
	resolved["_revive_damaged"] = true
	return _act_damage(action, resolved)


func _act_explosion_rift(action: Dictionary, context: Dictionary) -> Dictionary:
	var chosen: Variant = context.get("chosen")
	var neighbors := resolver.resolve("adjacent_of_chosen", context)
	_act_damage(action, context)
	if chosen is YXMinionState and int(context.get("_last_damage", {}).get("kills", 0)) > 0:
		return _damage_to(neighbors, 2, context)
	return {"ok": true}


func _choose_discard(action: Dictionary, context: Dictionary) -> Dictionary:
	var owner := _owner(context)
	var chooser := state.opponent_index(owner) if action.get("chooser") == "opponent" else owner
	var player := state.players[chooser]
	var count := mini(int(action.get("value", 1)), player.hand.size())
	var after: Array = action.get("after_discard", [])
	if count <= 0:
		YXActionSequence.run(after, registry, context)
		return {"ok": true}
	offer_discard_choice(chooser, owner, count, _source_id(context), after)
	return {"ok": true}


func offer_discard_choice(chooser: int, owner: int, count: int, source_id: String, after: Array) -> void:
	_queue_mandatory_choice({
		"owner": chooser, "effect_owner": owner, "source_id": source_id,
		"title": "选择要弃置的牌 · 还需选择%d张" % count,
		"discard_remaining": count, "actions": after,
	})


func notify_attack_gain(minion: YXMinionState) -> void:
	var owner := state.players[minion.owner_index]
	if owner.nami_turn != state.turn_number:
		owner.nami_turn = state.turn_number
		owner.nami_triggers = 0
	if owner.nami_triggers >= 2:
		return
	for supporter in owner.battlefield:
		if supporter is YXMinionState and supporter != minion and supporter.card_def.id == "min_haizhigenamei" and not supporter.is_dead() and not supporter.silenced:
			owner.nami_triggers += 1
			minion.health += 1
			minion.max_health += 1
			queue.emit("minion_buffed", supporter.card_def.id, "buff_action", [owner.player_index],
				{"instance_id": minion.instance_id, "attack": 0, "health": 1})
			return


func _defer_card_actions(resume_actions: Array, context: Dictionary) -> void:
	if not resume_actions.is_empty() and not mandatory_choices.is_empty():
		var choice_to_finish: Dictionary = mandatory_choices.back()
		var continuations: Array = choice_to_finish.get("continuations", [])
		continuations.append({"actions": resume_actions, "context": context.duplicate()})
		choice_to_finish["continuations"] = continuations


func resume_card_actions(continuations: Array, waiting_before_resolution: int) -> void:
	if continuations.is_empty():
		return
	if mandatory_choices.size() > waiting_before_resolution:
		var new_choice: Dictionary = mandatory_choices.back()
		var scheduled: Array = new_choice.get("continuations", [])
		scheduled.append_array(continuations)
		new_choice["continuations"] = scheduled
		return
	for index in continuations.size():
		var entry: Dictionary = continuations[index]
		var waiting_before := mandatory_choices.size()
		YXActionSequence.run(entry["actions"], registry, entry["context"])
		if mandatory_choices.size() > waiting_before:
			resume_card_actions(continuations.slice(index + 1), waiting_before)
			break


func _act_feitong_wisdom(action: Dictionary, context: Dictionary) -> Dictionary:
	var hero: YXPlayerState = context.get("chosen")
	if hero == null:
		return {"ok": false}
	var result := _act_damage(action, context)
	if not hero.is_dead():
		hero.health = absi(hero.health)
	return result


func _act_attack_from_health(action: Dictionary, context: Dictionary) -> Dictionary:
	for target in resolver.resolve(action["target"], context):
		var before: int = target.attack
		target.attack = target.health - (state.minion_attack(target) - target.attack)
		target.temporary_attack = 0
		note_spell_target(target, context, target.attack != before)
		if target.attack > before:
			notify_attack_gain(target)
	return {"ok": true}


func _act_copy_enemy_deck(action: Dictionary, context: Dictionary) -> Dictionary:
	var owner := _owner(context)
	var pool := state.players[state.opponent_index(owner)].deck.duplicate()
	for _i in mini(int(action["value"]), pool.size()):
		var original: YXCardInstance = pool.pop_at(state.rng.next_int(0, pool.size() - 1))
		var copy := state.make_card(original.card_def, owner, "hand")
		copy.corrupted = original.corrupted
		copy.twin_copy = original.twin_copy
		state.players[owner].add_drawn_card(copy)
	return {"ok": true}


func _act_shadow_hero_power(_action: Dictionary, context: Dictionary) -> Dictionary:
	var player := state.players[_owner(context)]
	player.hero_skill_override = {
		"name": "暗影之力", "cost": player.hero_def.skill.get("cost", 2), "text": "造成2点伤害。",
		"effects": [{"trigger": "hero_power", "actions": [{"type": "damage", "value": 2, "target": "chosen"}]}],
	}
	return {"ok": true}


func _act_return_minions(action: Dictionary, context: Dictionary) -> Dictionary:
	for target in resolver.resolve(action["target"], context):
		if not target is YXMinionState or target.is_dead() or target.removed:
			continue
		var card: YXCardInstance = target.card_instance
		var owner: int = card.owner_index if card != null else target.owner_index
		var player := state.players[owner]
		state.players[target.owner_index].battlefield[target.slot] = null
		target.mark_removed()
		if card == null:
			card = state.make_card(target.card_def, owner)
		var delta := int(action.get("cost_delta", 0))
		if delta != 0:
			card.card_def = _copy_def_with_cost(card.card_def, maxi(0, card.card_def.cost + delta))
		if action.get("destination", "hand") == "deck":
			card.zone = "deck"
			player.deck.insert(state.rng.next_int(0, player.deck.size()), card)
		else:
			player.add_drawn_card(card)
	return {"ok": true}


func _act_silence_minions(action: Dictionary, context: Dictionary) -> Dictionary:
	for target in resolver.resolve(action["target"], context):
		if not target is YXMinionState or target.is_dead() or target.removed:
			continue
		var missing: int = target.max_health - target.health
		target.silenced = true
		target.keywords.clear()
		target.stealth = false
		target.reborn = false
		target.frozen = false
		target.marked = false
		target.attack = target.card_def.attack
		target.temporary_attack = 0
		target.temporary_keywords.clear()
		target.dynamic_attack_bonus = 0
		target.max_health = target.card_def.health
		target.health = maxi(1, target.max_health - missing)
		if deaths.dispatcher != null:
			deaths.dispatcher.listeners = deaths.dispatcher.listeners.filter(func(listener): return int(listener["entry_order"]) != target.instance_id)
	return {"ok": true}


func _act_damage_by_health(action: Dictionary, context: Dictionary) -> Dictionary:
	var targets := resolver.resolve(action["target"], context)
	var values := {}
	for target in targets:
		values[target] = target.health
	var damage_context := context.duplicate()
	damage_context["_damage_amounts"] = values
	return _damage_to(targets, 0, damage_context)


func _act_control_minion(action: Dictionary, context: Dictionary) -> Dictionary:
	var owner := _owner(context)
	var slot := _first_empty_slot(state.players[owner])
	if slot < 0:
		return {"ok": true}
	for target in resolver.resolve(action["target"], context):
		if not target is YXMinionState or target.is_dead() or target.removed:
			continue
		state.players[target.owner_index].battlefield[target.slot] = null
		target.owner_index = owner
		target.slot = slot
		target.borrowed_slot = -1
		target.borrowed_until_turn = -1
		target.summoning_sick = true
		state.players[owner].battlefield[slot] = target
		break
	return {"ok": true}


func _act_increase_coin_cap(action: Dictionary, context: Dictionary) -> Dictionary:
	var player := state.players[_owner(context)]
	var growth := mini(maxi(0, int(action.get("value", 0))), YXPlayerState.MAX_COIN_CAP - player.coin_cap)
	player.coin_cap_growth += growth
	player.coin_cap += growth
	return {"ok": true, "growth": growth}


func _act_blade_flurry(_action: Dictionary, context: Dictionary) -> Dictionary:
	var player := state.players[_owner(context)]
	if player.equipment == null:
		return {"ok": false, "reason": "需要装备武器"}
	var attack := player.equipment.card_def.attack
	player.equipment.zone = "discard"
	player.discard.append(player.equipment)
	player.equipment = null
	return _act_damage({"value": attack, "target": "all_enemy_minions"}, context)


func _act_summon_random_tribe(action: Dictionary, context: Dictionary) -> Dictionary:
	var pool := db.get_collectible_cards().filter(func(def):
		return def.card_type == "minion" and def.tribe == action["tribe"])
	if pool.is_empty():
		return {"ok": true}
	var picked: YXCardDef = pool[state.rng.next_int(0, pool.size() - 1)]
	return _act_summon({"token": picked.id}, context)


func minion_event(trigger: String, owner: int, damaged: YXMinionState = null, event_context: Dictionary = {}) -> void:
	var sources: Array = [damaged] if damaged != null else state.players[owner].battlefield.duplicate()
	for minion in sources:
		if not minion is YXMinionState or minion.removed or minion.silenced or (minion.is_dead() and damaged == null):
			continue
		for effect in minion.card_def.effects:
			if effect.trigger == trigger:
				var context := event_context.duplicate()
				context.merge({"owner_index": owner, "source": minion, "source_id": minion.card_def.id}, true)
				YXActionSequence.run(effect.actions, registry, context)


func minion_received_damage(minion: YXMinionState) -> void:
	minion_event("self_damaged", minion.owner_index, minion)


func minion_died(minion: YXMinionState) -> void:
	var player := state.players[minion.owner_index]
	for seat in state.players:
		seat.beast_bounties.erase(minion.instance_id)
	if minion.reborn and not minion.reborn_used:
		minion_event("before_reborn", minion.owner_index, minion)
	if minion.card_def.id == "tok_hunzhong":
		player.soul_seeds_died += 1
	if minion.card_def.tribe == "undead":
		player.dead_undead_this_turn += 1
		if minion.card_def.collectible:
			player.dead_undead.append(minion.card_def)
	if minion.card_def.tribe == "beast":
		player.dead_beasts_this_turn += 1
		minion_event("friendly_beast_died", minion.owner_index)


func minion_combat(attacker: YXMinionState, defender: YXMinionState, dealt: int) -> void:
	if attacker.owner_index != defender.owner_index and defender.is_dead() and attacker.card_def.tribe == "beast":
		var player := state.players[attacker.owner_index]
		var bounty := int(player.beast_bounties.get(defender.instance_id, 0))
		player.beast_bounties.erase(defender.instance_id)
		if bounty > 0:
			YXActionSequence.run([{"type": "draw", "value": bounty}], registry,
				{"owner_index": attacker.owner_index, "source_id": "min_shangjinfabuyuan"})
	minion_event("after_minion_combat", attacker.owner_index, attacker, {"chosen": defender, "combat_damage": dealt})
