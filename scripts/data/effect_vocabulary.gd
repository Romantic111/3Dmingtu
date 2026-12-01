class_name YXEffectVocabulary
extends RefCounted
## 效果语言词汇表。扩展项必须同步登记 docs/extension_registry.md。

const BASE_TRIGGERS = [
	"battlecry", "deathrattle", "on_play", "passive", "hero_power",
	"after_play_minion", "on_friendly_kill_marked", "on_attack_minion", "on_draw",
]
const EXTENSION_TRIGGERS = ["opponent_play_card", "friendly_healed", "self_damaged", "friendly_beast_died", "friendly_spell_cast", "own_turn_ended", "friendly_choice_played", "before_reborn", "after_minion_combat"]

const CONDITION_TYPES = [
	"used_hero_power_this_turn", "played_choose_card_this_turn",
	"dealt_spell_damage_this_turn", "minions_played_this_turn",
	"own_hero_health", "other_dragon_on_board", "controls_tribe",
	"friendly_minion_gained_attack", "all_friendly_minions_symmetric",
	"played_other_card_this_turn", "has_weapon", "chosen_frozen", "card_corrupted", "chosen_died", "chosen_in_center", "x_range",
]

const BASE_ACTION_TYPES = [
	"damage", "heal", "buff", "set_stat", "double_stats", "destroy",
	"discard", "summon", "draw", "gain_armor", "gain_coin",
	"reduce_coin_cap", "reduce_coins", "freeze", "mark", "gain_keyword",
	"discover", "discover_mirror", "equip", "choose_one",
	"choose_mode_upgrade", "repeat_first_choose_effect_this_turn",
	"revive_killed", "damage_random", "reflect_damage", "hero_attack_buff",
	"spell_damage_next_skill", "skill_cost_next", "skill_damage_aura",
	"skill_cost_aura", "damage_restriction", "delayed_debuff",
	"reset_hero_power", "pay_coins", "symmetrize_target",
	"add_mirror_to_hand", "random_card_from_discard", "random_card_from_deck",
	"dynamic_attack", "gain_weapon_attack_per_destroyed",
]
const EXTENSION_ACTION_TYPES = [
	"damage_bonus_per_friendly_minion", "if_drawn_tribe", "reduce_cost",
	"if_kill", "buff_per_kill", "buff_per_damage_dealt",
	"missiles", "generate_pool", "draw_filtered", "spell_discount", "deck_spell_discount",
	"arm_card_rule", "transform_minion", "twin_spell", "freeze_neighbors", "draw_on_kill",
	"damage_drawn_cost", "shuffle_named", "borrow_minion", "shadowflame", "road_damage", "reincarnation_fire", "explosion_rift", "death_choice",
	"attack_from_health", "copy_enemy_deck", "shadow_hero_power", "return_minions", "silence_minions",
	"damage_by_health", "control_minion", "increase_coin_cap", "blade_flurry", "summon_random_tribe",
	"healing_to_damage", "adjacent_attack_aura", "beast_charge_aura", "feitong_wisdom",
	"aura_until_next_turn", "heal_full", "spell_damage_aura",
	"on_play_choose_card_add_remaining_options_copy",
	"fill_with_hakimi",
	"minion_tactic", "attack_hero_armor_strip", "no_solo_hero_attack", "minion_only_first_attack",
	"healing_to_damage_capped", "beast_rush_aura",
]

const BASE_DURATIONS = [
	"permanent", "this_turn", "until_your_next_turn", "until_next_skill", "this_game",
]
const EXTENSION_DURATIONS = ["own_next_2_turns"]

const TARGETS = [
	"self", "chosen", "effect_target", "chosen_minion", "chosen_friendly_minion",
	"chosen_hero", "chosen_friendly_character", "all_other_minions", "all_other_characters", "all_other_friendly_minions", "random_enemy_minion",
	"all_characters", "all_friendly_characters", "all_minions", "all_enemy_minions", "all_friendly_minions", "own_hero",
	"enemy_hero", "opponent_hero", "opponent", "own_hand", "drawn_card",
	"opponent_played_card", "opposite_of_chosen", "adjacent_of_chosen",
]
const TARGET_SCOPES = ["chosen", "all", "all_other_minions", "event_source"]
const TARGET_FILTERS = [
	"friendly_dragon", "friendly_other_dragon", "enemy_minion", "minion",
	"healthy_minion", "wounded_minion", "hunzhong_on_board", "friendly_beast", "friendly_demon", "friendly_minion", "frozen_minion", "weak_enemy_minion", "borrowable_enemy_beast", "combo_wounded_enemy",
]
const KEYWORDS = [
	"taunt", "charge", "rush", "battlecry", "deathrattle", "reborn",
	"discover", "choose_one", "evade", "silence", "remove", "trample",
	"mirror", "elusive", "freeze", "flying", "resonance", "stealth", "windfury", "corrupt", "secret", "quest", "questline",
	"counterspell", "sidequest", "twinspell", "cast_when_drawn",
	"random_minion_attack", "elusive",
]
const CLASSES = ["warlock", "mage", "hunter", "rogue", "druid", "warrior", "priest", "shaman", "ranger", "neutral"]
const RARITIES = ["basic", "common", "rare", "epic", "legendary"]
const TRIBES = ["human", "undead", "elemental", "beast", "demon", "dragon", "naga", "god"]
const SCHOOLS = ["fire", "nature", "shadow", "fel", "arcane", "frost", "holy"]
const LIMIT_PERIODS = ["turn", "game"]
const CAP_RULES = ["allow_overflow", "strict_no_overflow"]
const CHOOSE_MODES = ["do_both_sequential", "do_both_simultaneous"]
const CHOOSE_SCOPES = ["this_game", "this_turn_next"]
const CUSTOM_SCRIPT_CARD_IDS = ["min_xuedingledemaomao", "equip_junhengzhijian"]

static func is_trigger(value: String) -> bool:
	return BASE_TRIGGERS.has(value) or EXTENSION_TRIGGERS.has(value)

static func is_action_type(value: String) -> bool:
	return BASE_ACTION_TYPES.has(value) or EXTENSION_ACTION_TYPES.has(value)

static func is_duration(value: String) -> bool:
	return BASE_DURATIONS.has(value) or EXTENSION_DURATIONS.has(value)
