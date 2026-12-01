class_name YXPlayerState
extends RefCounted
## 单个玩家的完整运行时状态。字段与实现计划 GameState 要求一一对应。


const HAND_LIMIT := 10
const BATTLEFIELD_SLOTS := 10
const CENTER_SLOTS := [4, 5]
const BASE_COIN_CAP := 3
const MAX_COIN_CAP := 12

var player_index: int = 0
var hero_def: YXHeroDef = null
var health: int = 0
var max_health: int = 0
var armor: int = 0

# 杀币：current_coins 是本回合普通杀币；temp_coins 是清除阶段消失的临时杀币。
var coin_cap: int = 0
var current_coins: int = 0
var temp_coins: int = 0
var coin_gain_penalty: int = 0

var hand: Array[YXCardInstance] = []
var deck: Array[YXCardInstance] = []
var discard: Array[YXCardInstance] = []
var battlefield: Array = []
var next_spell_discount: int = 0
var armed_card_rules: Array[Dictionary] = []
var no_damage_start: int = 0
var no_damage_end: int = 0
var pending_spell_damage: int = 0
var spell_damage: int = 0
var last_turn_damage_taken: int = 0
var damage_taken_this_turn: int = 0
var hero_hit_this_turn: bool = false
var copy_enemy_plays_on_turn: int = -1
var coin_cap_reduction: int = 0
var temporary_attack: int = 0
var nami_turn: int = -1
var nami_triggers: int = 0
var hero_attacked: bool = false
var immune_on_turn: int = -1
var damage_guard: Callable
var auto_cast_placed_card: Callable
var equipment: YXCardInstance = null

var shadow_priest: bool = false
var hero_skill_override: Dictionary = {}
var cards_played_this_turn: int = 0
var minion_cards_played_this_turn: int = 0
var spell_schools_this_turn: Dictionary = {}
var spell_schools_used: Dictionary = {}
var revision_turns: Dictionary = {}
var spell_discount_on_turn: int = -1
var scheduled_spell_discount: int = 0
var next_skill_minion_damage_bonus: int = 0
var fire_quest_stages: int = 0
var dead_undead: Array[YXCardDef] = []
var dead_undead_this_turn: int = 0
var dead_beasts_this_turn: int = 0
var soul_seeds_died: int = 0
var friendly_life_damage_taken: int = 0
var beast_bounties: Dictionary = {}
var temporary_spell_discount: int = 0
var coin_cap_growth: int = 0
var hero_power_available: bool = true
var hero_power_used_this_turn: bool = false
var fatigue_count: int = 0
var turn_count: int = 0

# 条件求值器使用的回合内统计。
var dealt_spell_damage_this_turn: bool = false
var played_choose_card_this_turn: bool = false
var minions_played_this_turn: int = 0
var choose_cards_played_this_turn: int = 0

# 战吼产生的下一技能修正（使用后由控制器清空）。
var next_skill_cost_delta: int = 0
var next_skill_damage_bonus: int = 0
# 抉择模式升级（荒野之主 / 兽魂觉醒）。
var choose_mode_modifier: Dictionary = {}
# 本回合第一个抉择执行的动作，供荒野祭司重复。
var first_choice_actions_this_turn: Array = []
var first_choice_turn: int = -1
var first_choice_target: Variant = null
var first_choice_source: Variant = null
var first_choice_spell: bool = false


static func create(hero: YXHeroDef, index: int) -> YXPlayerState:
	## 从 HeroDef 创建玩家状态。
	var player := YXPlayerState.new()
	player.player_index = index
	player.hero_def = hero
	player.max_health = hero.health
	player.health = hero.health
	player.coin_cap = BASE_COIN_CAP
	player.current_coins = 0
	player.temp_coins = 0
	player.battlefield.resize(BATTLEFIELD_SLOTS)
	return player


static func coin_cap_for_turn(turn: int) -> int:
	## 第 1 回合杀币上限 3，之后每回合 +1，封顶 12。
	assert(turn >= 1, "玩家回合数必须从 1 开始")
	return min(BASE_COIN_CAP + turn - 1, MAX_COIN_CAP)


func reset_coins_for_turn() -> void:
	## 准备阶段：重置到当前上限，不保留上回合未用杀币。
	coin_cap = maxi(0, mini(MAX_COIN_CAP, coin_cap_for_turn(turn_count) + coin_cap_growth) - coin_cap_reduction)
	hero_attacked = false
	if turn_count > no_damage_end and pending_spell_damage > 0:
		spell_damage += pending_spell_damage
		pending_spell_damage = 0
	temp_coins = 0
	current_coins = max(coin_cap - coin_gain_penalty, 0)
	# 贷款类惩罚只影响本回合重置量，消耗后即清除，不影响后续上限增长。
	coin_gain_penalty = 0


func clear_temp_coins() -> void:
	## 清除阶段：临时杀币全部消失。
	temp_coins = 0


func available_coins() -> int:
	## 当前可用 = 普通杀币 + 临时杀币。
	return current_coins + temp_coins


func spend_coins(amount: int) -> bool:
	## 支付杀币。临时杀币优先消耗，再消耗普通杀币；本阶段只提供状态原语。
	if amount < 0 or amount > available_coins():
		return false
	var from_temp: int = min(temp_coins, amount)
	temp_coins -= from_temp
	current_coins -= amount - from_temp
	return true


func draw_top() -> YXCardInstance:
	## 从牌库顶抽一张。牌库顶约定为数组末尾；返回 null 表示空库疲劳。
	if deck.is_empty():
		fatigue_count += 1
		# 空库抽牌 = 疲劳：第 N 次造成 N 点伤害，护甲先扣，在抽牌阶段结算。
		take_damage(fatigue_count)
		return null
	var card: YXCardInstance = deck.pop_back()
	card.zone = "hand"
	return card


func add_drawn_card(card: YXCardInstance, actual_draw: bool = false) -> String:
	## 抽到后按手牌上限路由：手牌满 10 直接进弃牌堆，否则入手牌。
	var auto_portal := card.get_id() == "spl_shenyuan_zhimen"
	if auto_portal or (actual_draw and card.card_def.keywords.has("cast_when_drawn")):
		card.zone = "discard"
		discard.append(card)
		if auto_portal and not actual_draw and auto_cast_placed_card.is_valid():
			auto_cast_placed_card.call(card)
		return "auto_cast"
	if hand.size() >= HAND_LIMIT:
		card.zone = "discard"
		discard.append(card)
		return "discard"
	card.zone = "hand"
	hand.append(card)
	return "hand"


func take_damage(amount: int, source_owner: int = -1) -> int:
	## 伤害原语：护甲先扣，再扣生命；返回实际生命损失量。
	if amount <= 0 or (damage_guard.is_valid() and bool(damage_guard.call(amount))):
		return 0
	var absorbed: int = min(armor, amount)
	armor -= absorbed
	var health_loss: int = amount - absorbed
	health -= health_loss
	hero_hit_this_turn = true
	damage_taken_this_turn += health_loss
	if source_owner == player_index:
		friendly_life_damage_taken += health_loss
	return health_loss


func is_dead() -> bool:
	return health <= 0


func has_empty_battlefield_slot() -> bool:
	## 战场满员判定原语；具体召唤失败日志由结算队列记录。
	return battlefield.any(func(slot): return slot == null)


func damage_is_restricted() -> bool:
	return no_damage_start > 0 and turn_count >= no_damage_start and turn_count <= no_damage_end


func hero_attack_value() -> int:
	return temporary_attack + (equipment.card_def.attack if equipment != null else 0)
