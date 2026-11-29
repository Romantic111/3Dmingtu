extends SceneTree

const BattleScene = preload("res://scenes/battle_screen.tscn")
const Database = preload("res://scripts/data/card_database.gd")
const Decks = preload("res://scripts/services/deck_config_service.gd")
const Controller = preload("res://scripts/engine/match_controller.gd")
const CardView = preload("res://scripts/ui/components/card_view.gd")

var _failures := 0
var _passes := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var db := Database.load_from_path("res://data/card_library_v0.1.2.json")
	var decks := Decks.load_from_path("res://data/decks.json", db)
	var controller := Controller.new(db)
	var heroes := ["hero_huangquan", "hero_aoruilian"]
	var player_decks := [decks.get_cards("deck_huangquan"), decks.get_cards("deck_aoruilian")]
	_check(controller.start_match(heroes, player_decks, 20250101, 0, false), "启动真实对局")
	var state = controller.state
	var player = state.players[0]
	var minion = state.make_card(db.get_card("min_youlang"), 0, "hand")
	var spell = state.make_card(db.get_card("spl_yinhun_zhou"), 0, "hand")
	player.hand.append(minion)
	player.hand.append(spell)
	player.current_coins = 8
	var battle = BattleScene.instantiate()
	root.add_child(battle)
	battle.setup(controller, db)
	await process_frame
	await process_frame

	var own_row := battle.get_node("BoardRow0")
	var enemy_row := battle.get_node("BoardRow1")
	_check(own_row.get_child_count() == 10 and enemy_row.get_child_count() == 10, "两排各有 10 个槽位")
	var own_last := own_row.get_node("cell_9") as Control
	var enemy_last := enemy_row.get_node("cell_9") as Control
	_check(own_last.get_global_rect().get_center().x == enemy_last.get_global_rect().get_center().x, "第 10 格上下对齐")
	var own: Control = battle.get_node("HeroPanel0")
	var enemy: Control = battle.get_node("HeroPanel1")
	_check(own.get_rect().get_center().x == enemy.get_rect().get_center().x, "双方英雄卡沿战场中轴对齐")
	var skill := battle.get_node("SkillButton") as Button
	_check(skill.get_global_rect().get_center().y == own.get_global_rect().get_center().y, "技能徽章沿英雄中线居右")
	_check(skill.get_global_rect().position.x >= own.get_global_rect().end.x and not skill.disabled, "己方技能徽章可用")
	_check(own.find_child("HealthLabel", true, false).global_position.x < own.get_global_rect().get_center().x, "英雄血量放在左上")
	var portrait := own.get_node("HeroIllustration") as TextureRect
	_check(portrait.texture != null and portrait.texture.resource_path.ends_with("hero_huangquan.png"), "英雄卡使用黄泉新头像")
	var hand = battle._hand_box
	_check(hand.get_card(minion.instance_id).get_script() == CardView, "手牌保留原卡牌控件")
	hand.get_card(minion.instance_id).pressed.emit()
	var cancel := battle.find_child("CancelSelectionButton", true, false) as Button
	_check(not cancel.disabled, "选定手牌后可取消")
	cancel.pressed.emit()
	_check(battle._selected_hand_instance < 0 and player.hand.has(minion), "取消选择不出牌")
	hand.get_card(minion.instance_id).pressed.emit()
	_click(battle.get_node("BoardRow0/cell_3"))
	var cell: Control = battle.get_node("BoardRow0/cell_3")
	var tile: Control = battle._find_board_card(minion.instance_id)
	_check(tile != null and tile.get_node("HexIllustration").polygon.size() == 6, "上场后切换为六边形裁切插画")
	if tile != null:
		var art := tile.get_node("HexIllustration") as Polygon2D
		_check(art.texture != null, "六边形包含插画")
		var cost := tile.get_node("CostBadge")
		var attack := tile.get_node("AttackBadge")
		var health := tile.get_node("HealthBadge")
		_check(cost.position.y < attack.position.y and attack.position.x < health.position.x, "费用左上、攻击左下、生命右下")
		_check(cost.get_child(0).text == str(db.get_card("min_youlang").cost), "场上费用来自卡牌定义")

	var index: int = spell.instance_id
	var spell_view: Button = hand.get_card(index)
	hand.pointer_press(index, spell_view.get_global_rect().get_center())
	hand.pointer_move(Vector2(1200, 220))
	hand.pointer_release(Vector2(1200, 220))
	_check(player.hand.has(spell), "无目标法术拖到侧栏不会误施放")
	var drop := cell.get_global_rect().get_center()
	hand.pointer_press(index, spell_view.get_global_rect().get_center())
	hand.pointer_move(drop)
	hand.pointer_release(drop)
	_check(not player.hand.has(spell), "无目标法术拖到战场可正常施放")
	var log_toggle := battle.find_child("CombatLogToggle", true, false) as Button
	log_toggle.pressed.emit()
	_check(battle.find_child("CombatLogScroll", true, false).visible, "战斗日志可展开")
	if "--capture-battle" in OS.get_cmdline_user_args():
		var preview := controller.get_active_view()
		var template: Dictionary = preview["players"][0]["battlefield"][3]
		var art_ids := {}
		for card in db.cards.values():
			if card.card_type == "minion" and not art_ids.has(card.tribe):
				art_ids[card.tribe] = card.id
		var tribes := ["human", "undead", "elemental", "demon", "dragon", "naga"]
		for i in tribes.size():
			var unit := template.duplicate()
			unit["card_id"] = art_ids.get(tribes[i], template["card_id"])
			unit["name"] = db.get_card(unit["card_id"]).name
			unit["instance_id"] = 10000 + i
			unit["attack"] = 2 + i
			unit["health"] = 6 - i
			unit["summoning_sick"] = false
			unit["can_attack"] = i % 2 == 0
			preview["players"][i % 2]["battlefield"][i + 1] = unit
		battle._refresh(preview)
		await process_frame
		await RenderingServer.frame_post_draw
		_check(root.get_texture().get_image().save_png("res://.godot/duel-layout-preview.png") == OK, "保存真实局内画面")
	battle.free()
	await process_frame
	print("局内新版断言通过：%d；失败：%d" % [_passes, _failures])
	quit(0 if _failures == 0 else 1)


func _click(control: Control) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	control.gui_input.emit(event)


func _check(condition: bool, message: String) -> void:
	if condition:
		_passes += 1
		print("[PASS] ", message)
	else:
		_failures += 1
		push_error("[FAIL] " + message)
