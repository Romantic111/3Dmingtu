class_name YXTriggerDispatcher
extends RefCounted
## trigger 监听分发器。
## - battlecry / deathrattle 从里程碑 3 起真实执行动作（接条件求值器 + 动作注册表 +
##   YXActionSequence 目标存活复检）；里程碑 2 曾仅登记延迟；
## - 其余指定 trigger 可分发到已注册动作处理器；
## - 监听按入场顺序（entry_order）旧到新执行；
## - 衍生事件仍通过 YXEventQueue 深度优先结算。
##
## 上下文隔离（里程碑 3 重构）：
## 旧实现用单一成员 _current_context，嵌套分发（如亡语伤害致死→再次 dispatch）会
## 覆盖外层上下文，导致外层后续监听读到错误 source/owner。现改为“事件携带式 +
## 栈式”双保险：每个事件按 seq 绑定独立 context 快照（_context_by_seq），并且
## _context_stack 记录当前正在处理的 context，供动作处理器查询当前栈帧。
## handle_event 只从事件自身 seq 取上下文，因此无论嵌套多深都不会互相污染。


const SUPPORTED_TRIGGERS: Array[String] = [
	"battlecry", "deathrattle", "on_play", "passive", "hero_power",
	"after_play_minion", "on_friendly_kill_marked", "on_attack_minion",
	"opponent_play_card", "on_draw", "friendly_healed", "self_damaged", "friendly_beast_died", "friendly_spell_cast", "own_turn_ended",
	"friendly_choice_played", "before_reborn", "after_minion_combat",
]
var state: YXGameState = null
var queue: YXEventQueue = null
var conditions: YXConditionEvaluator = null
var actions: YXActionRegistry = null
var listeners: Array[Dictionary] = []
var errors: Array[String] = []

# 事件携带式：seq -> context 快照。每个分发事件独立持有自己的上下文。
var _context_by_seq: Dictionary = {}
# 栈式：记录当前正在处理的上下文帧，供 current_context() 查询。
var _context_stack: Array[Dictionary] = []
# 防止嵌套 dispatch 触发重入 drain：队列已在结算时只入队，由外层 drain 统一处理。
var _nested_depth: int = 0


func _init(
	game_state: YXGameState,
	event_queue: YXEventQueue,
	condition_evaluator: YXConditionEvaluator,
	action_registry: YXActionRegistry
) -> void:
	state = game_state
	queue = event_queue
	conditions = condition_evaluator
	actions = action_registry


func register_entity_effects(minion: YXMinionState) -> int:
	## 随从入场时把其全部效果块注册为监听，entry_order 使用 instance_id（入场序号）。
	## 返回注册的效果块数量。重复注册同一实体由调用方避免。
	if minion == null or minion.card_def == null:
		return 0
	# 去重：同一实体已注册过则跳过（例如复生回场、重复召唤回调）。
	for listener in listeners:
		if int(listener["entry_order"]) == minion.instance_id:
			return 0
	var count := 0
	for effect in minion.card_def.effects:
		if register_effect(minion.card_def.id, effect, minion.instance_id):
			count += 1
	return count


func register_effect(source_id: String, effect: YXEffectBlock, entry_order: int) -> bool:
	## 注册一个效果块监听。entry_order 使用来源实体入场序号。
	if not SUPPORTED_TRIGGERS.has(effect.trigger):
		errors.append("trigger 分发器不支持：" + effect.trigger)
		return false
	if entry_order < 0:
		errors.append("entry_order 不能为负：" + source_id)
		return false
	listeners.append({
		"source_id": source_id,
		"trigger": effect.trigger,
		"effect": effect,
		"entry_order": entry_order,
	})
	return true


func dispatch(trigger: String, context: Dictionary = {}, source_id: String = "system") -> bool:
	## 发布一个 trigger 事件并结算监听。context 按事件 seq 独立绑定，不写进日志。
	## 嵌套分发（队列已在结算）时只入队，由外层 drain 继续 DFS，避免重入。
	if not SUPPORTED_TRIGGERS.has(trigger):
		errors.append("trigger 分发器不支持：" + trigger)
		return false
	var owner_index := int(context.get("owner_index", state.active_index))
	var entry := queue.emit(
		trigger, source_id, "trigger_dispatch",
		[owner_index],
		{"trigger": trigger, "real_execution": true}
	)
	# 事件携带式：把上下文快照绑定到该事件 seq。duplicate(true) 隔离外部可变对象引用字典。
	_context_by_seq[int(entry["seq"])] = context.duplicate(true)
	queue.set_handler(Callable(self, "handle_event"))
	# 队列未结算时才主动 drain；嵌套调用交给外层 drain，避免“禁止重入”。
	if not queue.is_locked():
		var drained := queue.drain()
		return drained and _no_errors()
	# 嵌套场景：入队成功即视为成功，实际结算由外层 drain 完成。
	return true


func handle_event(event: Dictionary, event_queue: YXEventQueue) -> void:
	## 队列处理器：从事件自身携带的 context 匹配监听、求值条件并调用动作注册表。
	var trigger := str(event["event"])
	if not SUPPORTED_TRIGGERS.has(trigger):
		return
	# 事件携带式取上下文；找不到时用空字典，绝不回退到共享成员造成污染。
	var context: Dictionary = _context_by_seq.get(int(event["seq"]), {}).duplicate(true)
	_context_stack.append(context)
	_nested_depth += 1
	var ordered := _ordered_listeners()
	if trigger == "on_draw":
		for effect in context.get("draw_effects", []):
			ordered.append({
				"trigger": trigger, "entry_order": context["source_instance"],
				"source_id": str(event["source_id"]), "effect": effect,
			})
	# 实体级精确匹配：context 携带 source_instance 时，只触发该实体的监听。
	# 亡语/战吼必须绑定到具体随从，避免场上同名随从被误触发。
	var source_instance = context.get("source_instance", null)
	for listener in ordered:
		if str(listener["trigger"]) != trigger:
			continue
		if source_instance != null and int(listener["entry_order"]) != int(source_instance):
			continue
		var source_id := str(listener["source_id"])
		var effect: YXEffectBlock = listener["effect"]
		var owner_index := int(context.get("owner_index", state.active_index))
		var source = context.get("source", null)
		var satisfied := conditions.evaluate(effect.condition, state, owner_index, source, context)
		if conditions.errors.size() > 0:
			errors.append_array(conditions.errors)
			conditions.errors.clear()
		var selected_actions: Array = effect.actions if satisfied else effect.else_actions
		if not satisfied and selected_actions.is_empty():
			continue
		var action_context: Dictionary = context.duplicate(true)
		action_context["source_id"] = source_id
		action_context["effect"] = effect
		# 目标存活复检：多段动作之间锁定目标已死亡/离场则跳过指向动作，非指向照常。
		# 里程碑 2 曾用 actions.execute_actions；里程碑 3 起统一走 sequence。
		var results := YXActionSequence.run(selected_actions, actions, action_context)
		action_context["last_action_results"] = results
		# 真实执行后写统一日志，标注触发点与目标复检跳过的动作数。
		var skipped := 0
		for result in results:
			if result is Dictionary and bool(result.get("skipped", false)):
				skipped += 1
		event_queue.emit(
			"trigger_settled", source_id, "effect_settlement",
			[owner_index], {"trigger": trigger, "actions": results.size(), "skipped": skipped}
		)
	_nested_depth -= 1
	_context_stack.pop_back()
	_context_by_seq.erase(int(event["seq"]))


func current_context() -> Dictionary:
	## 供动作处理器查询当前正在处理的上下文栈帧；无帧时返回空字典。
	if _context_stack.is_empty():
		return {}
	return _context_stack.back().duplicate(true)


func nested_depth() -> int:
	## 当前嵌套分发深度，测试用于验证嵌套不污染。
	return _nested_depth


func _no_errors() -> bool:
	return errors.is_empty() and actions.errors.is_empty() and conditions.errors.is_empty()


func _ordered_listeners() -> Array:
	## 同一 trigger 的监听按入场顺序旧到新执行。
	var ordered: Array = listeners.duplicate()
	ordered.sort_custom(func(left, right):
		return int(left["entry_order"]) < int(right["entry_order"])
	)
	return ordered
