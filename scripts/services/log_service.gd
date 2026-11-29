class_name YXLogService
extends RefCounted
## 统一日志服务。每个结算步骤记录为单行 JSON，字段固定：
## seq / phase / event / source_id / action / targets / data / rng_step


var lines: Array[String] = []
var seq: int = 0


func record(
	phase: String,
	event: String,
	source_id: String,
	action: String,
	targets: Array = [],
	data: Dictionary = {},
	rng_step: int = 0
) -> Dictionary:
	## 记录一条统一格式日志并返回该事件字典。
	seq += 1
	var entry := {
		"seq": seq,
		"phase": phase,
		"event": event,
		"source_id": source_id,
		"action": action,
		"targets": targets,
		"data": data,
		"rng_step": rng_step,
	}
	lines.append(JSON.stringify(entry))
	return entry


func to_jsonl() -> String:
	## 输出 JSONL 文本；后续导出与自动比对使用同一格式。
	return "\n".join(lines)


func clear() -> void:
	lines.clear()
	seq = 0
