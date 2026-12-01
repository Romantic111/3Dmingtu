class_name YXGameState
extends RefCounted
## 对局总状态：双玩家、回合归属、阶段、胜负与实例 ID 分配。
## 纯逻辑类，不引用 Node / Control。


var players: Array[YXPlayerState] = []
var rng: YXRngService = null
var log: YXLogService = null

var first_player_index: int = -1
var active_index: int = -1
var pending_mandatory_choices: int = 0
var turn_number: int = 0
var phase: String = ""
var winner_index: int = -1
var is_draw: bool = false
var game_over: bool = false
var _special_winner := -1

var _next_instance_id: int = 1
var _next_board_order: int = 1

# 魂种方案A全局成长计数：第 N 次召唤的魂种为 N/N，只影响新个体，不追溯。
var hunzhong_summon_count: int = 0


static func create(hero_defs: Array, rng: YXRngService, log: YXLogService = null) -> YXGameState:
	## hero_defs 必须恰好两名英雄。
	assert(hero_defs.size() == 2, "对局必须恰好两名玩家")
	var state := YXGameState.new()
	state.rng = rng
	state.log = log if log != null else YXLogService.new()
	for index in hero_defs.size():
		assert(hero_defs[index] is YXHeroDef, "英雄定义类型错误")
		state.players.append(YXPlayerState.create(hero_defs[index], index))
	return state


func allocate_instance_id() -> int:
	## 分配全局长度递增的实例 ID。
	var value := _next_instance_id
	_next_instance_id += 1
	return value


func current_player() -> YXPlayerState:
	return players[active_index] if active_index >= 0 else null


func opponent_player() -> YXPlayerState:
	return players[1 - active_index] if active_index >= 0 and active_index <= 1 else null


func opponent_index(index: int) -> int:
	return 1 - index


func make_card(def: YXCardDef, owner: int, zone: String = "deck") -> YXCardInstance:
	## 创建卡牌实例并分配 ID。
	return YXCardInstance.create(def, owner, allocate_instance_id(), zone)


func check_victory() -> void:
	## 胜负检查：只能在原子结算边界调用，不在阶段或衍生事件中途调用。
	if game_over or pending_mandatory_choices > 0:
		return
	var dead: Array[int] = []
	for player in players:
		if player.is_dead():
			dead.append(player.player_index)
	if dead.is_empty():
		if _special_winner < 0:
			return
		winner_index = _special_winner
	elif dead.size() == players.size():
		is_draw = true
	else:
		winner_index = opponent_index(dead[0])
	game_over = true
	phase = "game_over"


func request_special_victory(index: int) -> bool:
	## 特殊牌效果登记胜利，实际判定仍在当前原子结算结束后。
	if game_over or index < 0 or index >= players.size() or _special_winner >= 0:
		return false
	_special_winner = index
	return true


func surrender(index: int) -> void:
	## 投降：立即结束对局，对方获胜。本阶段先提供状态原语，UI 后续接入。
	assert(index >= 0 and index < players.size(), "玩家索引非法")
	if game_over:
		return
	winner_index = opponent_index(index)
	game_over = true
	phase = "game_over"


func is_first_player(index: int) -> bool:
	return index == first_player_index


var on_minion_damaged: Callable


func record_entry(minion: YXMinionState) -> void:
	minion.entry_order = _next_board_order
	_next_board_order += 1


func passive_value(minion: YXMinionState, action_type: String) -> int:
	if minion == null or minion.is_dead() or minion.removed or minion.silenced:
		return 0
	for effect in minion.card_def.effects:
		if effect.trigger == "passive":
			for action in effect.actions:
				if action.get("type") == action_type:
					return int(action.get("value", 1))
	return 0


func board_passive_total(owner: int, action_type: String) -> int:
	var total := 0
	for minion in players[owner].battlefield:
		if minion is YXMinionState:
			total += passive_value(minion, action_type)
	return total


func minion_attack(minion: YXMinionState) -> int:
	var value := minion.attack
	var battlefield := players[minion.owner_index].battlefield
	for offset in [-1, 1]:
		var slot: int = minion.slot + offset
		if slot >= 0 and slot < battlefield.size() and battlefield[slot] is YXMinionState:
			value += passive_value(battlefield[slot], "adjacent_attack_aura")
	return value


func minion_has_charge(minion: YXMinionState) -> bool:
	return minion.has_keyword("charge") or (minion.card_def.tribe == "beast" and board_passive_total(minion.owner_index, "beast_charge_aura") > 0)


func minion_has_rush(minion: YXMinionState) -> bool:
	if minion.has_keyword("rush"):
		return true
	if minion.card_def.tribe != "beast":
		return false
	return players[minion.owner_index].battlefield.any(func(ally):
		return ally != minion and ally is YXMinionState and passive_value(ally, "beast_rush_aura") > 0)


func minion_hero_attack_restriction(attacker: YXMinionState) -> String:
	if attacker.attacks_this_turn == 0 and passive_value(attacker, "minion_only_first_attack") > 0:
		return "第一次攻击只能指定随从"
	if passive_value(attacker, "no_solo_hero_attack") > 0 and not players[attacker.owner_index].battlefield.any(func(ally):
		return ally is YXMinionState and ally != attacker and not ally.is_dead() and not ally.removed):
		return "需要另一名友方随从才能攻击英雄"
	return ""


func damage_minion(minion: YXMinionState, amount: int) -> int:
	var hit := minion.take_damage(amount)
	if hit > 0 and on_minion_damaged.is_valid():
		on_minion_damaged.call(minion)
	return hit
