# 《异学命途》效果结构化语言 v0.1

配套文件：`card_library_v0.1.json`（全部 131 条：8 英雄 / 68 随从 / 40 法术 / 2 装备 / 13 衍生）

## 效果块结构

每张卡的效果是一个数组，每个效果块含 5 个槽位：

```
trigger     触发时机：何时触发
condition   条件（可选）：满足才执行；不满足走 else_actions（若有）
target      目标（可选）：动作作用于谁
actions     动作数组：实际执行什么
duration    持续时间（可选）：permanent / this_turn / until_your_next_turn / until_next_skill / this_game
limit       限次（可选）：如 {"per":"turn","count":2} 或 {"per":"game","count":3}
```

## 触发时机（trigger）枚举

| 值 | 含义 |
|---|---|
| battlecry | 战吼：从手牌入场时 |
| deathrattle | 亡语：死亡进入死亡阶段时 |
| on_play | 法术/装备使用结算时 |
| passive | 常驻被动/光环，靠 condition 监听事件 |
| hero_power | 英雄技能使用时 |
| after_play_minion | 己方随从入场后（黄泉刷新技能） |
| on_friendly_kill_marked | 友方攻击并消灭被标记随从（赏金发布员） |
| on_attack_minion | 装备攻击随从时（均衡之剪） |

## 条件（condition）枚举

used_hero_power_this_turn / played_choose_card_this_turn / dealt_spell_damage_this_turn /
minions_played_this_turn(>=N) / own_hero_health(<=N) / other_dragon_on_board /
controls_tribe(恶魔/野兽) / friendly_minion_gained_attack / all_friendly_minions_symmetric(空场满足) /
chosen_died / chosen_in_center / x_range(1-12)

## 动作（action.type）枚举

damage / heal / buff(攻击,生命) / set_stat / double_stats / destroy / discard /
summon(token,times,bonus,taunt,side,dynamic_stats) / draw / gain_armor / gain_coin /
reduce_coin_cap / reduce_coins / freeze / mark / gain_keyword /
discover / discover_mirror(保留关键词/费用,可覆盖属性) / equip /
choose_one(分支为动作或动作数组) / choose_mode_upgrade(do_both_sequential 荒野之主 / do_both_simultaneous 兽魂觉醒) /
repeat_first_choose_effect_this_turn / revive_killed / damage_random(可分配/不可重复) /
reflect_damage / hero_attack_buff(本回合) / spell_damage_next_skill / skill_cost_next /
skill_damage_aura / skill_cost_aura / damage_restriction / delayed_debuff / reset_hero_power /
pay_coins / symmetrize_target / add_mirror_to_hand / random_card_from_discard / random_card_from_deck /
dynamic_attack / gain_weapon_attack_per_destroyed

## 衍生随从（token）规则

- 全部 0 费、不进牌库、不占构筑位（collectible: false）
- **魂种全局成长（方案A）**：第 N 次召唤的魂种为 N/N，只影响新召唤个体，已在场的魂种不变（retroactive: false）
- 狼有多个规格变体（1/1、2/2、3/2突袭、4/4冲锋、6/6），按来源卡牌引用对应 id

## 特例标记（custom_script: true）

以下卡在通用语言之外需要少量特判，已打标：
- 薛定谔的猫（剩余抉择合并）
- 均衡之剪（对称化转移属性）

## 新增关键词区条目（待并入设计文档）

> **正对面**：以战场中线为轴镜像对齐。我方第 i 个随从的正对面为敌方第 i 个随从；
> 若无对应位置随从，则"正对面"不存在，依赖该目标的牌此部分无效。
> 新随从入场自选位置后，对位关系实时重算。

> **同名随从限次共享**：标注"每回合限N次（同名随从共享次数）"的效果，
> 多个同名随从在场时共用计数器（海之歌娜美）。

> **使用装备牌**：类型名为"装备"，动词统一为"使用装备牌"，避免"装备装备"。


---

## v0.1.1 补充（随 card_library_v0.1.1.json）

- **target 继承规则**：动作未显式写 target 时，继承所在效果块的 target；效果块也无 target 时，随从卡默认 self，法术/技能默认 chosen。修正了风吟龙、三代火龙王、光之帝皇战龙的 target 笔误。
- **临时杀币双模式**：`"cap_rule": "strict_no_overflow": true`（引魂咒，合计不超过上限）与默认模式（满额额外给临时币，可突破上限）并存，互不从属。
- **疲劳**：空牌库抽牌受递增伤害（第n次n点），双方独立计数。
- **手牌上限 10**：超出部分的抽牌直接进入弃牌堆。
- **满场**：直接召唤/镜像到场上失败并消失；洗入牌库、置入手牌不受影响。
- **沉默范围**：清除 嘲讽/冲锋/战吼/亡语/复生/闪避/践踏/扰魔 + 全部附着修饰器（含悲歌等属性改写），不清除 突袭/潜行/飞行/共鸣；光环实时重算；已触发效果不回收。
- **潜行破隐**：主动攻击后移除 / 卡牌效果移除 / 离场重进不保留。
- **贷款买mac**：只影响下回合准备阶段的重置量（基础上限+1后减3，最低0），不影响上限增长。
