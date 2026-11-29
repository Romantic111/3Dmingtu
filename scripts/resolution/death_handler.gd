class_name YXDeathHandler
extends RefCounted
## 统一死亡阶段处理器（里程碑 3）。
##
## 权威死亡流程（实现计划 §3 / 用户裁定）：
## 1. 集中检索：一次伤害事件后不立即逐个清理，而是先把所有死亡实体登记到待处理队列。
## 2. 按入场顺序建队：以随从 instance_id（全局递增，等于入场先后）旧→新排序。
## 3. 亡语逐个结算：对每个死亡随从单独分发 deathrattle。
## 4. 衍生死亡嵌套：亡语造成伤害可能产生新的死亡，立即递归进入新的死亡阶段。
## 5. 复生：首次死亡跳过亡语，带 reborn 的随从 1 血原位回场；复生体当回合不能攻击。
## 6. 归弃/移除：普通死亡移出战场并进弃牌堆；被移除的随从绕过死亡、亡语、
##    复生与弃牌堆，直接消失。
##
## 胜负检查不在此处进行：死亡阶段运行在攻击/召唤原子内部，胜负只在原子边界检查。

var state: YXGameState = null
var queue: YXEventQueue = null
var on_death: Callable
var dispatcher: YXTriggerDispatcher = null
var errors: Array[String] = []

# 当前待处理死亡实体。由 register_death 集中登记，process_deaths 消费。
var _pending: Array = []
# 防止死亡阶段重入（衍生链用递归在同一个 process_deaths 内完成）。
var _processing: bool = false


func _init(
	game_state: YXGameState,
	event_queue: YXEventQueue,
	trigger_dispatcher: YXTriggerDispatcher = null
) -> void:
	state = game_state
	queue = event_queue
	dispatcher = trigger_dispatcher


func register_death(minion: YXMinionState) -> void:
	## 集中登记一个死亡实体。允许重复调用，内部去重；已处理的不重复入队。
	if minion == null or not minion is YXMinionState:
		return
	if minion.death_processed:
		return
	if not minion.is_dead() and not minion.removed:
		return
	if not _pending.has(minion):
		_pending.append(minion)


func has_pending() -> bool:
	return not _pending.is_empty()


func process_deaths() -> void:
	## 执行完整死亡阶段。可被伤害动作在原子内部重复调用以处理衍生死亡链。
	if _processing:
		return
	_processing = true
	while not _pending.is_empty() and state.pending_mandatory_choices == 0:
		_process_one_batch()
	_processing = false


func _process_one_batch() -> void:
	## 取出当前批次快照，按入场顺序旧→新结算一批死亡。
	var batch: Array = _pending.duplicate()
	_pending.clear()
	batch.sort_custom(func(left, right):
		return left.instance_id < right.instance_id
	)
	for index in batch.size():
		var minion: YXMinionState = batch[index]
		if minion.death_processed:
			continue
		_resolve_death(minion)
		if state.pending_mandatory_choices > 0:
			_pending.append_array(batch.slice(index + 1))
			break


func _resolve_death(minion: YXMinionState) -> void:
	## 结算单个死亡实体：移除绕过 → 亡语 → 复生 → 归弃。
	if minion.removed:
		# 移除：直接消失，不写亡语/复生，不进弃牌堆。
		_remove_from_board(minion)
		minion.death_processed = true
		queue.emit(
			"minion_removed", minion.card_def.id, "remove_bypasses_death",
			[minion.owner_index],
			{
				"instance_id": minion.instance_id,
				"slot": minion.slot,
				"deathrattle_executed": false,
				"reborn": false,
			}
		)
		return

	minion.death_processed = true
	# 先从战场槽位移除，亡语看到的是“已死亡/离场”的实体。
	_remove_from_board(minion)
	if on_death.is_valid():
		on_death.call(minion)

	# 亡语：为每个带 deathrattle 的效果块分发事件。里程碑 2 时 dispatcher
	# 只登记延迟；里程碑 3 任务 16 起重接真实动作执行。
	var executed := false
	if dispatcher != null and not (minion.reborn and not minion.reborn_used) and _has_deathrattle(minion):
		executed = true
		_dispatch_deathrattle(minion)
		# 亡语可能触发衍生死亡链（亡语造成伤害），在原子内继续结算。
		if not _pending.is_empty() and state.pending_mandatory_choices == 0:
			_process_one_batch()

	# 复生：跳过首次亡语，1 血原位回场，当回合不能攻击。
	if minion.reborn and not minion.reborn_used:
		var slot := minion.slot
		var player := state.players[minion.owner_index]
		if slot >= 0 and slot < YXPlayerState.BATTLEFIELD_SLOTS and player.battlefield[slot] == null:
			minion.revive_in_place()
			player.battlefield[slot] = minion
			if minion.card_instance != null:
				minion.card_instance.zone = "battlefield"
			queue.emit(
				"minion_reborn", minion.card_def.id, "reborn_without_deathrattle",
				[minion.owner_index],
				{
					"instance_id": minion.instance_id,
					"slot": slot,
					"deathrattle_executed": executed,
					"health": minion.health,
					"cannot_attack_this_turn": true,
				}
			)
			return

	# 普通死亡：进入弃牌堆。
	if minion.card_instance != null:
		minion.card_instance.zone = "discard"
		state.players[minion.card_instance.owner_index].discard.append(minion.card_instance)
	# 无亡语随从沿用里程碑 2 的 action 名，保持既有日志回归测试兼容。
	var action_name := "no_effect_death_cleanup" if not executed else "death_to_discard"
	queue.emit(
		"minion_died", minion.card_def.id, action_name,
		[minion.owner_index],
		{
			"instance_id": minion.instance_id,
			"slot": minion.slot,
			"deathrattle_executed": executed,
			"reborn": false,
		}
	)


func _remove_from_board(minion: YXMinionState) -> void:
	## 将随从从战场槽位移除（不处理区域归属，由调用方决定弃牌/移除）。
	var player := state.players[minion.owner_index]
	if minion.slot >= 0 and minion.slot < YXPlayerState.BATTLEFIELD_SLOTS:
		if player.battlefield[minion.slot] == minion:
			player.battlefield[minion.slot] = null


func _has_deathrattle(minion: YXMinionState) -> bool:
	## 判断随从是否持有 deathrattle 效果块。
	if minion.card_def == null or minion.silenced:
		return false
	for effect in minion.card_def.effects:
		if effect.trigger == "deathrattle":
			return true
	return false


func _dispatch_deathrattle(minion: YXMinionState) -> void:
	var context := {
		"owner_index": minion.owner_index, "source": minion, "chosen": null,
		"source_instance": minion.instance_id, "source_id": minion.card_def.id,
	}
	for effect in minion.card_def.effects:
		if effect.trigger != "deathrattle":
			continue
		for action in effect.actions:
			if action.get("type") != "death_choice":
				continue
			queue.emit("death_choice", minion.card_def.id, "offer_death_choice", [minion.owner_index])
			dispatcher.actions.execute(action, context)
			return
	dispatcher.dispatch("deathrattle", context, minion.card_def.id)
