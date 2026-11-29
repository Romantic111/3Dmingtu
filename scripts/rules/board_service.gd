class_name YXBoardService
extends RefCounted
## 战场服务：召唤入场与满场失败。
## 里程碑 3：随从入场后注册其效果监听并分发 battlecry（真实执行由 dispatcher 完成），
## 随后分发 after_play_minion。战吼目标存活复检由 YXActionSequence 负责。


var state: YXGameState = null
var queue: YXEventQueue = null
var dispatcher: YXTriggerDispatcher = null
var errors: Array[String] = []


func _init(game_state: YXGameState, event_queue: YXEventQueue, trigger_dispatcher: YXTriggerDispatcher = null) -> void:
	state = game_state
	queue = event_queue
	dispatcher = trigger_dispatcher


func summon(card_instance: YXCardInstance, slot: int, context: Dictionary = {}) -> Dictionary:
	## 将卡牌实例召唤到指定战场位。己方 7 位已满时召唤失败，被召唤物消失。
	if card_instance == null or card_instance.card_def == null:
		return {"ok": false, "reason": "召唤缺少卡牌实例"}
	var owner_index := card_instance.owner_index
	var player := state.players[owner_index]
	if slot < 0 or slot >= YXPlayerState.BATTLEFIELD_SLOTS:
		return {"ok": false, "reason": "战场位置非法", "slot": slot}
	if player.battlefield[slot] != null:
		return {"ok": false, "reason": "战场位置已被占用", "slot": slot}
	var entered: Array[YXMinionState] = []
	var enqueue := func(event_queue: YXEventQueue):
		if player.battlefield[slot] != null:
			event_queue.emit(
				"summon_failed", card_instance.get_id(), "slot_occupied",
				[owner_index], {"slot": slot, "instance_id": card_instance.instance_id}
			)
			return
		var minion := YXMinionState.create(card_instance.card_def, owner_index, slot, card_instance.instance_id)
		minion.card_instance = card_instance
		if card_instance.corrupted:
			var upgrade: Dictionary = card_instance.card_def.raw.get("corrupt_upgrade", {})
			minion.attack += int(upgrade.get("attack", 0))
			minion.health += int(upgrade.get("health", 0))
			minion.max_health += int(upgrade.get("health", 0))
			var keyword := str(upgrade.get("keyword", "windfury" if card_instance.card_def.id == "min_mengqin" else ""))
			if not keyword.is_empty() and not minion.has_keyword(keyword):
				minion.keywords.append(keyword)
		entered.append(minion)
		card_instance.zone = "battlefield"
		player.battlefield[slot] = minion
		player.minions_played_this_turn += 1
		event_queue.emit(
			"minion_summoned", card_instance.get_id(), "summon_minion",
			[owner_index],
			{"slot": slot, "instance_id": card_instance.instance_id, "summoning_sick": minion.summoning_sick}
		)
		if dispatcher != null:
			# 注册随从自身的亡语/光环等效果监听（battlecry 只在此次入场触发一次）。
			dispatcher.register_entity_effects(minion)
			# 战吼：从手牌入场时触发。context 携带 source/owner/chosen 供条件与目标解析。
			var battlecry_context: Dictionary = context.duplicate(true)
			battlecry_context["source"] = minion
			battlecry_context["owner_index"] = owner_index
			battlecry_context["source_instance"] = minion.instance_id
			dispatcher.dispatch("battlecry", battlecry_context, card_instance.get_id())
			# 入场后 trigger（如黄泉刷新技能）。
			var after_context: Dictionary = context.duplicate(true)
			after_context["source"] = minion
			after_context["owner_index"] = owner_index
			after_context.erase("source_instance")
			dispatcher.dispatch("after_play_minion", after_context, card_instance.get_id())
	var victory := func():
		state.check_victory()
	var settled := queue.settle_atomic("summon:" + card_instance.get_id(), enqueue, Callable(), victory)
	if not settled:
		errors.append("召唤原子结算失败：" + card_instance.get_id())
		return {"ok": false, "reason": "召唤原子结算失败"}
	if entered.is_empty():
		return {"ok": false, "reason": "召唤失败", "slot": slot}
	return {
		"ok": true,
		"minion": entered[0],
		"slot": slot,
		"instance_id": card_instance.instance_id,
	}
