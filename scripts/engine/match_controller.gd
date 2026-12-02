class_name YXMatchController
extends RefCounted
## 引擎分层门面（里程碑 4）。
##
## 硬性契约（用户裁定）：
## - UI 只能调用 issue_command 发指令、subscribe 订阅事件、get_view 取只读快照；
## - UI 绝不触碰 GameState（本类不向 UI 暴露任何 RefCounted 状态对象）；
## - 引擎内部装配全部在控制器内完成，规则引擎本身不变；
## - 权威 RNG 由 start_match 注入种子，随机结果可复现；
## - 热座视角过滤：交接遮罩未确认时屏蔽私有信息；发现候选只给归属玩家。
##
## 本类仍为纯逻辑 RefCounted，不引用 Node / Control / SceneTree。

const DatabaseScript = preload("res://scripts/data/card_database.gd")
const RngScript = preload("res://scripts/services/rng_service.gd")
const LogScript = preload("res://scripts/services/log_service.gd")
const GameStateScript = preload("res://scripts/engine/game_state.gd")
const TurnMachineScript = preload("res://scripts/engine/turn_machine.gd")
const ConditionScript = preload("res://scripts/resolution/condition_evaluator.gd")
const ActionRegistryScript = preload("res://scripts/resolution/action_registry.gd")
const TriggerScript = preload("res://scripts/resolution/trigger_dispatcher.gd")
const DeathHandlerScript = preload("res://scripts/resolution/death_handler.gd")
const ExecutorScript = preload("res://scripts/resolution/effect_executor.gd")
const ActionSequenceScript = preload("res://scripts/resolution/action_sequence.gd")
const BoardServiceScript = preload("res://scripts/rules/board_service.gd")
const AttackServiceScript = preload("res://scripts/rules/attack_service.gd")
const LimitServiceScript = preload("res://scripts/resolution/limit_service.gd")
const DiscoverServiceScript = preload("res://scripts/rules/discover_service.gd")
const ChoiceServiceScript = preload("res://scripts/rules/choice_service.gd")
const StarPrayerScript = preload("res://scripts/rules/star_prayer_service.gd")

# 内部引擎对象。仅供本控制器与无 UI 测试装配使用；UI 禁止直接访问。
var db: YXCardDatabase = null
var rng: YXRngService = null
var log: YXLogService = null
var state: YXGameState = null
var machine: YXTurnMachine = null
var conditions: YXConditionEvaluator = null
var registry: YXActionRegistry = null
var deaths: YXDeathHandler = null
var dispatcher: YXTriggerDispatcher = null
var executor: YXEffectExecutor = null
var board: YXBoardService = null
var attack: YXAttackService = null
var limit: YXLimitService = null
var discover: YXDiscoverService = null
var choice: YXChoiceService = null
var star_prayer: YXStarPrayerService = null

var started: bool = false
var last_error: String = ""

var _subscribers: Array[Callable] = []
var _pending_interaction: Dictionary = {}
var _handoff_pending: bool = false
var _handoff_player: int = -1
const TURN_TIME_LIMIT_SECONDS := 75
var _timeout_streak := [0, 0]


func _init(database: YXCardDatabase = null) -> void:
	if database != null:
		assert(database.valid, "MatchController 需要校验通过的数据层")
		db = database


# ---------------------------------------------------------------------------
# 生命周期
# ---------------------------------------------------------------------------

func start_match(hero_ids: Array, decks: Array, seed: int, force_first_index: int = -1, offer_mulligan: bool = true) -> bool:
	## 装配引擎 + 注入种子 + 发牌 + 推进到先手主体阶段。
	## decks 为长度 2 的 Array[Array]，每套为 card_id 字符串数组。
	last_error = ""
	if started:
		last_error = "对局已经开始"
		return false
	if hero_ids.size() != 2 or decks.size() != 2:
		last_error = "需要恰好两名英雄与两套卡组"
		return false
	var hero_defs: Array = []
	for hid in hero_ids:
		var hero := db.get_hero(str(hid))
		if hero == null:
			last_error = "未知英雄：" + str(hid)
			return false
		hero_defs.append(hero)
	for deck in decks:
		if not deck is Array or deck.is_empty():
			last_error = "卡组必须是非空卡 id 数组"
			return false

	var priest_profiles: Array[Dictionary] = []
	for seat in 2:
		var profile := YXDeckConfigService.priest_spell_profile(hero_defs[seat].hero_class, decks[seat], db)
		var restriction := YXDeckConfigService.priest_spell_error(profile)
		if not restriction.is_empty():
			last_error = restriction
			return false
		priest_profiles.append(profile)

	rng = RngScript.new()
	rng.set_seed(seed)
	log = LogScript.new()
	state = GameStateScript.create(hero_defs, rng, log)
	machine = TurnMachineScript.new(state)
	conditions = ConditionScript.new()
	registry = ActionRegistryScript.new()
	registry.register_builtin_primitives()
	deaths = DeathHandlerScript.new(state, machine.queue)
	dispatcher = TriggerScript.new(state, machine.queue, conditions, registry)
	executor = ExecutorScript.new(state, machine.queue, registry, deaths, db)
	deaths.dispatcher = dispatcher
	board = BoardServiceScript.new(state, machine.queue, dispatcher)
	attack = AttackServiceScript.new(state, machine.queue, deaths, dispatcher)
	executor.random_minion_attack = attack.attack_random_minion
	limit = LimitServiceScript.new()
	discover = DiscoverServiceScript.new()
	choice = ChoiceServiceScript.new(conditions)
	star_prayer = StarPrayerScript.new(discover)
	executor.discover = discover
	executor.choice = choice
	machine.on_draw = _on_actual_draw
	machine.on_cleanup = _cleanup_card_rules
	machine.on_start_turn = _resolve_start_turn_attacks
	machine.on_end_turn = func(owner): executor.minion_event("own_turn_ended", owner)
	state.on_minion_damaged = executor.minion_received_damage
	deaths.on_death = executor.minion_died
	attack.before_attack = _before_card_attack
	attack.before_hero_attack = _before_hero_attack
	attack.after_hero_kill = _after_hero_kill
	attack.after_minion_combat = executor.minion_combat
	for seat in 2:
		state.players[seat].shadow_priest = priest_profiles[seat]["shadow"]
		state.players[seat].damage_guard = _guard_hero_damage.bind(seat)
		state.players[seat].auto_cast_placed_card = _on_actual_draw
	executor.on_draw = _on_actual_draw

	for player_index in 2:
		_build_deck(player_index, decks[player_index])

	if not machine.start_match(db.system_cards["sys_haqi"], force_first_index):
		last_error = "起手设置失败：" + ", ".join(machine.errors)
		return false
	started = true
	_register_hero_effects()
	if offer_mulligan:
		state.phase = "mulligan"
		_pending_interaction = {"kind": "mulligan", "owner": state.active_index}
	else:
		_advance_to_main()
	_handoff_pending = false
	_handoff_player = state.active_index
	_notify("match_started", get_view(state.active_index))
	return true


func _on_actual_draw(card: YXCardInstance) -> void:
	if card.card_def.card_type == "spell" and card.card_def.keywords.has("cast_when_drawn"):
		_record_spell_cast(card)
	if card.get_id() == "spl_fushi_zhizhong":
		if not _build_chosen_targets(card.owner_index, "chosen_minion", true).is_empty():
			executor.offer_directed_damage(card.owner_index, card.get_id(), card.card_def.name, 2, "chosen_minion")
		return
	var effects: Array = []
	for effect in card.card_def.effects:
		if effect.trigger == "on_draw":
			effects.append(effect)
	if not effects.is_empty():
		dispatcher.dispatch("on_draw", {
			"owner_index": card.owner_index, "source": card,
			"source_instance": card.instance_id, "draw_effects": effects,
			"spell_context": card.card_def.card_type == "spell",
		}, card.get_id())


func _register_hero_effects() -> void:
	for player_index in 2:
		var hero := state.players[player_index].hero_def
		for effect in hero.effects:
			dispatcher.register_effect(hero.id, effect, 700000 + player_index)


func _build_deck(player_index: int, card_ids: Array) -> void:
	var player := state.players[player_index]
	for raw_id in card_ids:
		var def := db.get_card(str(raw_id))
		if def == null:
			last_error = "卡组含未知卡牌：" + str(raw_id)
			continue
		player.deck.append(state.make_card(def, player_index, "deck"))


func _advance_to_main() -> void:
	## 控制器层把当前玩家推进到主体阶段：准备 → 开始 → 抽牌 → 主体。
	var guard := 0
	while state.phase != "main" and not state.game_over and guard < 12:
		if not machine.advance_phase():
			break
		guard += 1


func _resolve_start_turn_attacks(owner: int) -> void:
	for minion in state.players[owner].battlefield.duplicate():
		if minion is YXMinionState and minion.has_keyword("random_minion_attack"):
			attack.attack_random_minion(minion)


# ---------------------------------------------------------------------------
# 事件订阅（UI 只订阅事件刷新）
# ---------------------------------------------------------------------------

func subscribe(listener: Callable) -> void:
	if listener.is_valid() and not _subscribers.has(listener):
		_subscribers.append(listener)


func unsubscribe(listener: Callable) -> void:
	_subscribers.erase(listener)


func _notify(event: String, payload: Dictionary) -> void:
	for listener in _subscribers:
		if listener.is_valid():
			listener.call(event, payload)


func _command_succeeded(command_type: String, actor: int, log_before: int) -> void:
	## 指令成功后向订阅者推送结构化事件 + 新日志 + 当前玩家只读快照。
	var new_logs: Array = []
	for line in log.lines.slice(log_before):
		var parsed = JSON.parse_string(line)
		if parsed is Dictionary:
			new_logs.append(parsed)
	var payload := {
		"command": command_type,
		"actor": actor,
		"logs": new_logs,
		"view": get_view(actor),
	}
	_notify("state_changed", payload)


# ---------------------------------------------------------------------------
# 唯一指令入口
# ---------------------------------------------------------------------------

func issue_command(command: Dictionary) -> Dictionary:
	if not started:
		return _fail("对局尚未开始")
	var command_type := str(command.get("type", ""))

	# 交接确认优先处理：热座换手时必须先确认，才允许查看新玩家私有信息。
	if command_type == "acknowledge_handoff":
		return _cmd_acknowledge_handoff()

	# 投降随时可用（对局已结束除外）。
	if command_type == "surrender":
		return _cmd_surrender(command)

	if state.game_over:
		return _fail("对局已结束")
	if _handoff_pending:
		return _fail("等待下一位玩家确认交接")
	var player := int(command.get("player", state.active_index))
	if player != state.active_index and not (command_type == "choice_pick" and bool(_pending_interaction.get("public", false)) and int(_pending_interaction.get("owner", -1)) == player):
		return _fail("当前不是该玩家回合")

	if state.phase == "mulligan" and command_type != "mulligan":
		return _fail("请先完成起手调度")
	var log_before := log.lines.size()
	var result := Dictionary()
	match command_type:
		"play_card":
			result = _cmd_play_card(command, player)
		"attack":
			result = _cmd_attack(command, player)
		"hero_power":
			result = _cmd_hero_power(command, player)
		"end_turn":
			result = _cmd_end_turn(player)
		"discover_pick":
			result = _cmd_discover_pick(command, player)
		"choice_pick":
			result = _cmd_choice_pick(command, player)
		"mulligan":
			result = _cmd_mulligan(command, player)
		_:
			result = _fail("未知指令：" + command_type)
	if bool(result.get("ok", false)):
		_refresh_dynamic_minions()
		_command_succeeded(command_type, player, log_before)
		# 结束回合可能切换行动方，交接遮罩状态在 _cmd_end_turn 内已设置。
		if command_type == "end_turn":
			_timeout_streak[player] = 0
		if command_type in ["end_turn", "mulligan"] and _handoff_pending:
			_notify("handoff", {"next_player": state.active_index, "pending": _handoff_pending})
	return result


func _cmd_mulligan(command: Dictionary, player: int) -> Dictionary:
	if _pending_interaction.get("kind") != "mulligan" or _pending_interaction.get("owner") != player:
		return _fail("当前没有待处理的调度")
	var ids: Variant = command.get("instance_ids", [])
	if not ids is Array:
		return _fail("调度选牌格式无效")
	var seat := state.players[player]
	var returned: Array[YXCardInstance] = []
	for id in ids:
		var card := _hand_instance(seat, int(id))
		if card == null or card.is_system_card() or returned.has(card) or card.card_def.keywords.has("quest") or card.card_def.keywords.has("questline"):
			return _fail("只能调度当前起手牌")
		returned.append(card)
	if returned.size() > seat.deck.size():
		return _fail("牌库没有足够的替换牌")
	for card in returned:
		seat.hand.erase(card)
	for card in returned:
		seat.add_drawn_card(seat.draw_top())
	for card in returned:
		card.zone = "deck"
		seat.deck.append(card)
	if not returned.is_empty():
		seat.deck = rng.shuffle(seat.deck)
	log.record(state.phase, "mulligan", "system", "replace_opening_cards", [player], {"count": returned.size()})
	if state.is_first_player(player):
		state.active_index = state.opponent_index(player)
		_pending_interaction = {"kind": "mulligan", "owner": state.active_index}
	else:
		state.active_index = state.first_player_index
		state.phase = "ready"
		_pending_interaction.clear()
		_advance_to_main()
	_handoff_pending = true
	_handoff_player = state.active_index
	return {"ok": true}


func _hand_instance(player: YXPlayerState, instance_id: int) -> YXCardInstance:
	for card in player.hand:
		if card.instance_id == instance_id:
			return card
	return null


func resolve_turn_timeout(player: int, turn: int, forfeit_after: int = 3) -> Dictionary:
	## 未来由服务器在 75 秒截止和确认宽限期结束后调用。turn 防止处理过期计时器。
	if not started or state.game_over or state.phase != "main" or _handoff_pending \
	or player != state.active_index or turn != state.turn_number or forfeit_after < 1:
		return _fail("超时回合已失效")
	var next_strike := int(_timeout_streak[player]) + 1
	if next_strike >= forfeit_after:
		return _cmd_surrender({"player": player})
	var before := log.lines.size()
	var result := _cmd_end_turn(player)
	if result.get("ok", false):
		_timeout_streak[player] = next_strike
		_command_succeeded("turn_timeout", player, before)
		if _handoff_pending:
			_notify("handoff", {"next_player": state.active_index, "pending": true})
	return result


func _cmd_acknowledge_handoff() -> Dictionary:
	if not _handoff_pending:
		return _fail("当前没有待确认的交接")
	_handoff_pending = false
	var player := _handoff_player
	_notify("handoff_acknowledged", {"player": player, "view": get_view(player)})
	return {"ok": true, "player": player}


func _cmd_surrender(command: Dictionary) -> Dictionary:
	if state.game_over:
		return _fail("对局已结束")
	var player := int(command.get("player", state.active_index))
	if player < 0 or player > 1:
		return _fail("玩家索引非法")
	state.surrender(player)
	_pending_interaction.clear()
	_notify("game_over", {
		"winner_index": state.winner_index,
		"is_draw": state.is_draw,
		"view": get_view(player),
	})
	return {"ok": true, "winner_index": state.winner_index}


func _cmd_play_card(command: Dictionary, player: int) -> Dictionary:
	if state.phase != "main":
		return _fail("只能在主体阶段出牌")
	if not _pending_interaction.is_empty():
		return _fail("请先完成发现/抉择")
	var iid := int(command.get("instance_id", -1))
	var player_state := state.players[player]
	var card: YXCardInstance = null
	for candidate in player_state.hand:
		if candidate.instance_id == iid:
			card = candidate
			break
	if card == null:
		return _fail("手牌中找不到该实例")
	var def: YXCardDef = card.card_def
	var cost := _play_cost(card)
	if cost > player_state.available_coins():
		return _fail("杀币不足：需要 %d，当前 %d" % [cost, player_state.available_coins()])
	if def.id == "spl_v2_blade_flurry" and player_state.equipment == null:
		return _fail("需要装备武器")
	if def.keywords.has("cast_when_drawn"):
		return _fail("这张牌只能自动施放")
	if (def.keywords.has("secret") or def.keywords.has("sidequest")) and _secret_count(player_state) >= 5:
		return _fail("奥秘区已满")
	if def.id in ["spl_anying_kuangluan", "spl_v2_mind_control"] and not player_state.has_empty_battlefield_slot():
		return _fail("己方战场已满")
	var chosen: Variant = _resolve_chosen(command.get("chosen", null))
	var targeting := get_card_targeting(iid)
	if (bool(targeting.get("required", false)) or (chosen != null and bool(targeting.get("has_targeting", false)))) and not _chosen_is_legal(chosen, targeting.get("targets", [])):
		return _fail("请选择合法的出牌目标")

	var slot := -1
	if def.card_type == "minion":
		slot = int(command.get("slot", -1))
		if slot < 0 or slot >= YXPlayerState.BATTLEFIELD_SLOTS:
			return _fail("战场位置非法")
		if player_state.battlefield[slot] != null:
			return _fail("战场位置已被占用")

	var previous_coins := player_state.current_coins
	var previous_temp := player_state.temp_coins
	if not player_state.spend_coins(cost):
		return _fail("支付杀币失败")
	player_state.hand.erase(card)
	var hand_before := player_state.hand.duplicate()
	# 抉择牌本回合统计：供“使用过抉择牌”条件与百兽之王动态身材使用。
	if _card_has_choose_one(def):
		player_state.played_choose_card_this_turn = true
		player_state.choose_cards_played_this_turn += 1

	var context := {
		"owner_index": player,
		"source": card,
		"source_instance": iid,
		"chosen": chosen,
		"card": card,
	}

	if def.card_type == "minion":
		var summoned := board.summon(card, slot, context)
		if not bool(summoned.get("ok", false)):
			# 召唤原子失败：回滚手牌与费用，保持状态一致。
			player_state.current_coins = previous_coins
			player_state.temp_coins = previous_temp
			player_state.hand.append(card)
			return _fail("召唤失败：" + str(summoned.get("reason", "")))
		_after_card_minion(summoned.get("minion"), player)
		player_state.minion_cards_played_this_turn += 1
	elif def.card_type == "spell":
		player_state.next_spell_discount = 0
		player_state.temporary_spell_discount = 0
		_execute_on_play_spell(card, context)
	else:
		# 装备位本阶段不开放构筑；保留日志但直接归弃，避免半提交。
		card.zone = "discard"
		player_state.discard.append(card)
	player_state.cards_played_this_turn += 1
	if _card_has_choose_one(def) and not state.game_over:
		executor.minion_event("friendly_choice_played", player)
	if not state.game_over:
		_after_card_play(card, cost, hand_before)
	_adopt_pending_interaction()
	return {"ok": true, "card_id": def.id, "instance_id": iid}


func _execute_on_play_spell(card: YXCardInstance, context: Dictionary) -> void:
	## 法术 on_play：临时注册该实例自己的效果监听，dispatch 后精确移除，
	## 复用引擎既有的条件/动作/目标复检管线，不修改规则引擎代码。
	var iid := card.instance_id
	var entry_order := 800000 + iid
	var added := 0
	var hidden := card.card_def.keywords.has("secret") or card.card_def.keywords.has("sidequest")
	for effect in card.card_def.effects:
		if effect.trigger == "on_play" and not hidden:
			if dispatcher.register_effect(card.get_id(), effect, entry_order):
				added += 1
	var play_context := context.duplicate(true)
	play_context["source_instance"] = entry_order
	# 标记法术上下文：伤害动作据此维护“本回合造成过法术伤害”条件。
	play_context["spell_context"] = true
	var enqueue := func(event_queue: YXEventQueue):
		var source_id := "system" if hidden else card.get_id()
		event_queue.emit(
			"card_played", source_id, "play_secret" if hidden else "play_spell",
			[int(play_context["owner_index"])],
			{"instance_id": iid, "card_id": source_id, "listeners": added}
		)
		if _before_card_spell(card):
			if hidden:
				for effect in card.card_def.effects:
					if effect.trigger == "on_play":
						ActionSequenceScript.run(effect.actions, registry, play_context)
			else:
				dispatcher.dispatch("on_play", play_context, card.get_id())
			_record_spell_cast(card)
	var victory := func():
		state.check_victory()
	machine.queue.settle_atomic("play_spell:" + str(iid), enqueue, Callable(), victory)
	_remove_transient_listeners(entry_order)
	card.zone = "discard"
	state.players[int(play_context["owner_index"])].discard.append(card)


func _record_spell_cast(card: YXCardInstance) -> void:
	var player := state.players[card.owner_index]
	player.spell_schools_this_turn[card.card_def.school] = true
	if not card.card_def.school.is_empty():
		player.spell_schools_used[card.card_def.school] = true
	executor.minion_event("friendly_spell_cast", card.owner_index, null, {"event_card": card})


func _remove_transient_listeners(entry_order: int) -> void:
	var kept: Array[Dictionary] = []
	for listener in dispatcher.listeners:
		if int(listener["entry_order"]) != entry_order:
			kept.append(listener)
	dispatcher.listeners = kept


func _resolve_chosen(raw: Variant) -> Variant:
	## 把 UI 传来的目标描述转成引擎对象；不合法时返回 null，由动作解析兜底。
	if raw == null or not raw is Dictionary:
		return null
	var descriptor: Dictionary = raw
	var kind := str(descriptor.get("type", ""))
	if kind == "hero":
		var idx := int(descriptor.get("player", -1))
		if idx >= 0 and idx < state.players.size():
			return state.players[idx]
	elif kind == "minion":
		var iid := int(descriptor.get("instance_id", -1))
		for player_state in state.players:
			for minion in player_state.battlefield:
				if minion is YXMinionState and minion.instance_id == iid:
					return minion
	return null


func _cmd_attack(command: Dictionary, _player: int) -> Dictionary:
	if state.phase != "main":
		return _fail("只能在主体阶段攻击")
	if not _pending_interaction.is_empty():
		return _fail("请先完成发现/抉择")
	var iid := int(command.get("attacker_instance", -1))
	if iid == -2:
		var hero_result := attack.hero_attack(state.active_index, str(command.get("target_type", "")), int(command.get("target_index", -1)))
		_adopt_pending_interaction()
		return hero_result
	var attacker: YXMinionState = null
	for minion in state.players[state.active_index].battlefield:
		if minion is YXMinionState and minion.instance_id == iid:
			attacker = minion
			break
	if attacker == null:
		return _fail("攻击者不在己方战场")
	var target_type := str(command.get("target_type", "minion"))
	var target_index := int(command.get("target_index", -1))
	var result := attack.attack(attacker, target_type, target_index)
	if not bool(result.get("ok", false)):
		return _fail(str(result.get("reason", "攻击失败")))
	_adopt_pending_interaction()
	return result


func _cmd_hero_power(command: Dictionary, player: int) -> Dictionary:
	if state.phase != "main":
		return _fail("只能在主体阶段使用技能")
	if not _pending_interaction.is_empty():
		return _fail("请先完成发现/抉择")
	var player_state := state.players[player]
	if player_state.hero_power_used_this_turn:
		return _fail("本回合已使用技能")
	var hero_def := player_state.hero_def
	var raw_cost: Variant = _hero_skill(player_state).get("cost", 0)
	var skill_effects := _hero_effects(player_state)
	if str(raw_cost) == "X":
		if hero_def.id == "hero_jisi":
			return _cmd_star_prayer(command, player)
		return _fail("该 X 费用技能尚未接入")
	if not _effects_handlers_available(skill_effects):
		return _fail("该技能含有尚未接入的动作")
	var chosen: Variant = _resolve_chosen(command.get("chosen", null))
	var targeting := get_hero_power_targeting(player)
	if bool(targeting.get("required", false)) and not _chosen_is_legal(chosen, targeting.get("targets", [])):
		return _fail("请选择合法的技能目标")
	var cost: int = max(0, int(raw_cost) + player_state.next_skill_cost_delta + _passive_total(player, "skill_cost_aura"))
	if cost > player_state.available_coins():
		return _fail("杀币不足，无法使用技能")
	if not player_state.spend_coins(cost):
		return _fail("支付技能费用失败")
	player_state.hero_power_used_this_turn = true
	# 下一技能费用修正已被本次技能消费。
	player_state.next_skill_cost_delta = 0

	var entry_order := 900000 + player
	var added := 0
	for effect in skill_effects:
		if effect.trigger == "hero_power":
			if dispatcher.register_effect(hero_def.id, effect, entry_order):
				added += 1
	var hp_context := {
		"owner_index": player,
		"source": player_state,
		"source_instance": entry_order,
		"chosen": chosen,
		# 下一技能伤害加成（火灵学徒）：伤害动作消费一次。
		"skill_damage_bonus": player_state.next_skill_damage_bonus + _passive_total(player, "skill_damage_aura"),
		"skill_minion_damage_bonus": player_state.next_skill_minion_damage_bonus,
	}
	var enqueue := func(event_queue: YXEventQueue):
		event_queue.emit(
			"hero_power_used", hero_def.id, "use_hero_power",
			[player], {"cost": cost, "listeners": added}
		)
		dispatcher.dispatch("hero_power", hp_context, hero_def.id)
	var victory := func():
		state.check_victory()
	machine.queue.settle_atomic("hero_power:" + hero_def.id, enqueue, Callable(), victory)
	# 技能结算完毕，伤害加成按“下一个技能”语义清空。
	player_state.next_skill_damage_bonus = 0
	player_state.next_skill_minion_damage_bonus = 0
	_remove_transient_listeners(entry_order)
	_adopt_pending_interaction()
	return {"ok": true, "hero_id": hero_def.id, "cost": cost}



func _cmd_star_prayer(command: Dictionary, player: int) -> Dictionary:
	var x := int(command.get("x", 0))
	var result := star_prayer.use(state, player, x, limit)
	if not bool(result.get("ok", false)):
		return _fail(str(result.get("reason", "星祈失败")))
	state.players[player].hero_power_used_this_turn = true
	state.players[player].next_skill_minion_damage_bonus = 0
	var candidates: Array = result.get("candidates", [])
	if not candidates.is_empty():
		_pending_interaction = {
			"kind": "discover",
			"owner": player,
			"candidates": candidates,
			"send": "own_deck",
			"source": "star_prayer",
		}
		_notify("discover_offered", {"player": player, "count": candidates.size()})
	return result


func _cmd_end_turn(player: int) -> Dictionary:
	if not _pending_interaction.is_empty():
		return _fail("请先完成发现/抉择")
	var before := state.active_index
	var guard := 0
	while state.active_index == before and not state.game_over and guard < 12:
		if not machine.advance_phase():
			break
		guard += 1
		_adopt_pending_interaction()
		if not _pending_interaction.is_empty():
			break
	if state.game_over:
		_notify("game_over", {
			"winner_index": state.winner_index,
			"is_draw": state.is_draw,
			"view": get_view(player),
		})
		return {"ok": true, "game_over": true}
	if state.active_index != before:
		limit.reset_turn()
		_handoff_pending = true
		_handoff_player = state.active_index
		_advance_to_main()
		_handoff_pending = not state.game_over
		if not state.game_over:
			_adopt_pending_interaction()
	return {"ok": true, "next_player": state.active_index, "handoff_pending": _handoff_pending}


func _cmd_discover_pick(command: Dictionary, player: int) -> Dictionary:
	if _pending_interaction.is_empty() or str(_pending_interaction.get("kind", "")) != "discover":
		return _fail("当前没有待处理的发现")
	if int(_pending_interaction.get("owner", -1)) != player:
		return _fail("发现候选不属于当前玩家")
	var idx := int(command.get("index", -1))
	var candidates: Array = _pending_interaction.get("candidates", [])
	if idx < 0 or idx >= candidates.size():
		return _fail("发现选项索引非法")
	var send_mode := str(_pending_interaction.get("send", "hand"))
	var raw_candidate: Variant = candidates[idx]
	var candidate: YXCardDef = raw_candidate.card_def if raw_candidate is YXCardInstance else raw_candidate
	var override: Dictionary = _pending_interaction.get("override", {})
	if not override.is_empty():
		candidate = _card_def_with_override(candidate, override)
	var cost_delta := int(_pending_interaction.get("cost_delta", 0))
	if cost_delta != 0:
		candidate = executor._copy_def_with_cost(candidate, maxi(0, candidate.cost + cost_delta))
	var result := discover.send_candidate(candidate, state, player, send_mode, rng)
	if not bool(result.get("ok", false)):
		return _fail(str(result.get("reason", "发现失败")))
	_pending_interaction.clear()
	_adopt_pending_interaction()
	return result


func _card_def_with_override(source: YXCardDef, override: Dictionary) -> YXCardDef:
	var copy := YXCardDef.new()
	copy.id = source.id
	copy.name = source.name
	copy.card_type = source.card_type
	copy.rarity = source.rarity
	copy.classes = source.classes.duplicate()
	copy.tribe = source.tribe
	copy.school = source.school
	copy.cost = source.cost
	copy.attack = int(override.get("attack", source.attack))
	copy.health = int(override.get("health", source.health))
	copy.durability = source.durability
	copy.collectible = source.collectible
	copy.keywords = source.keywords.duplicate()
	copy.effects = source.effects.duplicate()
	copy.growth_rule = source.growth_rule.duplicate(true)
	copy.raw = source.raw.duplicate(true)
	return copy


func _cmd_choice_pick(command: Dictionary, player: int) -> Dictionary:
	if _pending_interaction.is_empty() or str(_pending_interaction.get("kind", "")) != "choice":
		return _fail("当前没有待处理的抉择")
	if int(_pending_interaction.get("owner", -1)) != player:
		return _fail("抉择不属于当前玩家")
	var idx := int(command.get("index", -1))
	var options: Array = _public_choice_options() if bool(_pending_interaction.get("public", false)) else _choice_options_for_player(player)
	if idx < 0 or idx >= options.size():
		return _fail("抉择选项索引非法")
	var option: Dictionary = options[idx]
	if bool(_pending_interaction.get("public", false)):
		return _resolve_public_choice(option, player)
	if not bool(option.get("available", false)):
		return _fail("该抉择分支不可用：" + str(option.get("disabled_reason", "")))
	var player_state := state.players[player]
	var actions: Array = option.get("actions", [])
	# 抉择模式升级（荒野之主 / 兽魂觉醒）：按模式执行全部可用分支。
	var modifier := player_state.choose_mode_modifier
	var took_all := false
	if not modifier.is_empty():
		var mode := str(modifier.get("mode", ""))
		var merged: Array = []
		for raw_option in options:
			if raw_option is Dictionary and bool(raw_option.get("available", false)):
				var raw_actions: Variant = raw_option.get("actions", [])
				if raw_actions is Array:
					merged.append_array(raw_actions)
				else:
					merged.append(raw_actions)
		if not merged.is_empty():
			actions = merged
			took_all = true
		if str(modifier.get("scope", "this_game")) == "this_turn_next":
			player_state.choose_mode_modifier = {}
	# 记录本回合第一个抉择执行的动作，供荒野祭司重复。
	var origin := _pending_interaction.get("original_card") as YXCardInstance
	var first_choice := origin != null and player_state.first_choice_turn != state.turn_number
	if first_choice:
		player_state.first_choice_turn = state.turn_number
		var first_actions: Array = option.get("actions", [])
		if took_all:
			for branch in options:
				if bool(branch.get("available", false)):
					first_actions = branch.get("actions", [])
					break
		player_state.first_choice_actions_this_turn = first_actions.duplicate(true)
		player_state.first_choice_source = _pending_interaction.get("source")
		player_state.first_choice_spell = bool(_pending_interaction.get("spell_context", false))
	var chosen: Variant = _resolve_chosen(command.get("chosen", null))
	if chosen == null:
		chosen = _pending_interaction.get("chosen", null)
	if first_choice:
		player_state.first_choice_target = chosen
	var action_context := {
		"owner_index": player,
		"spell_context": bool(_pending_interaction.get("spell_context", false)),
		"source": _pending_interaction.get("source", null),
		"source_id": "choice",
		"chosen": chosen,
	}
	var target_after: Variant = _choice_target_kind(actions) if bool(_pending_interaction.get("target_after_choice", false)) else null
	if target_after != null:
		if not took_all:
			_copy_unselected_choice(_pending_interaction.get("original_card"), options, idx, player)
		_pending_interaction = {
			"kind": "choice", "public": true, "owner": player, "source_id": "choice",
			"source": action_context["source"],
			"spell_context": action_context["spell_context"], "title": "选择抉择效果的目标",
			"target_kind": target_after, "actions": actions,
			"remember_first_choice_target": first_choice,
		}
		state.pending_mandatory_choices += 1
		return {"ok": true}
	var results: Array = []
	var enqueue := func(_event_queue: YXEventQueue):
		results = ActionSequenceScript.run(actions, registry, action_context)
	var victory := func():
		state.check_victory()
	machine.queue.settle_atomic("choice_pick", enqueue, Callable(), victory)
	if not took_all:
		_copy_unselected_choice(_pending_interaction.get("original_card"), options, idx, player)
	_pending_interaction.clear()
	_adopt_pending_interaction()
	return {"ok": true, "results": results}


func _adopt_pending_interaction() -> void:
	if not _pending_interaction.is_empty():
		return
	_pending_interaction = executor.take_pending_interaction()
	if _pending_interaction.is_empty():
		return
	var kind := str(_pending_interaction.get("kind", ""))
	var event := "discover_offered" if kind == "discover" else "choice_offered"
	_notify(event, {
		"player": int(_pending_interaction.get("owner", -1)),
		"count": int(_pending_interaction.get("candidates", _pending_interaction.get("options", [])).size()),
	})


func _effects_handlers_available(effects: Array) -> bool:
	for effect in effects:
		if not _actions_handlers_available(effect.actions):
			return false
		if not _actions_handlers_available(effect.else_actions):
			return false
	return true


func _actions_handlers_available(actions: Array) -> bool:
	for action in actions:
		if not action is Dictionary:
			return false
		if not registry.has_handler(str(action.get("type", ""))):
			return false
		for option in action.get("options", []):
			if option is Array:
				if not _actions_handlers_available(option):
					return false
			elif option is Dictionary and not _actions_handlers_available([option]):
				return false
	return true


func _card_has_choose_one(def: YXCardDef) -> bool:
	## 卡牌是否有抉择效果（战吼/使用/英雄技能），供回合内“使用过抉择牌”统计。
	for effect in def.effects:
		if _actions_have_type(effect.actions, "choose_one"):
			return true
		if _actions_have_type(effect.else_actions, "choose_one"):
			return true
	return false


func _actions_have_type(actions: Array, action_type: String) -> bool:
	for action in actions:
		if not action is Dictionary:
			continue
		if str(action.get("type", "")) == action_type:
			return true
		for option in action.get("options", []):
			if option is Array and _actions_have_type(option, action_type):
				return true
			elif option is Dictionary and _actions_have_type([option], action_type):
				return true
	return false


func _fail(reason: String) -> Dictionary:
	last_error = reason
	return {"ok": false, "reason": reason}


# ---------------------------------------------------------------------------
# 只读快照与视角过滤
# ---------------------------------------------------------------------------

func get_view(viewer: int) -> Dictionary:
	## 返回给指定座位的只读快照。所有对象均为新建 Dictionary/Array，
	## UI 修改快照不会污染引擎状态。私有信息仅在「轮到该玩家且交接已确认」时可见。
	var can_see_private := (
		viewer == state.active_index and not _handoff_pending and not state.game_over
	)
	var view := {
		"viewer": viewer,
		"active_index": state.active_index,
		"phase": state.phase,
		"turn_number": state.turn_number,
		"game_over": state.game_over,
		"winner_index": state.winner_index,
		"is_draw": state.is_draw,
		"handoff_pending": _handoff_pending,
		"handoff_player": _handoff_player,
		"players": [],
		"pending_interaction": _interaction_view(viewer, can_see_private),
	}
	for index in 2:
		view["players"].append(_player_view(index, viewer, can_see_private))
	return view


func _player_view(index: int, viewer: int, can_see_private: bool) -> Dictionary:
	var player := state.players[index]
	var hero := player.hero_def
	var is_self_private := index == viewer and can_see_private
	var hand_cards: Array = []
	if is_self_private:
		for card in player.hand:
			var card_view := _card_view(card)
			card_view["targeting"] = get_card_targeting(card.instance_id)
			hand_cards.append(card_view)
	var battlefield: Array = []
	for minion in player.battlefield:
		if minion is YXMinionState:
			battlefield.append(_minion_view(minion))
		else:
			battlefield.append(null)
	var equipment_view: Variant = null
	if player.equipment != null:
		equipment_view = _card_view(player.equipment)
	return {
		"index": index,
		"hero_id": hero.id,
		"hero_name": hero.name + (" · 暗牧" if player.shadow_priest else ""),
		"hero_portrait_id": "hero_feitong_shadow" if player.shadow_priest and hero.id == "hero_feitong" else hero.id,
		"shadow_priest": player.shadow_priest,
		"hero_skill": _hero_skill(player).duplicate(true),
		"hero_targeting": get_hero_power_targeting(index) if is_self_private else {},
		"hero_class": hero.hero_class,
		"health": player.health,
		"max_health": player.max_health,
		"armor": player.armor,
		"coin_cap": player.coin_cap,
		"current_coins": player.current_coins,
		"temp_coins": player.temp_coins,
		"available_coins": player.available_coins(),
		"hand_count": player.hand.size(),
		"hand_cards": hand_cards,
		"deck_count": player.deck.size(),
		"discard_count": player.discard.size(),
		"hero_power_used": player.hero_power_used_this_turn,
		"hero_power_cost": _hero_power_cost_view(hero, player),
		"equipment": equipment_view,
		"battlefield": battlefield,
		"secret_count": _secret_count(player),
		"card_rules": _card_rules_view(player, is_self_private),
		"temporary_attack": player.temporary_attack,
		"hero_attack_targets": attack.legal_hero_targets(index) if is_self_private else [],
		"hero_attacked": player.hero_attacked,
	}


func _card_view(card: YXCardInstance) -> Dictionary:
	var def := card.card_def
	return {
		"instance_id": card.instance_id,
		"card_id": def.id,
		"name": def.name,
		"card_type": def.card_type,
		"cost": _play_cost(card) if card.zone == "hand" else def.cost,
		"attack": def.attack,
		"health": def.health,
		"durability": card.remaining_durability,
		"rarity": def.rarity,
		"classes": def.classes.duplicate(),
		"tribe": def.tribe,
		"school": def.school,
		"keywords": def.keywords.duplicate(),
		"corrupted": card.corrupted,
		"playable": _play_cost(card) <= state.players[card.owner_index].available_coins()
			and not ((def.keywords.has("secret") or def.keywords.has("sidequest")) and _secret_count(state.players[card.owner_index]) >= 5)
			and not (def.id in ["spl_anying_kuangluan", "spl_v2_mind_control"] and not state.players[card.owner_index].has_empty_battlefield_slot())
			and not (def.id == "spl_v2_blade_flurry" and state.players[card.owner_index].equipment == null)
			and state.phase == "main",
	}


func _minion_view(minion: YXMinionState) -> Dictionary:
	var has_charge := state.minion_has_charge(minion)
	var has_rush := state.minion_has_rush(minion)
	var damage_restricted := state.players[minion.owner_index].damage_is_restricted()
	var can_attack := state.phase == "main" and not damage_restricted and not minion.has_keyword("random_minion_attack") \
		and not minion.reborn_attack_lock and not minion.frozen and minion.attacks_this_turn < minion.attack_limit() \
		and state.minion_attack(minion) > 0 and (not minion.summoning_sick or has_charge or has_rush)
	return {
		"instance_id": minion.instance_id,
		"card_id": minion.card_def.id,
		"name": minion.card_def.name,
		"slot": minion.slot,
		"attack": state.minion_attack(minion),
		"health": minion.health,
		"max_health": minion.max_health,
		"rarity": minion.card_def.rarity,
		"keywords": minion.keywords.duplicate() + (["charge"] if has_charge and not minion.has_keyword("charge") else []) + (["rush"] if has_rush and not minion.has_keyword("rush") else []),
		"summoning_sick": minion.summoning_sick,
		"attacks_this_turn": minion.attacks_this_turn,
		"frozen": minion.frozen,
		"stealth": minion.stealth,
		"reborn_attack_lock": minion.reborn_attack_lock,
		"damage_restricted": damage_restricted,
		"hero_attack_restricted": not state.minion_hero_attack_restriction(minion).is_empty(),
		"bounty_marked": state.players[state.opponent_index(minion.owner_index)].beast_bounties.has(minion.instance_id),
		"can_attack": can_attack,
	}


func _hero_power_cost_view(_hero: YXHeroDef, player: YXPlayerState) -> Variant:
	## 技能费用展示：X 费用原样返回；数字费用叠加下一技能费用修正。
	var raw: Variant = _hero_skill(player).get("cost", 0)
	if raw is String and raw == "X":
		return raw
	return max(0, int(raw) + player.next_skill_cost_delta + _passive_total(player.player_index, "skill_cost_aura"))


func _interaction_view(viewer: int, _can_see_private: bool) -> Dictionary:
	if _pending_interaction.is_empty():
		return {"active": false, "kind": ""}
	var kind := str(_pending_interaction.get("kind", ""))
	# 发现/抉择候选只给归属玩家看；对手仅能看到「有交互进行中」，候选详情完全隐藏。
	# 交接遮罩未确认时，归属玩家也暂时看不到候选（视角脱敏）。
	var owner := int(_pending_interaction.get("owner", -1))
	if bool(_pending_interaction.get("public", false)) and _can_see_private:
		return {"active": true, "kind": "choice", "public": true, "owner": owner,
			"private_choice": _pending_interaction.has("discard_remaining"),
			"title": _pending_interaction.get("title", ""),
			"options": [] if _pending_interaction.has("discard_remaining") and viewer != owner else _public_choice_options()}
	if owner != viewer or not _can_see_private:
		return {"active": true, "kind": kind, "hidden": true}

	if kind == "mulligan":
		var cards: Array = []
		var retained: Array = []
		for card in state.players[owner].hand:
			if card.is_system_card():
				retained.append(_card_view(card))
			elif not card.card_def.keywords.has("quest") and not card.card_def.keywords.has("questline"):
				cards.append(_card_view(card))
		return {"active": true, "kind": kind, "cards": cards, "retained_system_cards": retained}
	if kind == "discover":
		var candidate_views: Array = []
		for raw_candidate in _pending_interaction.get("candidates", []):
			var card_def: YXCardDef = raw_candidate.card_def if raw_candidate is YXCardInstance else raw_candidate
			if card_def is YXCardDef:
				candidate_views.append({
					"card_id": card_def.id,
					"name": card_def.name,
					"cost": card_def.cost,
					"rarity": card_def.rarity,
					"card_type": card_def.card_type,
					"tribe": card_def.tribe,
					"attack": card_def.attack,
					"health": card_def.health,
				})
		return {
			"active": true,
			"kind": "discover",
			"candidates": candidate_views,
			"send": _pending_interaction.get("send", "hand"),
		}
	if kind == "choice":
		return {
			"active": true,
			"kind": "choice",
			"options": _choice_options_for_player(owner),
		}
	return {"active": true, "kind": kind}


# ---------------------------------------------------------------------------
# 目标高亮：UI 只读取合法性结果
# ---------------------------------------------------------------------------

func get_card_targeting(instance_id: int) -> Dictionary:
	if not started or state.game_over or _handoff_pending:
		return {"required": false, "targets": []}
	var player := state.active_index
	for card in state.players[player].hand:
		if card.instance_id != instance_id:
			continue
		var effects: Array = []
		for effect in card.card_def.effects:
			if (card.card_def.card_type == "minion" and effect.trigger == "battlecry") \
			or (card.card_def.card_type == "spell" and effect.trigger == "on_play"):
				effects.append(effect)
		var targeting := _targeting_for_effects(effects, player, card.card_def.card_type == "spell")
		targeting["has_targeting"] = targeting["required"]
		if card.card_def.card_type == "minion" and targeting["targets"].is_empty():
			targeting["required"] = false
		return targeting
	return {"required": false, "targets": []}


func get_hero_power_targeting(player: int) -> Dictionary:
	if not started or player != state.active_index or state.game_over or _handoff_pending:
		return {"required": false, "targets": []}
	var player_state := state.players[player]
	if str(_hero_skill(player_state).get("cost", 0)) == "X":
		return {"required": false, "targets": []}
	return _targeting_for_effects(_hero_effects(player_state), player, true)



func _targeting_for_effects(effects: Array, player: int, respect_elusive: bool = false) -> Dictionary:
	var required := false
	var targets: Array = []
	for effect in effects:
		var selected: Array
		if effect.condition != null and str(effect.condition.get("type", "")) == "controls_tribe":
			selected = effect.actions if conditions.evaluate(effect.condition, state, player) else effect.else_actions
		else:
			selected = effect.actions + effect.else_actions
		var target_actions := selected.duplicate()
		for candidate in selected:
			if candidate.get("type") == "choose_one" and not bool(candidate.get("target_after_choice", false)):
				for option in candidate.get("options", []):
					if option is Dictionary:
						target_actions.append(option)
		for action in target_actions:
			if not ActionSequenceScript.requires_chosen(action):
				continue
			var candidates := _build_chosen_targets(player, action.get("target", "chosen"), respect_elusive)
			if required:
				targets = targets.filter(func(target): return candidates.has(target))
			else:
				targets = candidates
				required = true
	return {"required": required, "targets": targets}


func _build_chosen_targets(player: int, target_kind: Variant, respect_elusive: bool = false) -> Array:
	var targets: Array = []
	var minions_only: bool = target_kind is Dictionary or target_kind in ["chosen_minion", "chosen_friendly_minion", "opposite_of_chosen", "adjacent_of_chosen"]
	if not minions_only:
		for index in 2:
			if state.players[index].health > 0 and (target_kind != "chosen_friendly_character" or index == player):
				targets.append({"type": "hero", "player": index})
	if target_kind is String and target_kind == "chosen_hero":
		return targets
	for owner_index in 2:
		if target_kind is String and target_kind in ["chosen_friendly_minion", "chosen_friendly_character"] and owner_index != player:
			continue
		for minion in state.players[owner_index].battlefield:
			if not minion is YXMinionState or minion.is_dead() or minion.removed:
				continue
			if (minion.stealth and owner_index != player) or (respect_elusive and minion.has_keyword("elusive")):
				continue
			if target_kind is Dictionary and executor.resolver.filtered_candidates([minion], target_kind.get("filter", ""), player).is_empty():
				continue
			targets.append({"type": "minion", "instance_id": minion.instance_id, "player": owner_index, "index": minion.slot})
	return targets


func _chosen_is_legal(chosen: Variant, targets: Array) -> bool:
	if chosen is YXPlayerState:
		for target in targets:
			if str(target.get("type", "")) == "hero" and int(target.get("player", -1)) == chosen.player_index:
				return true
	elif chosen is YXMinionState:
		for target in targets:
			if str(target.get("type", "")) == "minion" and int(target.get("instance_id", -1)) == chosen.instance_id:
				return true
	return false


func get_legal_targets(attacker_instance: int) -> Array:
	if started and attacker_instance == -2 and not _handoff_pending:
		return attack.legal_hero_targets(state.active_index)
	## 返回指定随从的合法攻击目标，供 UI 高亮；不修改任何状态。
	if not started or state.game_over or state.phase != "main":
		return []
	for minion in state.players[state.active_index].battlefield:
		if minion is YXMinionState and minion.instance_id == attacker_instance:
			var result: Array = []
			for target in attack.legal_targets(minion):
				result.append({
					"type": str(target.get("type", "")),
					"index": int(target.get("index", -1)),
				})
			return result
	return []


func get_active_view() -> Dictionary:
	## 供 UI 初始化使用：返回当前行动座位的只读快照。
	## UI 通过本方法而非直接读 GameState.active_index 获取当前视角。
	return get_view(state.active_index)


func get_log_entries() -> Array:
	## 供日志面板读取的结构化日志（新建字典，不暴露内部日志对象）。
	var entries: Array = []
	for line in log.lines:
		var parsed = JSON.parse_string(line)
		if parsed is Dictionary:
			entries.append(parsed)
	return entries


func _play_cost(card: YXCardInstance) -> int:
	var owner := state.players[card.owner_index]
	var discount := owner.next_spell_discount + owner.temporary_spell_discount if card.card_def.card_type == "spell" else 0
	return maxi(0, card.card_def.cost - discount)


func _secret_count(player: YXPlayerState) -> int:
	return player.armed_card_rules.filter(func(rule): return bool(rule["hidden"])).size()


func _consume_rule(player: YXPlayerState, rule: Dictionary) -> void:
	player.armed_card_rules.erase(rule)
	machine.queue.emit("card_rule_triggered", str(rule["card_id"]), "resolve_card_rule", [player.player_index])


func _before_card_spell(card: YXCardInstance) -> bool:
	var defender := state.players[state.opponent_index(card.owner_index)]
	for rule in defender.armed_card_rules.duplicate():
		match str(rule["rule"]):
			"counter_spell":
				_consume_rule(defender, rule)
				return false
			"mirror_spell":
				_consume_rule(defender, rule)
				var copy := state.make_card(card.card_def, defender.player_index, "hand")
				copy.twin_copy = card.twin_copy
				defender.add_drawn_card(copy)
	return true


func _after_card_minion(minion: YXMinionState, owner: int) -> void:
	if minion == null or minion.is_dead() or minion.removed:
		return
	var defender := state.players[state.opponent_index(owner)]
	if defender.armed_card_rules.is_empty():
		return
	var resolve := func(_queue: YXEventQueue):
		for rule in defender.armed_card_rules.duplicate():
			match str(rule["rule"]):
				"mirror_minion":
					_consume_rule(defender, rule)
					executor.summon_mirror(minion, defender.player_index)
				"reduce_entering_attack":
					_consume_rule(defender, rule)
					minion.attack = 1
	machine.queue.settle_atomic("after_card_minion", resolve, Callable(), state.check_victory)


func _before_card_attack(attacker: YXMinionState, target_type: String, target: Variant) -> bool:
	if target is YXMinionState and target.owner_index == attacker.owner_index:
		return false
	var defender := state.players[state.opponent_index(attacker.owner_index)]
	var stopped := false
	for rule in defender.armed_card_rules.duplicate():
		var context := {"owner_index": defender.player_index, "source_id": rule["card_id"]}
		match str(rule["rule"]):
			"freeze_attacker":
				if target_type == "hero":
					_consume_rule(defender, rule)
					executor._act_freeze({"target": "chosen_minion"}, {"owner_index": defender.player_index, "source_id": rule["card_id"], "chosen": attacker})
					# The attack just declared consumes the skipped opportunity.
					attacker.frozen = false
					executor._act_draw({"value": 1}, context)
					stopped = true
					break
			"mirror_defender":
				if target is YXMinionState:
					_consume_rule(defender, rule)
					executor.add_minion_mirror_to_hand(target, defender.player_index)
			"hero_armor":
				if target_type == "hero":
					_consume_rule(defender, rule)
					executor._act_gain_armor({"value": 8}, context)
			"summon_guardian":
				if target_type == "hero":
					_consume_rule(defender, rule)
					executor._act_summon({"token": "tok_shouqun_xiong", "times": 1}, context)
	return stopped


func _guard_hero_damage(amount: int, owner: int) -> bool:
	var player := state.players[owner]
	if player.immune_on_turn == state.turn_number:
		return true
	if amount < player.health + player.armor:
		return false
	for rule in player.armed_card_rules:
		if rule["rule"] == "ice_block":
			_consume_rule(player, rule)
			player.immune_on_turn = state.turn_number
			return true
	return false


func _after_card_play(card: YXCardInstance, spent: int, hand_before: Array) -> void:
	var player := state.players[card.owner_index]
	var other := state.players[state.opponent_index(card.owner_index)]
	if other.copy_enemy_plays_on_turn == state.turn_number:
		other.add_drawn_card(state.make_card(card.card_def, other.player_index, "hand"))
	for saved in hand_before:
		if player.hand.has(saved) and saved.card_def.keywords.has("corrupt") and spent > saved.card_def.cost:
			saved.corrupted = true
	for rule in player.armed_card_rules.duplicate():
		if int(rule["instance_id"]) == card.instance_id:
			continue
		var thresholds: Array
		match str(rule["rule"]):
			"hunt_this_turn":
				thresholds = [3]
			"abyss_quest":
				if card.card_def.card_type != "minion":
					continue
				thresholds = [6]
			"fire_quest":
				if card.card_def.card_type != "spell" or card.card_def.school != "fire":
					continue
				thresholds = [2, 3, 4]
			_:
				continue
		rule["progress"] = int(rule["progress"]) + 1
		var stage := int(rule["stage"])
		if int(rule["progress"]) < int(thresholds[stage]):
			continue
		if rule["rule"] == "fire_quest":
			player.fire_quest_stages = maxi(player.fire_quest_stages, stage + 1)
		if stage + 1 == thresholds.size():
			_consume_rule(player, rule)
		else:
			rule["stage"] = stage + 1
			rule["progress"] = 0
		var reward := func(_queue: YXEventQueue):
			match str(rule["rule"]):
				"hunt_this_turn":
					ActionSequenceScript.run([{"type": "draw", "value": 2}], registry, {"owner_index": player.player_index, "source_id": rule["card_id"]})
				"abyss_quest":
					var portal := state.make_card(db.get_card("spl_shenyuan_zhimen"), player.player_index, "hand")
					player.add_drawn_card(portal)
				"fire_quest":
					var amounts := [3, 5, 10]
					executor.offer_directed_damage(player.player_index, str(rule["card_id"]), "烈焰试炼", amounts[stage], "chosen")
		machine.queue.settle_atomic("quest_reward", reward, Callable(), state.check_victory)


func _cleanup_card_rules(owner: int) -> void:
	var player := state.players[owner]
	player.temporary_spell_discount = 0
	if player.choose_mode_modifier.get("scope") == "this_turn_next":
		player.choose_mode_modifier.clear()
	player.armed_card_rules = player.armed_card_rules.filter(func(rule): return rule["rule"] != "hunt_this_turn")
	for card in player.hand.duplicate():
		if card.expires_at_end:
			player.hand.erase(card)
			card.zone = "discard"
			player.discard.append(card)
	for index in player.battlefield.size():
		var borrowed: Variant = player.battlefield[index]
		if not borrowed is YXMinionState or borrowed.borrowed_slot < 0:
			continue
		if borrowed.borrowed_until_turn > player.turn_count:
			continue
		var opponent := state.players[state.opponent_index(owner)]
		var slots: Array[int] = []
		for slot in opponent.battlefield.size():
			if opponent.battlefield[slot] == null:
				slots.append(slot)
		if slots.is_empty():
			borrowed.mark_removed()
			deaths.register_death(borrowed)
			deaths.process_deaths()
			continue
		player.battlefield[index] = null
		borrowed.owner_index = opponent.player_index
		borrowed.slot = slots[state.rng.next_int(0, slots.size() - 1)]
		borrowed.borrowed_slot = -1
		borrowed.borrowed_until_turn = -1
		borrowed.summoning_sick = borrowed.sick_before_borrow
		opponent.battlefield[borrowed.slot] = borrowed


func _public_choice_options() -> Array:
	if _pending_interaction.has("discard_remaining"):
		var owner := int(_pending_interaction["owner"])
		return state.players[owner].hand.map(func(card): return {"label": card.card_def.name, "available": true, "discard_card": card.instance_id})
	var target_kind: Variant = _pending_interaction.get("target_kind")
	if target_kind == null:
		return _pending_interaction.get("options", [])
	var owner := int(_pending_interaction["owner"])
	var options: Array = []
	for target in _build_chosen_targets(owner, target_kind, bool(_pending_interaction.get("spell_context", true))):
		var entity: Variant = _resolve_chosen(target)
		var label := ""
		if entity is YXPlayerState:
			label = "%s英雄 · %s" % ["己方" if entity.player_index == owner else "敌方", entity.hero_def.name]
		elif entity is YXMinionState:
			label = "%s %d号 · %s" % ["己方" if entity.owner_index == owner else "敌方", entity.slot + 1, entity.card_def.name]
		options.append({"label": label, "available": true, "chosen": target})
	if options.is_empty():
		options.append({"label": "没有可选目标，继续结算", "available": true})
	return options


func _resolve_public_choice(option: Dictionary, player: int) -> Dictionary:
	var interaction := _pending_interaction
	_pending_interaction = {}
	var actions: Array = option.get("actions", interaction.get("actions", []))
	if interaction.has("discard_remaining"):
		var player_state := state.players[player]
		var discarded := _hand_instance(player_state, int(option.get("discard_card", -1)))
		if discarded != null:
			player_state.hand.erase(discarded)
			discarded.zone = "discard"
			player_state.discard.append(discarded)
		var remaining := int(interaction["discard_remaining"]) - 1
		if remaining > 0 and not player_state.hand.is_empty():
			executor.offer_discard_choice(player, int(interaction["effect_owner"]), remaining, str(interaction["source_id"]), actions)
			actions = []
	var context := {
		"owner_index": int(interaction.get("effect_owner", player)), "source_id": interaction["source_id"],
		"source": interaction.get("source", null),
		"spell_context": bool(interaction.get("spell_context", false)),
		"chosen": _resolve_chosen(option.get("chosen")),
	}
	if bool(interaction.get("remember_first_choice_target", false)):
		state.players[player].first_choice_target = context["chosen"]
	var resolve := func(_queue: YXEventQueue):
		var waiting_before := executor.mandatory_choices.size()
		ActionSequenceScript.run(actions, registry, context)
		deaths.process_deaths()
		executor.resume_card_actions(interaction.get("continuations", []), waiting_before)
	state.pending_mandatory_choices -= 1
	machine.queue.settle_atomic("resolve_card_choice", resolve, Callable(), state.check_victory)
	_adopt_pending_interaction()
	return {"ok": true}


func _card_rules_view(player: YXPlayerState, is_self: bool) -> Array:
	var shown: Array = []
	for rule in player.armed_card_rules:
		if bool(rule["hidden"]) and not is_self:
			continue
		var def := db.get_card(str(rule["card_id"]))
		shown.append({"name": def.name, "progress": rule["progress"], "stage": rule["stage"], "hidden": rule["hidden"]})
	return shown


func _passive_total(owner: int, action_type: String) -> int:
	return state.board_passive_total(owner, action_type)


func _refresh_dynamic_minions() -> void:
	for player in state.players:
		for minion in player.battlefield:
			if minion is YXMinionState and not minion.silenced and minion.card_def.id == "min_aoxilisitiankonglong":
				var contribution := clampi(player.health, 0, 10)
				minion.attack += contribution - minion.dynamic_attack_bonus
				minion.dynamic_attack_bonus = contribution


func _before_hero_attack(owner: int, target_type: String, target: Variant) -> void:
	var defender := state.players[state.opponent_index(owner)]
	for rule in defender.armed_card_rules.duplicate():
		var context := {"owner_index": defender.player_index, "source_id": rule["card_id"]}
		match str(rule["rule"]):
			"mirror_defender":
				if target is YXMinionState:
					_consume_rule(defender, rule)
					executor.add_minion_mirror_to_hand(target, defender.player_index)
			"hero_armor":
				if target_type == "hero":
					_consume_rule(defender, rule)
					executor._act_gain_armor({"value": 8}, context)
			"summon_guardian":
				if target_type == "hero":
					_consume_rule(defender, rule)
					executor._act_summon({"token": "tok_shouqun_xiong", "times": 1}, context)


func get_private_choice_options(owner: int) -> Array:
	if not _handoff_pending and _pending_interaction.has("discard_remaining") and int(_pending_interaction["owner"]) == owner:
		return _public_choice_options()
	return []


func _copy_unselected_choice(card: YXCardInstance, options: Array, selected: int, player: int) -> void:
	if card == null or card.choice_fragment or options.size() <= 1:
		return
	var remaining: Array = []
	for index in options.size():
		if index != selected:
			remaining.append_array(options[index].get("actions", []))
	if remaining.is_empty():
		return
	var owner := state.players[player]
	var has_cat := owner.battlefield.any(func(minion):
		return minion is YXMinionState and minion.card_def.id == "min_xuedingledemaomao" and not minion.is_dead() and not minion.silenced)
	if not has_cat or int(owner.revision_turns.get("cat_choice", -1)) == state.turn_number:
		return
	owner.revision_turns["cat_choice"] = state.turn_number
	var definition := executor._copy_def_with_cost(card.card_def, card.card_def.cost)
	var raw: Dictionary = definition.raw
	raw["text"] = str(raw.get("text", "")) + "\n镜像：仅保留上次未选择的分支。"
	for i in definition.effects.size():
		var effect := definition.effects[i]
		var updated: Array = []
		var changed := false
		for action in effect.actions:
			if action.get("type") == "choose_one":
				updated.append_array(remaining)
				changed = true
			else:
				updated.append(action)
		if changed:
			var changed_raw: Dictionary = raw["effects"][i]
			changed_raw["actions"] = updated
			definition.effects[i] = YXEffectBlock.from_dict(changed_raw, definition.id, definition.card_type, false)
	definition.keywords.erase("choose_one")
	var fragment := state.make_card(definition, player, "hand")
	fragment.choice_fragment = true
	owner.add_drawn_card(fragment)


func _after_hero_kill(owner: int, target: YXMinionState) -> void:
	if not target.marked:
		return
	for source in state.players[owner].battlefield:
		if source is YXMinionState and source.card_def.id == "min_shangjinfabuyuan" and not source.is_dead():
			executor._act_gain_coin({"kind": "temp", "value": 1}, {"owner_index": owner, "source_id": source.card_def.id})


func _hero_skill(player: YXPlayerState) -> Dictionary:
	return player.hero_def.skill if player.hero_skill_override.is_empty() else player.hero_skill_override


func _hero_effects(player: YXPlayerState) -> Array:
	if player.hero_skill_override.is_empty():
		return player.hero_def.skill_effects
	return player.hero_skill_override["effects"].map(func(data): return YXEffectBlock.from_dict(data, player.hero_def.id, "hero", true))


func _choice_target_kind(actions: Array) -> Variant:
	for action in actions:
		if ActionSequenceScript.requires_chosen(action):
			return action.get("target", "chosen")
	return null


func _choice_options_for_player(player: int) -> Array:
	var options: Array = _pending_interaction.get("options", [])
	if not bool(_pending_interaction.get("target_after_choice", false)):
		return options
	var spell := bool(_pending_interaction.get("spell_context", false))
	return options.map(func(choice_entry):
		var option: Dictionary = choice_entry.duplicate()
		var kind: Variant = _choice_target_kind(option.get("actions", []))
		if kind != null and _build_chosen_targets(player, kind, spell).is_empty():
			option["available"] = false
			option["disabled_reason"] = "没有合法目标"
		return option)
