class_name YXEventQueue
extends RefCounted
## 结算事件队列。
## - 同批事件按入场顺序（entry_order）旧到新排序；
## - 队列锁定期间不允许开启新原子；
## - 衍生事件在当前事件之后立即深度优先结算；
## - 胜负检查只允许在 settle_atomic 的队列清空之后执行。


var state: YXGameState = null
var log: YXLogService = null
var pending: Array[Dictionary] = []
var processing: bool = false
var locked: bool = false
var errors: Array[String] = []
var handler: Callable = Callable()


func _init(game_state: YXGameState = null) -> void:
	state = game_state
	log = state.log if state != null else YXLogService.new()


func emit(
	event: String,
	source_id: String,
	action: String = "",
	targets: Array = [],
	data: Dictionary = {},
	entry_order: int = -1
) -> Dictionary:
	## 追加待结算事件，同时写入统一 JSONL 日志。
	var phase := state.phase if state != null else ""
	var rng_step := state.rng.current_step() if state != null and state.rng != null else 0
	var entry := log.record(phase, event, source_id, action, targets, data, rng_step)
	entry["entry_order"] = entry_order if entry_order >= 0 else int(entry["seq"])
	pending.append(entry)
	return entry


func set_handler(dispatch: Callable) -> void:
	## 设置事件分发器。效果解释器后续在这里注册 trigger 监听。
	handler = dispatch


func has_pending() -> bool:
	return not pending.is_empty()


func is_locked() -> bool:
	return locked


func drain(dispatch: Callable = Callable()) -> bool:
	## 清空当前待结算队列。若已在结算中则拒绝，防止外部重入。
	if processing:
		errors.append("事件队列正在结算，禁止重入 drain")
		return false
	if dispatch.is_valid():
		handler = dispatch
	processing = true
	locked = true
	while not pending.is_empty():
		_process_batch()
	processing = false
	locked = false
	return true


func settle_atomic(
	instruction: String,
	enqueue: Callable,
	dispatch: Callable = Callable(),
	victory_check: Callable = Callable()
) -> bool:
	## 原子结算：一个指令的全部事件 + 其全部衍生链 DFS 彻底返回。
	## victory_check 只在队列清空、atomic_end 记录之后调用。
	if processing or locked:
		errors.append("原子结算冲突：" + instruction)
		return false
	var atomic_phase := state.phase if state != null else ""
	log.record(atomic_phase, "atomic_begin", instruction, "begin", [], {"instruction": instruction})
	if dispatch.is_valid():
		handler = dispatch
	enqueue.call(self)
	var drained := drain()
	log.record(atomic_phase, "atomic_end", instruction, "end", [], {"instruction": instruction})
	if victory_check.is_valid():
		victory_check.call()
	return drained and errors.is_empty()


func _process_batch() -> void:
	## 取出当前批次快照并清空 pending；这是“队列锁定”的实现。
	var batch: Array = pending.duplicate()
	pending.clear()
	batch.sort_custom(func(left, right): return int(left["entry_order"]) < int(right["entry_order"]))
	for entry in batch:
		_dispatch(entry)
		# 衍生事件立即深度优先：先清空衍生链，再处理同批下一个旧事件。
		if not pending.is_empty():
			_process_batch()


func _dispatch(entry: Dictionary) -> void:
	## 分发单个事件。当前阶段没有效果解释器时仅保证队列出队与日志完整。
	if not handler.is_valid():
		return
	handler.call(entry, self)
