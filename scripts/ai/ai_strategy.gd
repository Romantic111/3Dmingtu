class_name YXAiStrategy
extends RefCounted
## 人机对战 AI v2：情境启发式战术策略模块。
##
## 架构约束：
## - 本类只持有「座位号」与「只读卡库」；绝不持有 MatchController / GameState。
## - 每次决策只读取 Driver 传入的 get_view(座位) 公开快照，返回一条 issue_command 指令。
## - 不引用 Node / Control / SceneTree，可被无 UI 测试与未来网络对端直接替换。
## - 卡库仅用于公开规则知识（目标要求、战吼/法术触发）；对手手牌、牌库顺序等私有信息不可见。

const Tuning = preload("res://scripts/ai/ai_tuning.gd")

const CHOSEN_TARGETS: Array[String] = [
	"chosen", "chosen_minion", "chosen_friendly_minion",
	"opposite_of_chosen", "adjacent_of_chosen", "chosen_hero",
]

## 与动作执行层保持一致的“不消费 chosen”动作类型。
const TARGETLESS_ACTIONS: Array[String] = [
	"summon", "draw", "gain_coin", "reduce_coin_cap", "reduce_coins",
	"discover", "discover_mirror", "choose_one", "choose_mode_upgrade",
	"repeat_first_choose_effect_this_turn", "delayed_debuff", "reset_hero_power",
	"pay_coins", "random_card_from_discard", "random_card_from_deck",
	"fill_with_hakimi", "copy_enemy_deck", "increase_coin_cap", "blade_flurry",
	"summon_random_tribe", "shadow_hero_power", "generate_pool", "draw_filtered",
	"spell_discount", "deck_spell_discount", "arm_card_rule", "twin_spell",
	"shuffle_named",
]

const FRIENDLY_ACTIONS: Array[String] = [
	"heal", "heal_full", "buff", "double_stats", "gain_keyword",
	"attack_from_health", "revive_killed",
]

const DAMAGE_ACTIONS: Array[String] = [
	"damage", "damage_bonus_per_friendly_minion", "if_kill",
	"buff_per_damage_dealt", "draw_on_kill", "feitong_wisdom",
	"road_damage", "explosion_rift", "reincarnation_fire",
]

const REMOVAL_ACTIONS: Array[String] = [
	"destroy", "transform_minion", "control_minion", "borrow_minion",
	"silence_minions", "freeze", "freeze_neighbors", "mark",
]

const SYMMETRICAL_TARGETS: Array[String] = [
	"all_minions", "all_other_minions", "all_characters", "all_other_characters",
]

const ENEMY_AOE_TARGETS: Array[String] = [
	"all_enemy_minions", "all_enemies",
]

const CENTER_SLOT_ORDER: Array[int] = [4, 5, 3, 6, 2, 7, 1, 8, 0, 9]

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
		return _resolve_interaction(view, interaction)

	var players: Array = view.get("players", [])
	if players.size() < 2:
		return {}
	var me: Dictionary = players[slot]
	var opponent: Dictionary = players[1 - slot]

	# 1. 斩杀检测：如果当前场攻+英雄攻击即可直接斩杀敌方英雄，优先全军打脸。
	if Tuning.ATTACK_LETHAL_HERO and _has_board_lethal(me, opponent):
		var lethal_attack := _lethal_face_attack(me, opponent)
		if not lethal_attack.is_empty():
			return lethal_attack

	# 2. 检查直伤斩杀法术 / 英雄技能。
	var lethal_play := _best_play(view, me, opponent, true)
	if not lethal_play.is_empty():
		return lethal_play
	var lethal_power := _hero_power_command(view, me, opponent, true)
	if not lethal_power.is_empty():
		return lethal_power

	# 3. 常规出牌（支持随从、法术、装备、幸运币哈气及上下文收益评估）。
	var play := _best_play(view, me, opponent, false)
	if not play.is_empty():
		return play

	# 4. 英雄技能（含贷款、炎焱、动物朋友、星祈等情境判断）。
	var power := _hero_power_command(view, me, opponent, false)
	if not power.is_empty():
		return power

	# 5. 随从全局攻击与换怪决策。
	var attack_cmd := _attack_command(me, opponent)
	if not attack_cmd.is_empty():
		return attack_cmd

	# 6. 英雄攻击（斩杀 / 安全解场 / 打脸）。
	var hero_attack := _hero_attack_command(me, opponent)
	if not hero_attack.is_empty():
		return hero_attack

	return {"type": "end_turn", "player": slot}


# ---------------------------------------------------------------------------
# 起手调度 / 发现 / 抉择
# ---------------------------------------------------------------------------

func _resolve_interaction(view: Dictionary, interaction: Dictionary) -> Dictionary:
	if bool(interaction.get("hidden", false)):
		return {"type": "surrender", "player": slot}
	var kind := str(interaction.get("kind", ""))
	if kind == "mulligan":
		return _resolve_mulligan(interaction)
	if kind == "discover":
		return _resolve_discover(view, interaction)
	if kind == "choice":
		return _resolve_choice(view, interaction)
	return {"type": "surrender", "player": slot}


func _resolve_mulligan(interaction: Dictionary) -> Dictionary:
	var cards: Array = interaction.get("cards", [])
	var replace_ids: Array = []
	var kept_4_cost := false
	for raw_card in cards:
		if not raw_card is Dictionary:
			continue
		var cost := int(raw_card.get("cost", 0))
		var card_type := str(raw_card.get("card_type", ""))
		var keep := cost <= 3
		if cost == Tuning.MULLIGAN_KEEP_MAX_COST and not kept_4_cost and card_type == "minion":
			keep = true
			kept_4_cost = true
		if not keep:
			replace_ids.append(int(raw_card.get("instance_id", -1)))
	return {"type": "mulligan", "player": slot, "instance_ids": replace_ids}


func _resolve_discover(view: Dictionary, interaction: Dictionary) -> Dictionary:
	var candidates: Array = interaction.get("candidates", [])
	if candidates.is_empty():
		return {"type": "surrender", "player": slot}
	var players: Array = view.get("players", [])
	var me: Dictionary = players[slot] if players.size() > slot else {}
	var avail := int(me.get("available_coins", 3))
	var cap := int(me.get("coin_cap", 3))
	var low_hp := int(me.get("health", 30)) <= Tuning.LOW_HERO_HEALTH_THRESHOLD
	var best_index := 0
	var best_score := -999999
	for index in candidates.size():
		var candidate: Dictionary = candidates[index]
		var cost := int(candidate.get("cost", 0))
		var atk := int(candidate.get("attack", 0))
		var hp := int(candidate.get("health", 0))
		var card_id := str(candidate.get("card_id", ""))
		var def := _card_def(card_id)
		var score := _rarity_score(str(candidate.get("rarity", "")))
		# 优先契合当前/下回合曲线的牌，避免前期全拿高费卡手牌。
		if cost <= avail:
			score += 60 + cost * 8
		elif cost <= cap + 1:
			score += 45 + cost * 6
		elif cost <= cap + 3:
			score += 20 + cost * 3
		else:
			score -= (cost - cap) * 8
		score += atk * 7 + hp * 5
		if def != null:
			if low_hp and (def.keywords.has("taunt") or _effects_have_any(def.effects, ["heal", "heal_full", "gain_armor"])):
				score += 45
			if def.keywords.has("charge") or def.keywords.has("rush"):
				score += 18
			if def.keywords.has("windfury") or def.keywords.has("flying"):
				score += 15
		if score > best_score:
			best_score = score
			best_index = index
	return {"type": "discover_pick", "player": slot, "index": best_index}


func _resolve_choice(view: Dictionary, interaction: Dictionary) -> Dictionary:
	var options: Array = interaction.get("options", [])
	var players: Array = view.get("players", [])
	var me: Dictionary = players[slot] if players.size() > slot else {}
	var opponent: Dictionary = players[1 - slot] if players.size() > 1 - slot else {}
	if bool(interaction.get("public", false)):
		var best_pub_idx := -1
		var best_pub_score := -999999
		for index in options.size():
			var option: Dictionary = options[index]
			if not bool(option.get("available", true)):
				continue
			var chosen: Dictionary = option.get("chosen", {})
			var score := _score_public_choice_target(chosen, opponent, me)
			if score > best_pub_score:
				best_pub_score = score
				best_pub_idx = index
		if best_pub_idx >= 0:
			return {"type": "choice_pick", "player": slot, "index": best_pub_idx}

	var best_idx := -1
	var best_score := -999999
	var low_hp := int(me.get("health", 30)) <= Tuning.LOW_HERO_HEALTH_THRESHOLD
	var enemy_count := _board_minion_count(opponent)
	var own_count := _board_minion_count(me)
	var has_space := _first_empty_slot(me) >= 0
	for index in options.size():
		var option: Dictionary = options[index]
		if not bool(option.get("available", false)):
			continue
		var label := str(option.get("label", "")) + " " + str(option.get("text", ""))
		var score := 10
		if low_hp and ("回复" in label or "治疗" in label or "护甲" in label or "嘲讽" in label):
			score += 50
		if enemy_count > 0 and ("伤害" in label or "消灭" in label or "冻结" in label):
			score += 30 + enemy_count * 5
		if has_space and ("召唤" in label or "冲锋" in label or "突袭" in label):
			score += 28
		if own_count >= 2 and ("友方" in label or "+1/" in label or "+2/" in label or "获得" in label):
			score += 25
		if "抽" in label and int(me.get("hand_count", 0)) <= 7:
			score += 22
		if score > best_score:
			best_score = score
			best_idx = index
	if best_idx >= 0:
		return {"type": "choice_pick", "player": slot, "index": best_idx}
	return {"type": "surrender", "player": slot}


func _score_public_choice_target(chosen: Dictionary, opponent: Dictionary, me: Dictionary) -> int:
	var target_player := int(chosen.get("player", -1))
	var target_type := str(chosen.get("type", ""))
	if target_player == 1 - slot:
		if target_type == "minion":
			var minion := _find_minion_by_id(opponent, int(chosen.get("instance_id", -1)))
			return 500 + _minion_threat(minion) if not minion.is_empty() else 400
		return 300
	if target_player == slot:
		if target_type == "minion":
			var minion := _find_minion_by_id(me, int(chosen.get("instance_id", -1)))
			return -100 - _minion_threat(minion)
		return -500
	return 0


func _rarity_score(rarity: String) -> int:
	match rarity:
		"legendary": return 40
		"epic": return 30
		"rare": return 20
		"common": return 10
		_: return 0


# ---------------------------------------------------------------------------
# 出牌决策
# ---------------------------------------------------------------------------

func _best_play(view: Dictionary, me: Dictionary, opponent: Dictionary, lethal_only: bool) -> Dictionary:
	var hand: Array = me.get("hand_cards", [])
	var best: Dictionary = {}
	var best_score := Tuning.LETHAL_PRIORITY_SCORE - 1 if lethal_only else Tuning.PLAY_MIN_USEFUL_SCORE - 1
	var coins := int(me.get("available_coins", 0))
	var own_minions := _board_minion_count(me)
	var enemy_minions := _board_minion_count(opponent)
	var low_hp := int(me.get("health", 30)) <= Tuning.LOW_HERO_HEALTH_THRESHOLD

	for raw_card in hand:
		var card: Dictionary = raw_card
		if not bool(card.get("playable", false)):
			continue
		var card_id := str(card.get("card_id", ""))
		var def := _card_def(card_id)
		if def == null:
			continue
		if _self_harm_blocked(def, me):
			continue

		var card_type := str(card.get("card_type", ""))
		var card_cost := int(card.get("cost", def.cost))

		# 哈气（临时+1费）：只在能解锁原本打不出的手牌/技能，或手牌即将爆牌时使用。
		if card_id == "sys_haqi":
			if lethal_only:
				continue
			if not _should_play_coin(hand, me, coins):
				continue
			var coin_score := 90000
			if coin_score > best_score:
				best_score = coin_score
				best = {"type": "play_card", "player": slot, "instance_id": int(card.get("instance_id", -1))}
			continue

		var target_slot := -1
		if card_type == "minion":
			target_slot = _choose_best_slot(def, me, opponent)
			if target_slot < 0:
				continue
		elif card_type == "equipment":
			if lethal_only:
				continue
			if not _should_equip(def, me):
				continue
		elif card_type != "spell":
			continue

		var targeting: Dictionary = card.get("targeting", _card_targeting(def))
		var chosen: Dictionary = {}
		var target_score := 0
		var is_lethal := false
		if bool(targeting.get("required", false)):
			var pick := _pick_best_target(view, me, opponent, targeting, def.effects)
			if pick.is_empty():
				continue
			chosen = pick["target"]
			target_score = int(pick["score"])
			is_lethal = bool(pick["lethal"])
			if target_score <= 0 and not is_lethal:
				continue
		elif _can_aoe_lethal_hero(def.effects, me, opponent):
			is_lethal = true

		if lethal_only and not is_lethal:
			continue

		var score := _contextual_play_score(def, card_cost, me, opponent, own_minions, enemy_minions, low_hp, target_score, is_lethal)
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


func _should_play_coin(hand: Array, me: Dictionary, coins: int) -> bool:
	if int(me.get("hand_count", 0)) >= 9:
		return true
	var next_coins := coins + 1
	for raw_card in hand:
		if not raw_card is Dictionary:
			continue
		if str(raw_card.get("card_id", "")) == "sys_haqi":
			continue
		var cost := int(raw_card.get("cost", 0))
		if cost == next_coins:
			return true
	if not bool(me.get("hero_power_used", false)):
		var raw_hp_cost: Variant = me.get("hero_power_cost", 2)
		if str(raw_hp_cost) != "X" and int(raw_hp_cost) == next_coins:
			return true
	return false


func _should_equip(def: YXCardDef, me: Dictionary) -> bool:
	var current: Variant = me.get("equipment", null)
	if not current is Dictionary:
		return true
	var cur_val := int(current.get("attack", 0)) * int(current.get("durability", 0))
	var new_val := def.attack * def.durability
	return new_val > cur_val


func _contextual_play_score(
	def: YXCardDef,
	card_cost: int,
	me: Dictionary,
	opponent: Dictionary,
	own_minions: int,
	enemy_minions: int,
	low_hp: bool,
	target_score: int,
	is_lethal: bool
) -> int:
	if is_lethal:
		return Tuning.LETHAL_PRIORITY_SCORE + target_score

	var card_type := def.card_type
	var coins := int(me.get("available_coins", 0))

	# 检查全场/敌方 AOE 收益，避免空场或反伤己方过多时盲目施放。
	var aoe_eval := _evaluate_aoe_effects(def.effects, me, opponent)
	if bool(aoe_eval["is_aoe"]):
		var net := int(aoe_eval["net"])
		if net < Tuning.MIN_AOE_NET_VALUE and card_type == "spell":
			return 0
		# 如果清场对我方很赚，且会伤到己方随从，优先在出新随从前放清场。
		var aoe_bonus := 50000 if bool(aoe_eval["symmetrical"]) else 20000
		return aoe_bonus + net * 500 + card_cost * 200

	# 检查纯友方群体增益法术：己方无随从时不空放。
	if card_type == "spell" and _is_friendly_board_buff_only(def.effects):
		if own_minions == 0:
			return 0
		return 15000 + own_minions * 600 + card_cost * 200

	# 检查纯治疗法术（非指向，如全员回复）：若无人受伤则跳过。
	if card_type == "spell" and _is_pure_heal_effects(def.effects) and target_score == 0:
		var missing := _total_friendly_missing_health(me)
		if missing <= 0:
			return 0
		return (35000 if low_hp else 12000) + missing * 120

	var score := 0
	if card_type == "minion":
		score = 20000 + card_cost * 1200 + def.attack * 180 + def.health * 140
		score += _keyword_list_bonus(def.keywords) * 45
		if low_hp and def.keywords.has("taunt"):
			score += 8000
		if enemy_minions > 0 and (def.keywords.has("rush") or def.keywords.has("charge")):
			score += 2500
		if target_score > 0:
			score += target_score * 30
	elif card_type == "equipment":
		score = 18000 + def.attack * def.durability * 500 + card_cost * 600
	else:
		# 法术
		score = 14000 + card_cost * 900 + target_score * 45
		if _effects_have_any(def.effects, ["draw", "draw_filtered", "discover", "discover_mirror", "generate_pool"]):
			if int(me.get("hand_count", 0)) >= 9:
				score -= 8000
			else:
				score += 4500
		if _effects_have_any(def.effects, ["summon", "summon_random_tribe", "fill_with_hakimi"]):
			if _first_empty_slot(me) < 0:
				return 0
			score += 6500
		if _effects_have_any(def.effects, ["increase_coin_cap", "gain_coin"]):
			score += 9000 if int(me.get("coin_cap", 3)) < 10 else 1000
		if _effects_have_any(def.effects, ["gain_armor"]):
			score += 6000 if low_hp else 1500
		if def.keywords.has("secret") or def.keywords.has("quest") or def.keywords.has("questline") or def.keywords.has("sidequest"):
			score += 5500

	# 费用完美贴合曲线（打满当回合费用）给予小幅加分。
	if card_cost == coins:
		score += 400
	return score


func _choose_best_slot(def: YXCardDef, me: Dictionary, opponent: Dictionary) -> int:
	var board: Array = me.get("battlefield", [])
	var enemy_board: Array = opponent.get("battlefield", [])
	var has_adj_aura := _effects_have_any(def.effects, ["adjacent_attack_aura"])
	var best_slot := -1
	var best_score := -999999
	for idx in CENTER_SLOT_ORDER:
		if idx >= board.size() or board[idx] != null:
			continue
		var score := 10 - absi(idx - 4)
		if has_adj_aura:
			var adj_count := 0
			if idx > 0 and board[idx - 1] is Dictionary:
				adj_count += 1
			if idx + 1 < board.size() and board[idx + 1] is Dictionary:
				adj_count += 1
			score += adj_count * 100
		# 如果敌方对位有随从，稍微偏好对位站场以呼应正对面机制。
		if idx < enemy_board.size() and enemy_board[idx] is Dictionary:
			score += 3
		if score > best_score:
			best_score = score
			best_slot = idx
	return best_slot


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

func _hero_power_command(view: Dictionary, me: Dictionary, opponent: Dictionary, lethal_only: bool) -> Dictionary:
	if bool(me.get("hero_power_used", false)):
		return {}
	var hero_id := str(me.get("hero_id", ""))
	var hero := _hero_def(hero_id)
	if hero == null:
		return {}
	var coins := int(me.get("available_coins", 0))
	var raw_cost: Variant = me.get("hero_power_cost", hero.skill.get("cost", 0))

	if str(raw_cost) == "X":
		if lethal_only:
			return {}
		if coins < Tuning.STAR_PRAYER_MIN_COINS or int(me.get("hand_count", 0)) >= 10:
			return {}
		var game_limit := _game_limit(hero.skill)
		if game_limit > 0 and _star_prayer_uses >= game_limit:
			return {}
		_star_prayer_uses += 1
		return {
			"type": "hero_power",
			"player": slot,
			"x": mini(Tuning.STAR_PRAYER_X_CAP, coins),
		}

	var cost := int(raw_cost)
	if coins < cost:
		return {}
	if int(me.get("health", 0)) < Tuning.SELF_HARM_HEALTH_THRESHOLD \
		and _effects_damage_own_hero(hero.skill_effects):
		return {}

	# 针对特殊英雄技能做情境守卫，避免负收益乱按技能。
	if hero_id == "hero_hulatang":
		if lethal_only:
			return {}
		if not _should_loan_mac(me, coins):
			return {}
	elif hero_id == "hero_xiaoyan":
		if lethal_only:
			return {}
		var aoe := _evaluate_aoe_effects(hero.skill_effects, me, opponent)
		if int(aoe["net"]) <= 0:
			return {}
	elif hero_id == "hero_zhukuli":
		if lethal_only:
			return {}
		if _first_empty_slot(me) < 0:
			return {}
	elif hero_id == "hero_leien":
		if lethal_only:
			return {}
		if _first_empty_slot(me) < 0:
			return {}

	var targeting: Dictionary = me.get("hero_targeting", {})
	var effects := _active_hero_skill_effects(me, hero)
	if targeting.has("required"):
		if not bool(targeting["required"]):
			return {} if lethal_only else {"type": "hero_power", "player": slot}
		var pick := _pick_best_target(view, me, opponent, targeting, effects)
		if pick.is_empty():
			return {}
		if lethal_only and not bool(pick["lethal"]):
			return {}
		if int(pick["score"]) <= 0 and not bool(pick["lethal"]):
			return {}
		return {"type": "hero_power", "player": slot, "chosen": pick["target"]}

	var kind := _required_target_kind(effects)
	if kind.is_empty():
		return {} if lethal_only else {"type": "hero_power", "player": slot}
	var fallback_pick := _pick_best_target(view, me, opponent, {"required": true, "kind": kind}, effects)
	if fallback_pick.is_empty():
		return {}
	if lethal_only and not bool(fallback_pick["lethal"]):
		return {}
	if int(fallback_pick["score"]) <= 0 and not bool(fallback_pick["lethal"]):
		return {}
	return {"type": "hero_power", "player": slot, "chosen": fallback_pick["target"]}


func _should_loan_mac(me: Dictionary, coins: int) -> bool:
	var hand: Array = me.get("hand_cards", [])
	for raw_card in hand:
		if not raw_card is Dictionary:
			continue
		var card_cost := int(raw_card.get("cost", 0))
		if card_cost > coins and card_cost <= coins + 2:
			return true
	return false


func _active_hero_skill_effects(me: Dictionary, hero: YXHeroDef) -> Array:
	var skill: Dictionary = me.get("hero_skill", {})
	if str(skill.get("name", "")) == "暗影之力":
		# 暗影形态替换后的 2 费打 2 技能
		return [{"actions": [{"type": "damage", "value": 2, "target": "chosen"}]}]
	return hero.skill_effects


func _game_limit(skill: Dictionary) -> int:
	var limit: Dictionary = skill.get("limit", {})
	if str(limit.get("per", "")) == "game":
		return int(limit.get("count", 0))
	return 0


# ---------------------------------------------------------------------------
# 攻击与换怪决策
# ---------------------------------------------------------------------------

func _has_board_lethal(me: Dictionary, opponent: Dictionary) -> bool:
	var enemy_hp := int(opponent.get("health", 0)) + int(opponent.get("armor", 0))
	if enemy_hp <= 0:
		return false
	var has_taunt := _has_enemy_taunt(opponent)
	var total_face := 0
	for minion in me.get("battlefield", []):
		if not minion is Dictionary or not _can_attack(minion):
			continue
		if _can_minion_hit_hero(minion, has_taunt):
			var remaining := (2 if minion.get("keywords", []).has("windfury") else 1) - int(minion.get("attacks_this_turn", 0))
			total_face += int(minion.get("attack", 0)) * maxi(1, remaining)
	var hero_targets: Array = me.get("hero_attack_targets", [])
	for target in hero_targets:
		if str(target.get("type", "")) == "hero":
			total_face += _hero_attack_power(me)
			break
	return total_face >= enemy_hp


func _lethal_face_attack(me: Dictionary, opponent: Dictionary) -> Dictionary:
	var has_taunt := _has_enemy_taunt(opponent)
	for minion in me.get("battlefield", []):
		if not minion is Dictionary or not _can_attack(minion):
			continue
		if _can_minion_hit_hero(minion, has_taunt):
			_attacked[int(minion.get("instance_id", -1))] = true
			return _hero_attack_command_for_minion(minion)
	for target in me.get("hero_attack_targets", []):
		if str(target.get("type", "")) == "hero":
			return {
				"type": "attack", "player": slot, "attacker_instance": -2,
				"target_type": "hero", "target_index": -1,
			}
	return {}


func _attack_command(me: Dictionary, opponent: Dictionary) -> Dictionary:
	var board: Array = me.get("battlefield", [])
	var eligible: Array = []
	for minion in board:
		if minion is Dictionary and _can_attack(minion):
			eligible.append(minion)
	if eligible.is_empty():
		return {}

	var taunts: Array = []
	var enemy_targets: Array = []
	var enemy_board: Array = opponent.get("battlefield", [])
	for index in enemy_board.size():
		var minion: Variant = enemy_board[index]
		if not minion is Dictionary or bool(minion.get("stealth", false)):
			continue
		var entry := {"minion": minion, "index": index}
		enemy_targets.append(entry)
		if minion.get("keywords", []).has("taunt"):
			taunts.append(entry)

	var enemy_hp := int(opponent.get("health", 0)) + int(opponent.get("armor", 0))
	var own_low_hp := int(me.get("health", 30)) <= Tuning.LOW_HERO_HEALTH_THRESHOLD

	var best_cmd: Dictionary = {}
	var best_attacker_id := -1
	var best_score := -999999

	for attacker in eligible:
		var atk := int(attacker.get("attack", 0))
		var my_hp := int(attacker.get("health", 0))
		var my_val := _minion_threat(attacker)
		var keywords: Array = attacker.get("keywords", [])
		var flying := keywords.has("flying")
		var rush_only := bool(attacker.get("summoning_sick", false)) \
			and keywords.has("rush") and not keywords.has("charge")
		var must_hit_taunt := not taunts.is_empty() and not flying
		var hero_allowed := not must_hit_taunt and not rush_only and not bool(attacker.get("hero_attack_restricted", false))

		# 1. 单卡直接斩杀英雄
		if Tuning.ATTACK_LETHAL_HERO and hero_allowed and atk >= enemy_hp:
			_attacked[int(attacker.get("instance_id", -1))] = true
			return _hero_attack_command_for_minion(attacker)

		var pool: Array = taunts if must_hit_taunt else enemy_targets
		for entry in pool:
			var target: Dictionary = entry["minion"]
			var t_atk := int(target.get("attack", 0))
			var t_hp := int(target.get("health", 0))
			var t_threat := _minion_threat(target)
			var kills := atk >= t_hp
			var survives := my_hp > t_atk
			var score := -999999

			if kills and survives:
				# 稳吃白嫖：优先吃高威胁目标，同时优先用刚好能吃的小随从（减少溢出浪费）。
				var overkill := atk - t_hp
				score = 5000 + t_threat * 40 - overkill * 15 - my_val * 4
			elif kills and (float(t_threat) >= float(my_val) * Tuning.FAVORABLE_TRADE_RATIO or own_low_hp and t_atk >= 3 or target.get("keywords", []).has("taunt") or bool(target.get("bounty_marked", false))):
				# 以小换大 / 解关键威胁 / 破嘲讽 / 吃赏金
				score = 3200 + (t_threat - my_val) * 35 + t_threat * 15
			elif must_hit_taunt or not hero_allowed:
				# 必须打嘲讽或突袭当回合：优先打能击杀或残血/低反伤的目标。
				if kills:
					score = 2600 + t_threat * 25 - my_val * 10
				else:
					# 如果多个己方随从合击能打死这只嘲讽，先用攻击适中/血厚或小随从垫刀。
					score = 800 + t_threat * 10 - t_atk * 20 - (atk - mini(atk, t_hp)) * 10
			elif own_low_hp and t_atk >= 4 and atk >= 2:
				# 低血量危急时即使不能单杀也考虑垫刀控场。
				score = 1200 + t_atk * 30 - my_val * 15

			if score > best_score:
				best_score = score
				best_attacker_id = int(attacker.get("instance_id", -1))
				best_cmd = _minion_attack_command(attacker, entry)

		# 2. 打脸评分（若没有更优解场，则攻击敌方英雄）
		if hero_allowed:
			var face_score := 2000 + atk * 35
			if enemy_hp <= 12:
				face_score += 900
			if not own_low_hp and enemy_targets.is_empty():
				face_score += 500
			if face_score > best_score:
				best_score = face_score
				best_attacker_id = int(attacker.get("instance_id", -1))
				best_cmd = _hero_attack_command_for_minion(attacker)

	if not best_cmd.is_empty() and best_attacker_id >= 0:
		_attacked[best_attacker_id] = true
	return best_cmd


func _hero_attack_command(me: Dictionary, opponent: Dictionary) -> Dictionary:
	var hero_targets: Array = me.get("hero_attack_targets", [])
	if hero_targets.is_empty():
		return {}
	var hero_atk := _hero_attack_power(me)
	var hero_ehp := int(me.get("health", 0)) + int(me.get("armor", 0))
	var enemy_ehp := int(opponent.get("health", 0)) + int(opponent.get("armor", 0))
	var enemy_board: Array = opponent.get("battlefield", [])

	# 英雄攻击直接斩杀
	for target in hero_targets:
		if str(target.get("type", "")) == "hero" and hero_atk >= enemy_ehp:
			return {
				"type": "attack", "player": slot, "attacker_instance": -2,
				"target_type": "hero", "target_index": -1,
			}

	var best_target: Dictionary = {}
	var best_score := -999999
	for target in hero_targets:
		var t_type := str(target.get("type", ""))
		if t_type == "hero":
			var score := 1200 + hero_atk * 25
			if score > best_score:
				best_score = score
				best_target = target
		elif t_type == "minion":
			var idx := int(target.get("index", -1))
			if idx < 0 or idx >= enemy_board.size() or not enemy_board[idx] is Dictionary:
				continue
			var minion: Dictionary = enemy_board[idx]
			var m_atk := int(minion.get("attack", 0))
			var m_hp := int(minion.get("health", 0))
			if hero_ehp <= m_atk:
				continue
			var kills := hero_atk >= m_hp
			var safe := (hero_ehp - m_atk) >= Tuning.HERO_ATTACK_SAFE_HP
			if kills and (safe or m_atk >= 4 or minion.get("keywords", []).has("taunt")):
				var score := 2500 + _minion_threat(minion) * 35 - m_atk * 40
				if score > best_score:
					best_score = score
					best_target = target
			elif minion.get("keywords", []).has("taunt") and safe:
				var score := 600 - m_atk * 25
				if score > best_score:
					best_score = score
					best_target = target

	if best_target.is_empty():
		return {}
	return {
		"type": "attack",
		"player": slot,
		"attacker_instance": -2,
		"target_type": str(best_target.get("type", "hero")),
		"target_index": int(best_target.get("index", -1)),
	}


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


func _can_minion_hit_hero(attacker: Dictionary, has_enemy_taunt: bool) -> bool:
	var keywords: Array = attacker.get("keywords", [])
	var flying := keywords.has("flying")
	var rush_only := bool(attacker.get("summoning_sick", false)) \
		and keywords.has("rush") and not keywords.has("charge")
	if has_enemy_taunt and not flying:
		return false
	return not rush_only and not bool(attacker.get("hero_attack_restricted", false))


func _has_enemy_taunt(opponent: Dictionary) -> bool:
	for minion in opponent.get("battlefield", []):
		if minion is Dictionary and not bool(minion.get("stealth", false)) and minion.get("keywords", []).has("taunt"):
			return true
	return false


func _hero_attack_power(me: Dictionary) -> int:
	var total := int(me.get("temporary_attack", 0))
	var eq: Variant = me.get("equipment", null)
	if eq is Dictionary:
		total += int(eq.get("attack", 0))
	return total


func _hero_attack_command_for_minion(attacker: Dictionary) -> Dictionary:
	return {
		"type": "attack",
		"player": slot,
		"attacker_instance": int(attacker.get("instance_id", -1)),
		"target_type": "hero",
		"target_index": -1,
	}


func _minion_attack_command(attacker: Dictionary, entry: Dictionary) -> Dictionary:
	return {
		"type": "attack",
		"player": slot,
		"attacker_instance": int(attacker.get("instance_id", -1)),
		"target_type": "minion",
		"target_index": int(entry["index"]),
	}


func _minion_threat(minion: Dictionary) -> int:
	var atk := int(minion.get("attack", 0))
	var hp := int(minion.get("health", 0))
	var score := atk * Tuning.ATTACK_VALUE_ATTACK_WEIGHT + hp
	score += _keyword_list_bonus(minion.get("keywords", []))
	if bool(minion.get("bounty_marked", false)):
		score += Tuning.BOUNTY_MARKED_BONUS
	if bool(minion.get("frozen", false)):
		score -= mini(atk * 2, 6)
	return maxi(1, score)


func _keyword_list_bonus(keywords: Array) -> int:
	var bonus := 0
	if keywords.has("taunt"):
		bonus += Tuning.KEYWORD_TAUNT_BONUS
	if keywords.has("windfury"):
		bonus += Tuning.KEYWORD_WINDFURY_BONUS
	if keywords.has("flying"):
		bonus += Tuning.KEYWORD_FLYING_BONUS
	if keywords.has("reborn"):
		bonus += Tuning.KEYWORD_REBORN_BONUS
	if keywords.has("stealth"):
		bonus += Tuning.KEYWORD_STEALTH_BONUS
	if keywords.has("charge"):
		bonus += Tuning.KEYWORD_CHARGE_BONUS
	if keywords.has("rush"):
		bonus += Tuning.KEYWORD_RUSH_BONUS
	return bonus


# ---------------------------------------------------------------------------
# 智能目标选择（统一处理 targeting["targets"] 与 kind 兜底）
# ---------------------------------------------------------------------------

func _pick_best_target(
	view: Dictionary,
	me: Dictionary,
	opponent: Dictionary,
	targeting: Dictionary,
	effects: Array
) -> Dictionary:
	var legal_targets: Array = []
	if targeting.has("targets"):
		legal_targets = targeting["targets"]
	else:
		legal_targets = _build_fallback_targets(view, str(targeting.get("kind", "chosen")))
	if legal_targets.is_empty():
		return {}

	var intent := _classify_effects_intent(effects, str(targeting.get("kind", "")))
	var est_dmg := _estimate_effect_damage(effects, me)
	var has_kill_bonus := _effects_have_any(effects, ["if_kill", "draw_on_kill", "buff_per_kill"])

	var best_target: Dictionary = {}
	var best_score := -999999
	var best_lethal := false

	for target in legal_targets:
		if not target is Dictionary:
			continue
		var t_type := str(target.get("type", ""))
		var t_player := int(target.get("player", -1))
		var is_friendly := t_player == slot
		var score := -999999
		var lethal := false

		if intent == "heal":
			if not is_friendly:
				continue
			if t_type == "hero":
				var missing := int(me.get("max_health", 30)) - int(me.get("health", 30))
				if missing <= 0:
					continue
				score = missing * 25 + (300 if int(me.get("health", 30)) <= Tuning.LOW_HERO_HEALTH_THRESHOLD else 0)
			elif t_type == "minion":
				var m := _find_minion_by_id(me, int(target.get("instance_id", -1)))
				var missing := int(m.get("max_health", 0)) - int(m.get("health", 0))
				if missing <= 0:
					continue
				score = missing * 20 + _minion_threat(m) * 8
		elif intent == "buff":
			if not is_friendly or t_type != "minion":
				continue
			var m := _find_minion_by_id(me, int(target.get("instance_id", -1)))
			if m.is_empty():
				continue
			score = 100 + _minion_threat(m) * 18
			if bool(m.get("can_attack", false)):
				score += 120
			if m.get("keywords", []).has("windfury"):
				score += 150
		elif intent == "removal":
			if is_friendly or t_type != "minion":
				continue
			var m := _find_minion_by_id(opponent, int(target.get("instance_id", -1)))
			if m.is_empty():
				continue
			score = 100 + _minion_threat(m) * 30
		else:
			# 伤害型（含绯瞳技能）
			if is_friendly:
				continue
			if t_type == "hero":
				var ehp := int(opponent.get("health", 0)) + int(opponent.get("armor", 0))
				if est_dmg >= ehp and ehp > 0:
					score = 100000
					lethal = true
				else:
					score = 120 + est_dmg * 18
					if ehp <= 12:
						score += 150
			elif t_type == "minion":
				var m := _find_minion_by_id(opponent, int(target.get("instance_id", -1)))
				if m.is_empty():
					continue
				var m_hp := int(m.get("health", 1))
				var threat := _minion_threat(m)
				if est_dmg >= m_hp:
					var overkill := est_dmg - m_hp
					score = 400 + threat * 35 - overkill * 18
					if has_kill_bonus:
						score += 180
				else:
					score = 80 + threat * 12 + mini(est_dmg, m_hp) * 15

		if score > best_score:
			best_score = score
			best_target = target
			best_lethal = lethal

	if best_target.is_empty():
		return {}
	return {"target": best_target, "score": best_score, "lethal": best_lethal}


func _build_fallback_targets(view: Dictionary, kind: String) -> Array:
	var players: Array = view.get("players", [])
	if players.size() < 2:
		return []
	var result: Array = []
	if kind == "chosen_hero":
		for p_idx in [1 - slot, slot]:
			if int(players[p_idx].get("health", 0)) > 0:
				result.append({"type": "hero", "player": p_idx})
		return result
	if kind == "chosen":
		for p_idx in [1 - slot, slot]:
			if int(players[p_idx].get("health", 0)) > 0:
				result.append({"type": "hero", "player": p_idx})
			result.append_array(_minion_target_dicts(players[p_idx], p_idx))
	elif kind == "chosen_friendly_minion":
		result.append_array(_minion_target_dicts(players[slot], slot))
	else:
		for p_idx in [1 - slot, slot]:
			result.append_array(_minion_target_dicts(players[p_idx], p_idx))
	return result


func _minion_target_dicts(player: Dictionary, player_index: int) -> Array:
	var result: Array = []
	for minion in player.get("battlefield", []):
		if minion is Dictionary and not bool(minion.get("stealth", false)):
			result.append({
				"type": "minion",
				"player": player_index,
				"instance_id": int(minion.get("instance_id", -1)),
			})
	return result


func _classify_effects_intent(effects: Array, kind: String) -> String:
	if kind == "chosen_friendly_minion":
		return "heal" if _effects_have_any(effects, ["heal", "heal_full"]) and not _effects_have_any(effects, ["buff", "double_stats", "gain_keyword"]) else "buff"
	var has_dmg := _effects_have_any(effects, DAMAGE_ACTIONS)
	var has_removal := _effects_have_any(effects, REMOVAL_ACTIONS)
	var has_heal := _effects_have_any(effects, ["heal", "heal_full"])
	var has_buff := _effects_have_any(effects, ["buff", "double_stats", "gain_keyword", "attack_from_health"])
	if has_dmg:
		return "damage"
	if has_removal:
		return "removal"
	if has_heal and not has_buff:
		return "heal"
	if has_buff:
		return "buff"
	return "damage"


func _estimate_effect_damage(effects: Array, me: Dictionary) -> int:
	var total := 0
	for effect in effects:
		for action in _effect_actions(effect):
			if not action is Dictionary:
				continue
			var a_type := str(action.get("type", ""))
			if a_type == "damage_bonus_per_friendly_minion":
				total += int(action.get("value", 1)) + _board_minion_count(me)
			elif a_type == "feitong_wisdom":
				total += int(action.get("value", 5))
			elif a_type in DAMAGE_ACTIONS:
				total += int(action.get("value", action.get("amount", 2)))
	return maxi(1, total)


# ---------------------------------------------------------------------------
# AOE 与场面辅助分析
# ---------------------------------------------------------------------------

func _evaluate_aoe_effects(effects: Array, me: Dictionary, opponent: Dictionary) -> Dictionary:
	var is_aoe := false
	var symmetrical := false
	var net := 0
	for effect in effects:
		for action in _effect_actions(effect):
			if not action is Dictionary:
				continue
			var a_type := str(action.get("type", ""))
			var t := str(action.get("target", ""))
			if not (t in SYMMETRICAL_TARGETS or t in ENEMY_AOE_TARGETS):
				continue
			if a_type in ["damage", "destroy", "return_minions", "silence_minions", "damage_by_health"]:
				is_aoe = true
				var dmg := 99 if a_type in ["destroy", "return_minions"] else int(action.get("value", 1))
				if t in SYMMETRICAL_TARGETS:
					symmetrical = true
					net += _board_aoe_value(opponent, dmg) - _board_aoe_value(me, dmg)
				else:
					net += _board_aoe_value(opponent, dmg)
	return {"is_aoe": is_aoe, "symmetrical": symmetrical, "net": net}


func _can_aoe_lethal_hero(effects: Array, _me: Dictionary, opponent: Dictionary) -> bool:
	var ehp := int(opponent.get("health", 0)) + int(opponent.get("armor", 0))
	if ehp <= 0:
		return false
	var dmg := 0
	for effect in effects:
		for action in _effect_actions(effect):
			if not action is Dictionary:
				continue
			var a_type := str(action.get("type", ""))
			var t := str(action.get("target", ""))
			if a_type == "damage" and t in ["enemy_hero", "all_enemies", "all_characters", "all_other_characters"]:
				dmg += int(action.get("value", 0))
	return dmg >= ehp


func _board_aoe_value(player: Dictionary, dmg: int) -> int:
	var total := 0
	for minion in player.get("battlefield", []):
		if not minion is Dictionary:
			continue
		var hp := int(minion.get("health", 1))
		var threat := _minion_threat(minion)
		if dmg >= hp:
			total += threat + 4
		else:
			total += maxi(1, int(float(threat) * float(dmg) / float(maxi(1, hp))))
	return total


func _is_friendly_board_buff_only(effects: Array) -> bool:
	var found := false
	for effect in effects:
		for action in _effect_actions(effect):
			if not action is Dictionary:
				continue
			var a_type := str(action.get("type", ""))
			var t := str(action.get("target", ""))
			if a_type in ["buff", "gain_keyword", "double_stats"] and t == "all_friendly_minions":
				found = true
			else:
				return false
	return found


func _is_pure_heal_effects(effects: Array) -> bool:
	var found := false
	for effect in effects:
		for action in _effect_actions(effect):
			if not action is Dictionary:
				continue
			var a_type := str(action.get("type", ""))
			if a_type in ["heal", "heal_full"]:
				found = true
			else:
				return false
	return found


func _total_friendly_missing_health(me: Dictionary) -> int:
	var missing := maxi(0, int(me.get("max_health", 30)) - int(me.get("health", 30)))
	for minion in me.get("battlefield", []):
		if minion is Dictionary:
			missing += maxi(0, int(minion.get("max_health", 0)) - int(minion.get("health", 0)))
	return missing


func _board_minion_count(player: Dictionary) -> int:
	var count := 0
	for minion in player.get("battlefield", []):
		if minion is Dictionary:
			count += 1
	return count


func _find_minion_by_id(player: Dictionary, iid: int) -> Dictionary:
	for minion in player.get("battlefield", []):
		if minion is Dictionary and int(minion.get("instance_id", -1)) == iid:
			return minion
	return {}


func _effect_actions(effect: Variant) -> Array:
	if effect is Dictionary:
		return effect.get("actions", [])
	return effect.actions


func _effects_have_any(effects: Array, action_types: Array) -> bool:
	for effect in effects:
		for action in _effect_actions(effect):
			if action is Dictionary and action_types.has(str(action.get("type", ""))):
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
		var actions: Array = _effect_actions(effect)
		if not effect is Dictionary:
			actions = effect.actions + effect.else_actions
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
