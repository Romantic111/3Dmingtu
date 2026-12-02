class_name YXAiTuning
extends RefCounted
## 人机对战 AI 的可调参数表。
## 只放数值与枚举，不引用 Node / Control；改难度时优先改这里。

# --- 表现节奏（由战斗界面读取，策略模块本身不 sleep）---
const ACTION_DELAY_MIN := 0.6
const ACTION_DELAY_MAX := 0.8

# --- 安全阀 ---
const MAX_ACTIONS_PER_TURN := 200
const MAX_IDLE_TURNS := 3

# --- 起手调度 ---
const MULLIGAN_KEEP_MAX_COST := 4

# --- 出牌优先级与权重 ---
const PLAY_TIER_TARGETED := 3
const PLAY_TIER_MINION := 2
const PLAY_TIER_OTHER := 1
const PLAY_SCORE_TIER_STEP := 1000000
const PLAY_SCORE_COST_STEP := 1000
const PLAY_MIN_USEFUL_SCORE := 1
const LETHAL_PRIORITY_SCORE := 5000000

# --- 自我伤害与防守阈值 ---
# 英雄生命低于该值时，不再主动打出会伤害自己英雄的牌。
const SELF_HARM_HEALTH_THRESHOLD := 10
const LOW_HERO_HEALTH_THRESHOLD := 12
const HERO_ATTACK_SAFE_HP := 12

# --- 攻击与随从威胁评估 ---
# “稳吃”要求攻击力 >= 目标生命，且自身生命 > 目标攻击力。
const ATTACK_STABLE_SURVIVE := true
# 目标价值 = 攻击力 * 权重 + 生命 + 关键词/状态加权。
const ATTACK_VALUE_ATTACK_WEIGHT := 3
# 必须打嘲讽时，优先挑攻击力最低的嘲讽（减少反伤）。
const TAUNT_THREAT_ATTACK_WEIGHT := 10
# 能在本回合直接击杀敌方英雄时优先斩杀。
const ATTACK_LETHAL_HERO := true
# 换怪阈值：目标威胁 >= 己方随从价值 * 系数 时愿意以小换大。
const FAVORABLE_TRADE_RATIO := 1.15
const KEYWORD_TAUNT_BONUS := 5
const KEYWORD_WINDFURY_BONUS := 8
const KEYWORD_FLYING_BONUS := 4
const KEYWORD_REBORN_BONUS := 5
const KEYWORD_STEALTH_BONUS := 3
const KEYWORD_CHARGE_BONUS := 4
const KEYWORD_RUSH_BONUS := 2
const BOUNTY_MARKED_BONUS := 10

# --- AOE 收益门槛 ---
const MIN_AOE_NET_VALUE := 2

# --- 英雄技能 ---
# 星祈 X 上限（与卡牌定义 x_range 一致），以及最低可支付杀币数。
const STAR_PRAYER_X_CAP := 12
const STAR_PRAYER_MIN_COINS := 2
