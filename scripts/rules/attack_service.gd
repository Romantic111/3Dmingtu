class_name YXAttackService
extends RefCounted
## 随从攻击流程。
## 覆盖：召唤失调、每随从每回合一次、嘲讽/潜行目标合法性、飞行越嘲讽、
## 冲锋/突袭、攻击后破隐、互相伤害、统一死亡清理与原子边界胜负检查。
## 英雄作为攻击发起方在本里程碑不开放。


var state: YXGameState = null
var queue: YXEventQueue = null
var dispatcher: YXTriggerDispatcher = null
var death_handler: YXDeathHandler = null
var before_attack: Callable
var before_hero_attack: Callable
var after_hero_kill: Callable
var after_minion_combat: Callable
var errors: Array[String] = []


func _init(
	game_state: YXGameState,
	event_queue: YXEventQueue,
	deaths: YXDeathHandler,
	trigger_dispatcher: YXTriggerDispatcher = null
) -> void:
	## 死亡处理器强制注入：攻击服务不再自建，死亡流程由唯一 YXDeathHandler 统一负责。
	assert(deaths != null, "攻击服务必须注入死亡处理器")
	state = game_state
	queue = event_queue
	death_handler = deaths
	dispatcher = trigger_dispatcher


func validate_attack(attacker: YXMinionState, target_type: String, target_index: int = -1) -> Dictionary:
	## 攻击前完整合法性校验，返回 ok/reason。UI 目标高亮后续复用本函数。
	if state.game_over:
		return {"ok": false, "reason": "对局已结束"}
	if state.phase != "main":
		return {"ok": false, "reason": "只能在主体阶段攻击"}
	if attacker == null:
		return {"ok": false, "reason": "攻击者不存在"}
	if attacker.owner_index != state.active_index:
		return {"ok": false, "reason": "只能用当前行动玩家的随从攻击"}
	if not state.players[attacker.owner_index].battlefield.has(attacker):
		return {"ok": false, "reason": "攻击者不在战场上"}
	if attacker.has_keyword("random_minion_attack"):
		return {"ok": false, "reason": "该随从只能自动随机攻击随从"}
	if attacker.reborn_attack_lock or attacker.attacks_this_turn >= attacker.attack_limit():
		return {"ok": false, "reason": "该随从本回合已攻击"}
	if attacker.frozen:
		return {"ok": false, "reason": "该随从被冻结"}
	if state.players[attacker.owner_index].damage_is_restricted():
		return {"ok": false, "reason": "当前不能造成伤害"}
	if state.minion_attack(attacker) <= 0:
		return {"ok": false, "reason": "攻击力为 0"}
	var has_charge := state.minion_has_charge(attacker)
	var has_rush := state.minion_has_rush(attacker)
	if attacker.summoning_sick and not has_charge and not has_rush:
		return {"ok": false, "reason": "召唤失调，本回合不能攻击"}
	# 设计文档裁定：冲锋优先于突袭。同时具备 charge 与 rush 时按冲锋处理，
	# 入场当回合可以直接攻击英雄，不受突袭的“只能攻击随从”限制。
	if attacker.summoning_sick and has_rush and not has_charge and target_type == "hero":
		return {"ok": false, "reason": "突袭随从入场当回合不能攻击英雄"}

	if target_type == "hero":
		var restriction := state.minion_hero_attack_restriction(attacker)
		if not restriction.is_empty():
			return {"ok": false, "reason": restriction}
		var opponent := state.players[state.opponent_index(attacker.owner_index)]
		if opponent.is_dead():
			return {"ok": false, "reason": "目标英雄已死亡"}
		if _active_taunts(attacker.owner_index).size() > 0 and not attacker.has_keyword("flying"):
			return {"ok": false, "reason": "必须先攻击嘲讽随从"}
		return {"ok": true}

	if target_type != "minion":
		return {"ok": false, "reason": "未知攻击目标类型"}
	if target_index < 0 or target_index >= YXPlayerState.BATTLEFIELD_SLOTS:
		return {"ok": false, "reason": "目标位置非法"}
	var defender = state.players[state.opponent_index(attacker.owner_index)].battlefield[target_index]
	if defender == null or not defender is YXMinionState:
		return {"ok": false, "reason": "目标位置没有随从"}
	if defender.stealth:
		return {"ok": false, "reason": "不能攻击潜行随从"}
	if _active_taunts(attacker.owner_index).size() > 0 and not defender.has_keyword("taunt") and not attacker.has_keyword("flying"):
		return {"ok": false, "reason": "必须先攻击嘲讽随从"}
	return {"ok": true, "target": defender}


func attack(attacker: YXMinionState, target_type: String, target_index: int = -1) -> Dictionary:
	## 执行一次攻击。攻击指令是一个原子；胜负只在原子边界检查。
	var validation := validate_attack(attacker, target_type, target_index)
	if not bool(validation["ok"]):
		return validation
	var defender = validation.get("target", null)
	var execute := func(event_queue: YXEventQueue):
		_execute_attack(event_queue, attacker, target_type, target_index, defender)
	var victory := func():
		state.check_victory()
	var settled := queue.settle_atomic(
		"attack:" + str(attacker.instance_id), execute, Callable(), victory
	)
	if not settled:
		errors.append("攻击原子结算失败：" + str(attacker.instance_id))
		return {"ok": false, "reason": "攻击原子结算失败"}
	return {"ok": true, "target_type": target_type, "target_index": target_index}


func attack_random_minion(attacker: YXMinionState, on_summon: bool = false) -> void:
	## 由出牌或回合开始的原子调用，向现有攻击流程提交一个随机目标。
	var owner := state.players[attacker.owner_index]
	if state.game_over or attacker.owner_index != state.active_index or not owner.battlefield.has(attacker):
		return
	if attacker.is_dead() or attacker.removed or attacker.frozen or attacker.reborn_attack_lock:
		return
	if attacker.attacks_this_turn >= attacker.attack_limit() or (attacker.summoning_sick and not on_summon):
		return
	if owner.damage_is_restricted() or state.minion_attack(attacker) <= 0:
		return
	var candidates: Array[YXMinionState] = []
	for player in state.players:
		for minion in player.battlefield:
			if minion is YXMinionState and minion != attacker and not minion.is_dead() and not minion.removed:
				if player == owner or not minion.stealth:
					candidates.append(minion)
	if not candidates.is_empty():
		var defender := candidates[state.rng.next_int(0, candidates.size() - 1)]
		_execute_attack(queue, attacker, "minion", defender.slot, defender)



func hero_attack(attacker_index: int, target_type: String, target_index: int = -1) -> Dictionary:
	var options := legal_hero_targets(attacker_index)
	if not options.has({"type": target_type, "index": target_index}):
		return {"ok": false, "reason": "英雄无法攻击该目标"}
	var player := state.players[attacker_index]
	var enemy := state.players[state.opponent_index(attacker_index)]
	var execute := func(event_queue: YXEventQueue):
		player.hero_attacked = true
		var power := player.hero_attack_value()
		event_queue.emit("attack_declared", player.hero_def.id, "hero_attack", [attacker_index, enemy.player_index],
			{"target_type": target_type, "target_index": target_index, "attack_value": power})
		var target: Variant = enemy if target_type == "hero" else enemy.battlefield[target_index]
		if before_hero_attack.is_valid():
			before_hero_attack.call(attacker_index, target_type, target)
		if target is YXMinionState:
			state.damage_minion(target, power)
			if not enemy.damage_is_restricted() and player.take_damage(state.minion_attack(target), target.owner_index) > 0 and target.stealth:
				target.remove_stealth()
			var killed: bool = target.is_dead()
			death_handler.register_death(target)
			death_handler.process_deaths()
			if killed and after_hero_kill.is_valid():
				after_hero_kill.call(attacker_index, target)
		else:
			var before := enemy.health
			enemy.take_damage(power, attacker_index)
			event_queue.emit("hero_damaged", player.hero_def.id, "hero_attack", [enemy.player_index], {"damage": before - enemy.health, "health_before": before, "health_after": enemy.health})
		if player.equipment != null:
			player.equipment.remaining_durability -= 1
			if player.equipment.remaining_durability <= 0:
				player.equipment.zone = "discard"
				player.discard.append(player.equipment)
				player.equipment = null
	var settled := queue.settle_atomic("hero_attack", execute, Callable(), state.check_victory)
	return {"ok": settled}


func legal_hero_targets(owner: int) -> Array:
	if state.game_over or state.active_index != owner or state.phase != "main":
		return []
	var player := state.players[owner]
	if player.hero_attack_value() <= 0 or player.hero_attacked or player.damage_is_restricted():
		return []
	var enemy := state.players[state.opponent_index(owner)]
	var taunts := _active_taunts(owner)
	var targets: Array = []
	if taunts.is_empty():
		targets.append({"type": "hero", "index": -1})
	for target in enemy.battlefield:
		if target is YXMinionState and not target.stealth and (taunts.is_empty() or taunts.has(target)):
			targets.append({"type": "minion", "index": target.slot})
	return targets


func legal_targets(attacker: YXMinionState) -> Array:
	## 输出合法目标列表，供 UI 高亮；只做合法性，不做 UI。
	var result: Array = []
	if not bool(validate_attack(attacker, "hero")["ok"]):
		pass
	else:
		result.append({"type": "hero", "index": -1})
	var opponent := state.players[state.opponent_index(attacker.owner_index)]
	for slot in opponent.battlefield.size():
		if bool(validate_attack(attacker, "minion", slot)["ok"]):
			result.append({"type": "minion", "index": slot})
	return result


func _execute_attack(
	event_queue: YXEventQueue,
	attacker: YXMinionState,
	target_type: String,
	target_index: int,
	defender: Variant
) -> void:
	## 原子内的实际攻击结算；攻击触发与死亡效果由统一分发器和死亡处理器结算。
	event_queue.emit(
		"attack_declared", attacker.card_def.id, "minion_attack",
		[attacker.owner_index, defender.owner_index if defender is YXMinionState else state.opponent_index(attacker.owner_index)],
		{
			"attacker_instance": attacker.instance_id,
			"defender_instance": defender.instance_id if defender is YXMinionState else -1,
			"target_type": target_type,
			"target_index": target_index,
			"attack_value": state.minion_attack(attacker),
		}
	)
	attacker.attacks_this_turn += 1
	if attacker.stealth:
		attacker.remove_stealth()
		event_queue.emit(
			"stealth_removed", attacker.card_def.id, "attack_breaks_stealth",
			[attacker.owner_index], {"instance_id": attacker.instance_id}
		)
	if before_attack.is_valid() and bool(before_attack.call(attacker, target_type, defender)):
		return
	if target_type == "hero":
		var opponent := state.players[state.opponent_index(attacker.owner_index)]
		var health_before := opponent.health
		var armor_before := opponent.armor
		opponent.armor = maxi(0, opponent.armor - state.passive_value(attacker, "attack_hero_armor_strip"))
		opponent.take_damage(state.minion_attack(attacker), attacker.owner_index)
		event_queue.emit(
			"hero_damaged", attacker.card_def.id, "minion_attacks_hero",
			[opponent.player_index],
			{
				"damage": state.minion_attack(attacker),
				"health_before": health_before,
				"health_after": opponent.health,
				"armor_before": armor_before,
				"armor_after": opponent.armor,
			}
		)
		return

	if defender == null or not defender is YXMinionState:
		return
	var target_minion: YXMinionState = defender
	var attacker_health_before := attacker.health
	var defender_health_before := target_minion.health
	var dealt := state.damage_minion(target_minion, state.minion_attack(attacker))
	if attacker.has_keyword("trample") and state.minion_attack(attacker) > defender_health_before:
		state.players[target_minion.owner_index].take_damage(state.minion_attack(attacker) - defender_health_before, attacker.owner_index)
	if not state.players[target_minion.owner_index].damage_is_restricted() and state.damage_minion(attacker, state.minion_attack(target_minion)) > 0 and target_minion.stealth:
		target_minion.remove_stealth()
	event_queue.emit(
		"minion_damaged", attacker.card_def.id, "mutual_minion_damage",
		[attacker.owner_index, target_minion.owner_index],
		{
			"attacker_instance": attacker.instance_id,
			"defender_instance": target_minion.instance_id,
			"attacker_health_before": attacker_health_before,
			"attacker_health_after": attacker.health,
			"defender_health_before": defender_health_before,
			"defender_health_after": target_minion.health,
		}
	)
	if dispatcher != null:
		# on_attack_minion 是指定 trigger；当前没有效果监听时不执行动作。
		dispatcher.dispatch(
			"on_attack_minion",
			{
				"owner_index": attacker.owner_index,
				"source": attacker,
				"chosen": target_minion,
				"chosen_slot": target_index,
			},
			attacker.card_def.id
		)
	# 集中登记双方死亡实体，再统一进入死亡阶段。
	# 死亡阶段负责：入场顺序建队 → 亡语 → 衍生死亡嵌套 → 复生 → 归弃/移除。
	death_handler.register_death(target_minion)
	death_handler.register_death(attacker)
	if after_minion_combat.is_valid():
		after_minion_combat.call(attacker, target_minion, dealt)
	death_handler.process_deaths()


func _active_taunts(owner_index: int) -> Array:
	## 潜行使嘲讽无效：潜行的嘲讽随从不计入嘲讽限制。
	var result: Array = []
	var opponent := state.players[state.opponent_index(owner_index)]
	for minion in opponent.battlefield:
		if minion == null or not minion is YXMinionState:
			continue
		if minion.has_keyword("taunt") and not minion.stealth:
			result.append(minion)
	return result
