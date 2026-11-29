extends Node
## 硬切帧动画队列：位置、缩放和透明度逐帧跳变，不使用缓动。

const Factory = preload("res://scripts/ui/ui_factory.gd")
const A = preload("res://scripts/ui/asset_registry.gd")
const P = preload("res://scripts/ui/px_theme.gd")

var _effects: Array[Dictionary] = []


func draw_card(node: Control) -> void:
	_add("draw", node, 3, P.FRAME_DRAW)


func attack(node: Control) -> void:
	_add("attack", node, 4, P.FRAME_ATTACK)


func hit(node: Control) -> void:
	_add("hit", node, 4, P.FRAME_ATTACK)
	if node == null:
		return
	for index in 4:
		var particle := Factory.color_rect(P.C_BLOOD)
		particle.top_level = true
		particle.z_index = 100
		particle.size = Vector2(5, 5)
		particle.position = node.global_position + node.size * 0.5
		get_parent().add_child(particle)
		_add("particle", particle, 4, P.FRAME_ATTACK, {
			"velocity": Vector2((index % 2 * 2 - 1) * (6 + index * 2), -8 + index * 4),
			"owned": true,
		})


func death(slot: Control, tribe: String = "") -> void:
	if slot == null:
		return
	var ghost := Factory.pixel_panel("brown", 12, P.TINT_PANEL)
	ghost.top_level = true
	ghost.z_index = 90
	ghost.position = slot.global_position
	ghost.size = slot.size
	get_parent().add_child(ghost)
	_add("death", ghost, 4, P.FRAME_DEATH, {"owned": true})
	for index in 4:
		var smoke := Factory.texture_rect(A.icon("smoke"), Vector2(20, 20), P.C_EMBER if tribe == "demon" else P.C_SOUL)
		smoke.top_level = true
		smoke.z_index = 95
		smoke.position = ghost.position + ghost.size * 0.5 + Vector2(index * 5 - 10, 0)
		get_parent().add_child(smoke)
		_add("smoke", smoke, 4, P.FRAME_DEATH, {"owned": true, "offset": index * 4})


func legendary(node: Control) -> void:
	_add("legendary", node, 8, 0.08)


func _add(kind: String, node: Control, frames: int, frame_time: float, extra: Dictionary = {}) -> void:
	if node == null:
		return
	var effect := {
		"kind": kind,
		"node": node,
		"frames": frames,
		"frame_time": frame_time,
		"elapsed": 0.0,
		"base_position": node.position,
		"base_scale": node.scale,
		"base_modulate": node.modulate,
		"owned": bool(extra.get("owned", false)),
		"velocity": extra.get("velocity", Vector2.ZERO),
		"offset": int(extra.get("offset", 0)),
	}
	_effects.append(effect)


func _process(delta: float) -> void:
	for index in range(_effects.size() - 1, -1, -1):
		var effect := _effects[index]
		effect["elapsed"] += delta
		var raw_node: Variant = effect["node"]
		if not is_instance_valid(raw_node):
			_effects.remove_at(index)
			continue
		var node: Control = raw_node
		var frame := mini(int(effect["elapsed"] / effect["frame_time"]), effect["frames"] - 1)
		var finished: bool = effect["elapsed"] >= effect["frames"] * effect["frame_time"]
		match str(effect["kind"]):
			"draw":
				var offsets := [Vector2(0, -24), Vector2(0, -12), Vector2.ZERO]
				var scales := [Vector2(0.25, 1), Vector2(0.65, 1), Vector2.ONE]
				node.position = effect["base_position"] + offsets[frame]
				node.scale = scales[frame]
			"attack":
				var offsets := [Vector2.ZERO, Vector2(4, 0), Vector2(-4, 0), Vector2.ZERO]
				node.position = effect["base_position"] + offsets[frame]
			"hit":
				node.modulate = Color(1, 1, 1, 1) if frame == 0 else effect["base_modulate"]
			"particle":
				node.position = effect["base_position"] + effect["velocity"] * frame
				node.modulate.a = 1.0 - frame * 0.25
			"death":
				var scales := [1.0, 0.75, 0.5, 0.25]
				node.scale = Vector2.ONE * scales[frame]
				node.modulate.a = 1.0 - frame * 0.25
			"smoke":
				node.position = effect["base_position"] + Vector2(0, -8 * frame - effect["offset"])
				node.modulate.a = 1.0 - frame * 0.25
			"legendary":
				node.modulate = P.C_EMBER if frame % 2 == 0 else effect["base_modulate"]
		if finished:
			node.position = effect["base_position"]
			node.scale = effect["base_scale"]
			node.modulate = effect["base_modulate"]
			if bool(effect["owned"]):
				node.queue_free()
			_effects.remove_at(index)
