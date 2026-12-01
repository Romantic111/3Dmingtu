class_name YXTurnMachine
extends RefCounted
## 六阶段回合状态机：准备 → 开始 → 抽牌 → 主体 → 结束 → 清除。
## 每个阶段通过 YXEventQueue 发布 phase_enter 事件；阶段推进本身是一个原子。


const PHASE_ORDER: Array[String] = ["ready", "start", "draw", "main", "end", "cleanup"]

var state: YXGameState = null
var queue: YXEventQueue = null
var errors: Array[String] = []
var on_draw: Callable
var on_cleanup: Callable
var on_start_turn: Callable
var on_end_turn: Callable


func _init(game_state: YXGameState) -> void:
	assert(game_state != null, "回合状态机必须持有 GameState")
	state = game_state
	queue = YXEventQueue.new(state)


func start_match(haqi_def: YXCardDef, force_first_index: int = -1) -> bool:
	## 开始对局：随机或指定先手；双方各 3 张；后手额外获得哈气。
	if state.game_over or state.active_index >= 0:
		errors.append("对局已经开始，不能重复 start_match")
		return false
	if force_first_index != -1 and force_first_index != 0 and force_first_index != 1:
		errors.append("先手索引只能是 0、1 或 -1（随机）")
		return false
	var first_index := force_first_index if force_first_index in [0, 1] else state.rng.next_int(0, 1)
	var setup := func(event_queue: YXEventQueue):
		_setup_match(event_queue, first_index, haqi_def)
	var victory := func():
		state.check_victory()
	return queue.settle_atomic("start_match", setup, Callable(), victory) and not state.game_over


func advance_phase() -> bool:
	## 严格按 PHASE_ORDER 推进一个阶段。cleanup 原子结束后自动开始对方回合。
	if state.game_over:
		errors.append("对局已结束，不能再推进阶段")
		return false
	var current := state.phase
	if not PHASE_ORDER.has(current):
		errors.append("未知阶段，不能推进：" + current)
		return false
	var next_index := PHASE_ORDER.find(current) + 1
	if next_index >= PHASE_ORDER.size():
		errors.append("清除阶段之后必须自动进入下一回合")
		return false
	var next_phase: String = PHASE_ORDER[next_index]
	var enter := func(event_queue: YXEventQueue):
		_enter_phase(event_queue, next_phase)
	var victory := func():
		state.check_victory()
	if not queue.settle_atomic("advance_phase:" + current + "->" + next_phase, enter, Callable(), victory):
		return false
	if state.game_over:
		return false
	if next_phase == "cleanup":
		return _begin_next_turn()
	return true


func _setup_match(event_queue: YXEventQueue, first_index: int, haqi_def: YXCardDef) -> void:
	## 起手设置。作为 start_match 原子的队列内容执行。
	assert(haqi_def != null and haqi_def.id == "sys_haqi", "后手补偿牌必须是系统牌哈气")
	event_queue.emit(
		"match_start", "system", "determine_first_player",
		[first_index], {"first_player": first_index, "random": true}, first_index
	)
	for player in state.players:
		var before := player.deck.size()
		player.deck = state.rng.shuffle(player.deck)
		event_queue.emit(
			"deck_shuffle", "system", "shuffle_deck",
			[player.player_index], {"before": before, "after": player.deck.size()}
		)
	for player in state.players:
		for card in player.deck.duplicate():
			if card.card_def.keywords.has("quest") or card.card_def.keywords.has("questline"):
				player.deck.erase(card)
				player.add_drawn_card(card)
	_draw_initial_cards(event_queue, state.players[first_index], 3)
	var second_index := state.opponent_index(first_index)
	_draw_initial_cards(event_queue, state.players[second_index], 3)
	var haqi := state.make_card(haqi_def, second_index, "hand")
	state.players[second_index].hand.append(haqi)
	event_queue.emit(
		"card_created", "sys_haqi", "grant_haqi",
		[second_index], {"instance_id": haqi.instance_id, "zone": "hand"}
	)
	state.first_player_index = first_index
	state.active_index = first_index
	state.turn_number = 1
	state.phase = "ready"
	var active := state.current_player()
	active.turn_count = 1
	active.reset_coins_for_turn()
	active.hero_power_used_this_turn = false
	_reset_turn_stats(active)
	event_queue.emit(
		"phase_enter", "system", "enter_phase",
		[state.active_index], {"phase": "ready", "turn_number": state.turn_number}
	)


func _draw_initial_cards(event_queue: YXEventQueue, player: YXPlayerState, count: int) -> void:
	## 起手抽牌直接入手牌，短牌库不在起手阶段触发疲劳。
	for _index in count:
		if player.deck.is_empty():
			break
		var card := player.draw_top()
		player.add_drawn_card(card)
		event_queue.emit(
			"draw_card", "system", "initial_draw",
			[player.player_index],
			{"instance_id": card.instance_id, "card_id": card.get_id(), "zone": "hand"}
		)


func _enter_phase(event_queue: YXEventQueue, next_phase: String) -> void:
	## 进入阶段并执行该阶段的固定动作。
	state.phase = next_phase
	event_queue.emit(
		"phase_enter", "system", "enter_phase",
		[state.active_index], {"phase": next_phase, "turn_number": state.turn_number}
	)
	match next_phase:
		"start":
			if on_start_turn.is_valid():
				on_start_turn.call(state.active_index)
		"draw":
			_execute_draw_phase(event_queue)
		"end":
			if on_end_turn.is_valid():
				on_end_turn.call(state.active_index)
		"cleanup":
			_execute_cleanup_phase(event_queue)


func _execute_draw_phase(event_queue: YXEventQueue) -> void:
	## 抽牌阶段：抽 1 张；空库产生疲劳；手牌满 10 时抽到的牌直接进弃牌堆。
	if state.turn_number == 1 and state.is_first_player(state.active_index):
		return
	var player := state.current_player()
	var health_before := player.health
	var armor_before := player.armor
	var card := player.draw_top()
	if card == null:
		event_queue.emit(
			"fatigue", "system", "fatigue_damage",
			[player.player_index],
			{
				"count": player.fatigue_count,
				"damage": player.fatigue_count,
				"health_before": health_before,
				"health_after": player.health,
				"armor_before": armor_before,
				"armor_after": player.armor,
			}
		)
		return
	var route := player.add_drawn_card(card, true)
	event_queue.emit(
		"draw_card", "system", "draw_phase",
		[player.player_index],
		{"instance_id": card.instance_id, "card_id": card.get_id(), "zone": route}
	)
	if route == "discard":
		event_queue.emit(
			"hand_overflow", "system", "hand_limit_overflow",
			[player.player_index],
			{"instance_id": card.instance_id, "card_id": card.get_id(), "limit": YXPlayerState.HAND_LIMIT}
		)

	if on_draw.is_valid() and route in ["hand", "auto_cast"]:
		on_draw.call(card)


func _execute_cleanup_phase(event_queue: YXEventQueue) -> void:
	## 清除阶段：临时杀币消失；冻结随从跳过本次攻击机会后解冻；技能状态重置。
	var player := state.current_player()
	if on_cleanup.is_valid():
		on_cleanup.call(player.player_index)
	player.clear_temp_coins()
	player.temporary_attack = 0
	for seat in state.players:
		seat.last_turn_damage_taken = seat.damage_taken_this_turn
		seat.damage_taken_this_turn = 0
		seat.hero_hit_this_turn = false
		seat.dead_undead_this_turn = 0
		seat.dead_beasts_this_turn = 0
		for minion in seat.battlefield:
			if minion is YXMinionState:
				minion.attack -= minion.temporary_attack
				minion.temporary_attack = 0
				for keyword in minion.temporary_keywords:
					minion.keywords.erase(keyword)
				minion.temporary_keywords.clear()
	player.hero_power_used_this_turn = false
	var unfrozen: Array = []
	for minion in player.battlefield:
		if minion == null or not minion is YXMinionState:
			continue
		if minion.frozen and minion.attacks_this_turn < minion.attack_limit() and not minion.summoning_sick:
			minion.frozen = false
			unfrozen.append(minion.instance_id)
	event_queue.emit(
		"temp_coins_cleared", "system", "clear_temp_coins",
		[player.player_index], {"remaining": player.available_coins(), "unfrozen": unfrozen}
	)


func _begin_next_turn() -> bool:	## 清除阶段原子结束后，开始下一位玩家的回合。胜负已在此前的原子边界检查。
	var next_index := state.opponent_index(state.active_index)
	var begin := func(event_queue: YXEventQueue):
		state.active_index = next_index
		state.turn_number += 1
		state.phase = "ready"
		var player := state.current_player()
		player.turn_count += 1
		player.reset_coins_for_turn()
		player.hero_power_used_this_turn = false
		_reset_turn_stats(player)
		for minion in player.battlefield:
			if minion == null or not minion is YXMinionState:
				continue
			minion.begin_turn()
		event_queue.emit(
			"phase_enter", "system", "enter_phase",
			[next_index], {"phase": "ready", "turn_number": state.turn_number}
		)
	var victory := func():
		state.check_victory()
	return queue.settle_atomic("start_turn:" + str(next_index), begin, Callable(), victory) and not state.game_over


func _reset_turn_stats(player: YXPlayerState) -> void:
	## “本回合”统计随新回合清零，避免条件战吼读到跨回合旧值。
	player.dealt_spell_damage_this_turn = false
	player.played_choose_card_this_turn = false
	player.minions_played_this_turn = 0
	player.cards_played_this_turn = 0
	player.minion_cards_played_this_turn = 0
	player.spell_schools_this_turn.clear()
	player.choose_cards_played_this_turn = 0
	player.first_choice_actions_this_turn.clear()
	player.first_choice_source = null
	player.first_choice_spell = false
	if player.spell_discount_on_turn == player.turn_count:
		player.temporary_spell_discount += player.scheduled_spell_discount
		player.scheduled_spell_discount = 0
		player.spell_discount_on_turn = -1
	player.first_choice_turn = -1
	player.first_choice_target = null
