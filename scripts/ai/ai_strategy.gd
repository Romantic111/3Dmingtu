class_name YXAiStrategy
extends RefCounted
## 人机对战 AI v1：规则启发式策略模块。
##
## 架构约束：
## - 本类只持有「座位号」与「只读卡库」；绝不持有 MatchController / GameState。
## - 每次决策只读取 Driver 传入的 get_view(座位) 公开快照，返回一条 issue_command 指令。
## - 不引用 Node / Control / SceneTree，可被无 UI 测试与未来网络对端直接替换。
## - 卡库仅用于公开规则知识（目标要求、战吼/法术触发）；对手手牌、牌库顺序等私有信息不可见。

const Tuning = preload("res://scripts/ai/ai_tuning.gd")

const CHOSEN_TARGETS: Array[String] = [
	"chosen", "chosen_minion", "chosen_friendly_minion",
	"opposite_of_chosen", "adjacent_of_chosen",
]

## 与动作执行层保持一致的“不消费 chosen”动作类型。
const TARGETLESS_ACTIONS: Array[String] = [
	"summon", "draw", "gain_coin", "reduce_coin_cap", "reduce_coins",
	"discover", "discover_mirror", "choose_one", "choose_mode_upgrade",
	"repeat_first_choose_effect_this_turn", "delayed_debuff", "reset_hero_power",
	"pay_coins", "random_card_from_discard", "random_card_from_deck",
]

var slot: int = 0
var db: YXCardDatabase = null
var errors: Array[String] = []

var _turn_marker: String = ""
var _attacked: Dictionary = {}
var _star_prayer_uses: int = 0


func _init(ai_slot: int, database: YXCardDatabase = null) -> void:
	slot = ai_slot
	db = database


## 返回下一条指令。空字典表示当前无法推进（调用方应兜底结束回合/投降）。
func next_command(view: Dictionary) -> Dictionary:
	var viewer := int(view.get("viewer", slot))
	if viewer != slot:
		slot = viewer
	if bool(view.get("game_over", false)):
		return {}
	if bool(view.get("handoff_pending", false)):
		return {"type": "acknowledge_handoff"}
	var active := int(view.get("active_index", -1))
	if active != slot:
		return {}

	var marker := "%d:%d" % [int(view.get("turn_number", 0)), active]
	if marker != _turn_marker:
		_turn_marker = marker
		_attacked.clear()

	var interaction: Dictionary = view.get("pending_interaction", {})
	if bool(interaction.get("active", false)):
		return _resolve_interaction(interaction)

	var players: Array = view.get("players", [])
	if players.size() < 2:
		return {}
	var me: Dictionary = players[slot]
	var opponent: Dictionary = players[1 - slot]

	var play := _best_play(view, me)
	if not play.is_empty():
		return play
	var power := _hero_power_command(view, me, opponent)
	if not power.is_empty():
		return power
	var attack := _attack_command(me, opponent)
	if not attack.is_empty():
		return attack
	var hero_targets: Array = me.get("hero_attack_targets", [])
	if not hero_targets.is_empty():
		return {"type": "attack", "player": slot, "attacker_instance": -2,
			"target_type": hero_targets[0]["type"], "target_index": hero_targets[0]["index"]}
	return {"type": "end_turn", "player": slot}


# ---------------------------------------------------------------------------
# 发现 / 抉择
# ---------------------------------------------------------------------------

func _resolve_interaction(interaction: Dictionary) -> Dictionary:
	if bool(interaction.get("hidden", false)):
		return {"type": "surrender", "player": slot}
	var kind := str(interaction.get("kind", ""))
	if kind == "discover":
		var candidates: Array = interaction.get("candidates", [])
		if candidates.is_empty():
			return {"type": "surrender", "player": slot}
		var best_index := 0
		var best_score := -1
		for index in candidates.size():
			var candidate: Dictionary = candidates[index]
			var score := int(candidate.get("cost", 0)) * 10000 \
				+ int(candidate.get("attack", 0)) * 100 \
				+ int(candidate.get("health", 0)) \
				+ _rarity_score(str(candidate.get("rarity", "")))
			if score > best_score:
				best_score = score
				best_index = index
		return {"type": "discover_pick", "player": slot, "index": best_index}
	if kind == "choice":
		var options: Array = interaction.get("options", [])
		if bool(interaction.get("public", false)):
			for index in options.size():
				var chosen: Dictionary = options[index].get("chosen", {})
				if chosen.get("player") == 1 - slot:
					return {"type": "choice_pick", "player": slot, "index": index}
		for index in options.size():
			var option: Dictionary = options[index]
			if bool(option.get("available", false)):
				return {"type": "choice_pick", "player": slot, "index": index}
		return {"type": "surrender", "player": slot}
	return {"type": "surrender", "player": slot}


func _rarity_score(rarity: String) -> int:
	match rarity:
		"legendary": return 40
		"epic": return 30
		"rare": return 20
		"common": return 10
		_: return 0


# ---------------------------------------------------------------------------
# 出牌
# ---------------------------------------------------------------------------

func _best_play(view: Dictionary, me: Dictionary) -> Dictionary:
	var hand: Array = me.get("hand_cards", [])
	var best: Dictionary = {}
	var best_score := -1
	for raw_card in hand:
		var card: Dictionary = raw_card
		if not bool(card.get("playable", false)):
			continue
		var def := _card_def(str(card.get("card_id", "")))
		if def == null:
			continue
		if _self_harm_blocked(def, me):
			continue
		var card_type := str(card.get("card_type", ""))
		var target_slot := -1
		if card_type == "minion":
			target_slot = _first_empty_slot(me)
			if target_slot < 0:
				continue
		elif card_type != "spell":
			continue
		var targeting: Dictionary = card.get("targeting", _card_targeting(def))
		var chosen: Dictionary = {}
		if bool(targeting.get("required", false)):
			if targeting.has("targets"):
				chosen = _best_legal_card_target(targeting["targets"], def.effects)
			else:
				chosen = _pick_chosen(view, str(targeting.get("kind", "chosen")), def.effects)
			if chosen.is_empty():
				continue
		var score := _play_score(def, bool(targeting.get("required", false)))
		if score <= best_score:
			continue
		best_score = score
		best = {
			"type": "play_card",
			"player": slot,
			"instance_id": int(card.get("instance_id", -1)),
		}
		if card_type == "minion":
			best["slot"] = target_slot
		if not chosen.is_empty():
			best["chosen"] = chosen
	return best


func _play_score(def: YXCardDef, required: bool) -> int:
	var tier := Tuning.PLAY_TIER_OTHER
	if required:
		tier = Tuning.PLAY_TIER_TARGETED
	elif def.card_type == "minion":
		tier = Tuning.PLAY_TIER_MINION
	return tier * Tuning.PLAY_SCORE_TIER_STEP \
		+ def.cost * Tuning.PLAY_SCORE_COST_STEP \
		+ def.attack + def.health


func _first_empty_slot(me: Dictionary) -> int:
	var board: Array = me.get("battlefield", [])
	for index in board.size():
		if board[index] == null:
			return index
	return -1


func _self_harm_blocked(def: YXCardDef, me: Dictionary) -> bool:
	if int(me.get("health", 0)) >= Tuning.SELF_HARM_HEALTH_THRESHOLD:
		return false
	return _effects_damage_own_hero(def.effects)


func _effects_damage_own_hero(effects: Array) -> bool:
	for effect in effects:
		for action in effect.actions:
			if not action is Dictionary:
				continue
			var action_type := str(action.get("type", ""))
			if action_type in ["damage", "damage_random"] \
				and str(action.get("target", "")) == "own_hero":
				return true
	return false


# ---------------------------------------------------------------------------
# 英雄技能
# ---------------------------------------------------------------------------

func _hero_power_command(view: Dictionary, me: Dictionary, _opponent: Dictionary) -> Dictionary:
	if bool(me.get("hero_power_used", false)):
		return {}
	var hero := _hero_def(str(me.get("hero_id", "")))
	if hero == null:
		return {}
	var raw_cost: Variant = me.get("hero_power_cost", hero.skill.get("cost", 0))
	if str(raw_cost) == "X":
		if int(me.get("available_coins", 0)) < Tuning.STAR_PRAYER_MIN_COINS:
			return {}
		var game_limit := _game_limit(hero.skill)
		if game_limit > 0 and _star_prayer_uses >= game_limit:
			return {}
		_star_prayer_uses += 1
		return {
			"type": "hero_power",
			"player": slot,
			"x": min(Tuning.STAR_PRAYER_X_CAP, int(me.get("available_coins", 0))),
		}
	var cost := int(raw_cost)
	if int(me.get("available_coins", 0)) < cost:
		return {}
	if int(me.get("health", 0)) < Tuning.SELF_HARM_HEALTH_THRESHOLD \
		and _effects_damage_own_hero(hero.skill_effects):
		return {}
	var targeting: Dictionary = me.get("hero_targeting", {})
	if targeting.has("required"):
		if not bool(targeting["required"]):
			return {"type": "hero_power", "player": slot}
		var legal := _best_legal_card_target(targeting.get("targets", []), hero.skill_effects)
		return {"type": "hero_power", "player": slot, "chosen": legal} if not legal.is_empty() else {}
	var kind := _required_target_kind(hero.skill_effects)
	if kind.is_empty():
		return {"type": "hero_power", "player": slot}
	var chosen := _pick_chosen(view, kind, hero.skill_effects)
	if chosen.is_empty():
		return {}
	return {"type": "hero_power", "player": slot, "chosen": chosen}


func _game_limit(skill: Dictionary) -> int:
	var limit: Dictionary = skill.get("limit", {})
	if str(limit.get("per", "")) == "game":
		return int(limit.get("count", 0))
	return 0


# ---------------------------------------------------------------------------
# 攻击
# ---------------------------------------------------------------------------

func _attack_command(me: Dictionary, opponent: Dictionary) -> Dictionary:
	var board: Array = me.get("battlefield", [])
	var eligible: Array = []
	for minion in board:
		if minion is Dictionary and _can_attack(minion):
			eligible.append(minion)
	eligible.sort_custom(func(a, b): return int(a.get("attack", 0)) > int(b.get("attack", 0)))
	for minion in eligible:
		var command := _choose_attack(minion, opponent)
		if not command.is_empty():
			_attacked[int(minion.get("instance_id", -1))] = true
			return command
	return {}


func _can_attack(minion: Dictionary) -> bool:
	var iid := int(minion.get("instance_id", -1))
	if iid < 0 or bool(minion.get("damage_restricted", false)) or bool(minion.get("reborn_attack_lock", false)) or (_attacked.has(iid) and not minion.get("keywords", []).has("windfury")):
		return false
	if int(minion.get("attacks_this_turn", 0)) >= (2 if minion.get("keywords", []).has("windfury") else 1):
		return false
	if int(minion.get("attack", 0)) <= 0 or bool(minion.get("frozen", false)):
		return false
	if bool(minion.get("can_attack", false)):
		return true
	var keywords: Array = minion.get("keywords", [])
	return not keywords.has("random_minion_attack") and bool(minion.get("summoning_sick", false)) \
		and (keywords.has("charge") or keywords.has("rush"))


func _choose_attack(attacker: Dictionary, opponent: Dictionary) -> Dictionary:
	var keywords: Array = attacker.get("keywords", [])
	var flying := keywords.has("flying")
	var rush_only := bool(attacker.get("summoning_sick", false)) \
		and keywords.has("rush") and not keywords.has("charge")

	var taunts: Array = []
	var targets: Array = []
	var enemy_board: Array = opponent.get("battlefield", [])
	for index in enemy_board.size():
		var minion: Variant = enemy_board[index]
		if not minion is Dictionary:
			continue
		if bool(minion.get("stealth", false)):
			continue
		var entry := {"minion": minion, "index": index}
		targets.append(entry)
		if minion.get("keywords", []).has("taunt"):
			taunts.append(entry)

	var must_hit_taunt := not taunts.is_empty() and not flying
	var hero_allowed := not must_hit_taunt and not rush_only and not bool(attacker.get("hero_attack_restricted", false))
	var attack_value := int(attacker.get("attack", 0))

	if Tuning.ATTACK_LETHAL_HERO and hero_allowed \
		and attack_value >= int(opponent.get("health", 0)) + int(opponent.get("armor", 0)):
		return _hero_attack_command(attacker)

	var pool: Array = taunts if must_hit_taunt else targets
	if not pool.is_empty():
		var stable: Array = []
		for entry in pool:
			var target: Dictionary = entry["minion"]
			var survives := not Tuning.ATTACK_STABLE_SURVIVE \
				or int(attacker.get("health", 0)) > int(target.get("attack", 0))
			if attack_value >= int(target.get("health", 0)) and survives:
				stable.append(entry)
		if not stable.is_empty():
			stable.sort_custom(func(a, b): return _minion_value(a["minion"]) > _minion_value(b["minion"]))
			return _minion_attack_command(attacker, stable[0])
		if must_hit_taunt or not hero_allowed:
			pool.sort_custom(func(a, b): return _taunt_threat(a["minion"]) < _taunt_threat(b["minion"]))
			return _minion_attack_command(attacker, pool[0])
	if hero_allowed:
		return _hero_attack_command(attacker)
	return {}


func _hero_attack_command(attacker: Dictionary) -> Dictionary:
	return {
		"type": "attack",
		"player": slot,
		"attacker_instance": int(attacker.get("instance_id", -1)),
		"target_type": "hero",
		"target_index": -1,
	}


func _minion_attack_command(attacker: Dictionary, entry: Dictionary) -> Dictionary:
	var target: Dictionary = entry["minion"]
	return {
		"type": "attack",
		"player": slot,
		"attacker_instance": int(attacker.get("instance_id", -1)),
		"target_type": "minion",
		"target_index": int(entry["index"]),
	}


func _minion_value(minion: Dictionary) -> int:
	return int(minion.get("attack", 0)) * Tuning.ATTACK_VALUE_ATTACK_WEIGHT \
		+ int(minion.get("max_health", minion.get("health", 0)))


func _taunt_threat(minion: Dictionary) -> int:
	return int(minion.get("attack", 0)) * Tuning.TAUNT_THREAT_ATTACK_WEIGHT \
		+ int(minion.get("health", 0))


# ---------------------------------------------------------------------------
# chosen 目标
# ---------------------------------------------------------------------------

func _pick_chosen(view: Dictionary, kind: String, effects: Array) -> Dictionary:
	var players: Array = view.get("players", [])
	if players.size() < 2:
		return {}
	var own_index := slot
	var enemy_index := 1 - slot
	var prefer_enemy := true
	if kind == "chosen_friendly_minion":
		prefer_enemy = false
	elif kind == "chosen_minion":
		prefer_enemy = not _effects_have_action(effects, "double_stats")

	var candidates: Array = []
	var heroes: Array = []
	if kind == "chosen":
		if prefer_enemy:
			heroes.append(enemy_index)
		else:
			heroes.append(own_index)
		for player_index in [own_index, enemy_index]:
			candidates.append_array(_minion_entries(players[player_index], player_index))
	elif kind == "chosen_minion":
		for player_index in [own_index, enemy_index]:
			candidates.append_array(_minion_entries(players[player_index], player_index))
	elif kind == "chosen_friendly_minion":
		candidates.append_array(_minion_entries(players[own_index], own_index))
	else:
		# opposite_of_chosen / adjacent_of_chosen：规则层只接受随从。
		for player_index in [own_index, enemy_index]:
			candidates.append_array(_minion_entries(players[player_index], player_index))

	if not candidates.is_empty():
		var filtered: Array = []
		for candidate in candidates:
			var side := int(candidate["side"])
			if side == enemy_index and prefer_enemy:
				filtered.append(candidate)
			elif side == own_index and not prefer_enemy:
				filtered.append(candidate)
		if not filtered.is_empty():
			if kind == "chosen_friendly_minion":
				filtered.sort_custom(func(a, b): return _minion_value(a["minion"]) < _minion_value(b["minion"]))
			else:
				filtered.sort_custom(func(a, b): return _minion_value(a["minion"]) > _minion_value(b["minion"]))
			return {"type": "minion", "instance_id": int(filtered[0]["minion"].get("instance_id", -1))}

	for player_index in heroes:
		var player: Dictionary = players[player_index]
		if int(player.get("health", 0)) > 0:
			return {"type": "hero", "player": player_index}
	return {}


func _minion_entries(player: Dictionary, player_index: int) -> Array:
	var result: Array = []
	var board: Array = player.get("battlefield", [])
	for index in board.size():
		var minion: Variant = board[index]
		if not minion is Dictionary:
			continue
		if bool(minion.get("stealth", false)):
			continue
		result.append({"minion": minion, "side": player_index, "index": index})
	return result


func _effects_have_action(effects: Array, action_type: String) -> bool:
	for effect in effects:
		for action in effect.actions:
			if action is Dictionary and str(action.get("type", "")) == action_type:
				return true
	return false


# ---------------------------------------------------------------------------
# 静态规则读取（公开卡库）
# ---------------------------------------------------------------------------

func _card_targeting(def: YXCardDef) -> Dictionary:
	var effects: Array = []
	for effect in def.effects:
		if def.card_type == "minion" and effect.trigger == "battlecry":
			effects.append(effect)
		elif def.card_type == "spell" and effect.trigger == "on_play":
			effects.append(effect)
	var kind := _required_target_kind(effects)
	return {"required": not kind.is_empty(), "kind": kind}


func _required_target_kind(effects: Array) -> String:
	## 与 MatchController._targeting_for_effects 一致：取最后一个消费 chosen 的动作目标。
	var kind := ""
	for effect in effects:
		var actions: Array = effect.actions + effect.else_actions
		for action in actions:
			if not action is Dictionary:
				continue
			if not _requires_chosen(action):
				continue
			kind = str(action.get("target", "chosen"))
	return kind


func _requires_chosen(action: Dictionary) -> bool:
	if TARGETLESS_ACTIONS.has(str(action.get("type", ""))):
		return false
	var target: Variant = action.get("target", null)
	if target is Dictionary:
		return str(target.get("scope", "")) == "chosen"
	return target is String and CHOSEN_TARGETS.has(str(target))


func _card_def(card_id: String) -> YXCardDef:
	if db == null:
		return null
	return db.get_card(card_id)


func _hero_def(hero_id: String) -> YXHeroDef:
	if db == null:
		return null
	return db.get_hero(hero_id)

func _best_legal_card_target(targets: Array, effects: Array) -> Dictionary:
	var friendly := _effects_have_action(effects, "heal") and not _effects_have_action(effects, "damage") or _effects_have_action(effects, "buff") and not _effects_have_action(effects, "damage")
	var preferred := slot if friendly else 1 - slot
	for kind in ["minion", "hero"]:
		for target in targets:
			if target["type"] == kind and target["player"] == preferred:
				return target
	return {}
