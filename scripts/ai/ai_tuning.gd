class_name YXAiTuning
extends RefCounted
## 人机对战 v1 的可调参数表。
## 只放数值与枚举，不引用 Node / Control；改难度时优先改这里。

# --- 表现节奏（由战斗界面读取，策略模块本身不 sleep）---
const ACTION_DELAY_MIN := 0.6
const ACTION_DELAY_MAX := 0.8

# --- 安全阀 ---
const MAX_ACTIONS_PER_TURN := 200
const MAX_IDLE_TURNS := 3

# --- 出牌优先级：目标牌 > 随从 > 其他，同档按费用与攻血和 ---
const PLAY_TIER_TARGETED := 3
const PLAY_TIER_MINION := 2
const PLAY_TIER_OTHER := 1
const PLAY_SCORE_TIER_STEP := 1000000
const PLAY_SCORE_COST_STEP := 1000

# --- 自我伤害 ---
# 英雄生命低于该值时，不再主动打出会伤害自己英雄的牌。
const SELF_HARM_HEALTH_THRESHOLD := 10

# --- 攻击 ---
# “稳吃”要求攻击力 >= 目标生命，且自身生命 > 目标攻击力。
const ATTACK_STABLE_SURVIVE := true
# 目标价值 = 攻击力 * 权重 + 生命。
const ATTACK_VALUE_ATTACK_WEIGHT := 3
# 必须打嘲讽时，优先挑攻击力最低的嘲讽（减少反伤）。
const TAUNT_THREAT_ATTACK_WEIGHT := 10
# 能在本回合直接击杀敌方英雄时优先斩杀。
const ATTACK_LETHAL_HERO := true

# --- 英雄技能 ---
# 星祈 X 上限（与卡牌定义 x_range 一致），以及最低可支付杀币数。
const STAR_PRAYER_X_CAP := 12
const STAR_PRAYER_MIN_COINS := 1