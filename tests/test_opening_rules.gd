extends SceneTree

const Database = preload("res://scripts/data/card_database.gd")
const Controller = preload("res://scripts/engine/match_controller.gd")

var _failures := 0
var _passes := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var db := Database.load_from_path("res://data/card_library_v0.1.2.json")
	var controller := Controller.new(db)
	var deck := []
	deck.resize(30)
	deck.fill("min_youlang")
	_check(controller.start_match(["hero_feitong", "hero_huangquan"], [deck, deck], 113, 0), "支持绯瞳开局")
	_check(db.heroes.size() == 10 and db.heroes.values().all(func(hero): return hero.health == 30), "十位英雄均为 30 生命")

	var opening := controller.get_view(0)
	var original: int = opening["pending_interaction"]["cards"][0]["instance_id"]
	_check(opening["phase"] == "mulligan" and opening["pending_interaction"]["cards"].size() == 3, "先手三张并先调度")
	_check(controller.get_view(1)["pending_interaction"]["hidden"], "相反座位看不到起手候选")
	_check(not controller.issue_command({"type":"end_turn"}).ok, "调度未完成时不能结束回合")
	_check(controller.issue_command({"type":"mulligan","instance_ids":[original]}).ok, "选择一张调度")
	_check(controller.get_view(0)["players"][1]["hand_cards"].is_empty(), "换手不泄露后手的牌")
	controller.issue_command({"type":"acknowledge_handoff"})
	var second_opening: Dictionary = controller.get_active_view()["pending_interaction"]
	_check(second_opening["cards"].size() == 3, "后手有三张可换牌")
	var retained: Array = second_opening.get("retained_system_cards", [])
	_check(retained.size() == 1 and retained[0]["card_id"] == "sys_haqi", "后手调度中可见哈气")
	var haqi_id := int(retained[0]["instance_id"])
	_check(not controller.issue_command({"type": "mulligan", "instance_ids": [haqi_id]}).ok, "哈气不能被调度")
	controller.issue_command({"type":"mulligan"})
	controller.issue_command({"type":"acknowledge_handoff"})
	var view := controller.get_active_view()
	var hand: Array = view["players"][0]["hand_cards"]
	_check(view["phase"] == "main" and hand.size() == 3 and view["players"][0]["deck_count"] == 27, "先手首回合不抽牌")
	_check(not hand.any(func(card): return card["instance_id"] == original), "调度不会立即抽回同一张牌")
	_check(view["players"][0]["current_coins"] == 3 and view["players"][0]["coin_cap"] == 3, "先手首回合 3/3")

	_check(not controller.issue_command({"type": "hero_power"}).ok, "绯瞳需要选择英雄")
	_check(controller.issue_command({"type": "hero_power", "chosen": {"type": "hero", "player": 1}}).ok, "绯瞳支付2费指定敌方英雄")
	_check(controller.state.players[1].health == 25 and controller.state.players[0].available_coins() == 1, "超高校级的智慧造成5点伤害")

	var draw_def := YXCardDef.from_dict({
		"id":"test_draw_effect", "name":"抽牌测试", "effects":[{"trigger":"on_draw","actions":[{"type":"gain_armor","value":1}]}]
	}, "minion")
	var seat := controller.state.players[1]
	seat.deck.append(controller.state.make_card(draw_def, 1))
	_check(controller.issue_command({"type":"end_turn"}).ok, "结束先手回合")
	controller.issue_command({"type":"acknowledge_handoff"})
	view = controller.get_active_view()
	_check(view["players"][1]["hand_count"] == 5 and view["players"][1]["current_coins"] == 3, "后手首回合抽一张且 3/3")
	_check(seat.armor == 1, "正式抽牌分发自身 on_draw")
	var second_hand: Array = view["players"][1]["hand_cards"]
	_check(second_hand.any(func(card): return card["instance_id"] == haqi_id and card["card_id"] == "sys_haqi"), "同一张哈气保留到后手首回合")
	_check(controller.issue_command({"type": "play_card", "instance_id": haqi_id}).ok and seat.available_coins() == 4, "后手能以零费使用哈气获得一枚临时杀币")
	_check(not controller.resolve_turn_timeout(1, 1).ok, "超时接口拒绝过期回合")
	_check(controller.resolve_turn_timeout(1, 2, 1).ok and controller.state.winner_index == 0, "授权的超时判负接口生效")

	seat.current_coins = 11
	seat.temp_coins = 0
	controller.registry.execute({"type":"gain_coin","value":4,"kind":"temp"}, {"owner_index":1})
	_check(seat.available_coins() == 12, "普通临时增益最高到 12")
	controller.registry.execute(db.get_card("sys_haqi").effects[0].actions[0], {"owner_index":1})
	_check(seat.available_coins() == 13, "哈气可使临时可用数超过 12")
	seat.clear_temp_coins()
	_check(seat.available_coins() == 11 and seat.coin_cap == 3, "清除临时杀币不改变永久上限")

	var special := Controller.new(db)
	special.start_match(["hero_feitong", "hero_huangquan"], [deck, deck], 7, 0, false)
	_check(special.state.request_special_victory(1) and not special.state.game_over, "登记特殊胜利等待结算边界")
	special.state.check_victory()
	_check(special.state.game_over and special.state.winner_index == 1, "边界结算特殊胜利")
	print("新规则断言通过：%d；失败：%d" % [_passes, _failures])
	quit(0 if _failures == 0 else 1)


func _check(ok: bool, description: String) -> void:
	if ok:
		_passes += 1
		print("[PASS] ", description)
	else:
		_failures += 1
		push_error("[FAIL] " + description)
