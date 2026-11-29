class_name YXActionRegistry
extends RefCounted
## 动作注册表。动作处理器必须显式注册；未知或未注册动作报错，不允许静默跳过。
## 战吼/亡语语义在里程碑 2 保持关闭，本注册表只提供通用执行框架与安全原语。


const Vocab = preload("res://scripts/data/effect_vocabulary.gd")

var handlers: Dictionary = {}
var defer_card_actions: Callable
var errors: Array[String] = []
var executed: Array[Dictionary] = []


func register(action_type: String, handler: Callable) -> bool:
	## 注册动作处理器。action.type 必须属于规范或扩展注册表。
	if not Vocab.is_action_type(action_type):
		errors.append("不能注册未知 action.type：" + action_type)
		return false
	if handlers.has(action_type):
		errors.append("动作处理器重复注册：" + action_type)
		return false
	handlers[action_type] = handler
	return true


func has_handler(action_type: String) -> bool:
	return handlers.has(action_type)


func execute(action: Dictionary, context: Dictionary = {}) -> Dictionary:
	## 执行单个动作。处理器返回 Dictionary；框架统一补 ok/reason。
	var action_type := str(action.get("type", ""))
	if not Vocab.is_action_type(action_type):
		var message := "未知 action.type：" + action_type
		errors.append(message)
		return {"ok": false, "reason": message, "action": action}
	if not handlers.has(action_type):
		var message2 := "动作未注册处理器：" + action_type
		errors.append(message2)
		return {"ok": false, "reason": message2, "action": action}
	var result = handlers[action_type].call(action, context)
	if not result is Dictionary:
		var message3 := "动作处理器返回值必须是字典：" + action_type
		errors.append(message3)
		return {"ok": false, "reason": message3, "action": action}
	var record: Dictionary = result.duplicate()
	record["ok"] = bool(record.get("ok", true))
	record["action_type"] = action_type
	executed.append(record)
	return record


func execute_actions(actions: Array, context: Dictionary = {}) -> Array:
	## 顺序执行动作数组；一个动作失败不中断后续动作，由调用方按原子语义处理。
	var results: Array = []
	for action in actions:
		if not action is Dictionary:
			var message := "动作必须是对象"
			errors.append(message)
			results.append({"ok": false, "reason": message})
			continue
		results.append(execute(action, context))
	return results


func register_builtin_primitives() -> void:
	## 注册本里程碑需要的通用安全原语。完整效果动作在效果解释器节点接入。
	register("pay_coins", Callable(self, "_execute_pay_coins"))


func _execute_pay_coins(action: Dictionary, context: Dictionary) -> Dictionary:
	## 支付杀币原语。星祈 X 支付使用该处理器。
	var player = context.get("player", null)
	if player == null or not player is YXPlayerState:
		return {"ok": false, "reason": "pay_coins 缺少玩家上下文"}
	var amount: int = int(action.get("value", action.get("amount", 0)))
	if amount < 0:
		return {"ok": false, "reason": "支付杀币不能为负"}
	if not player.spend_coins(amount):
		return {"ok": false, "reason": "可用杀币不足", "paid": 0}
	return {"ok": true, "paid": amount}
