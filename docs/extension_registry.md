# 内部规范扩展注册表

> 本表只登记 `effect_language_spec_v0.md` 原始枚举未覆盖、但 `card_library_v0.1.1.json` 实际使用且设计文档程序文本可证明语义的扩展。校验器对本表与原始枚举同样严格；未登记项必须报错，不得静默放行。

| 类别 | 扩展值 | 使用卡牌 | 设计文档程序文本依据 |
|---|---|---|---|
| action.type | `damage_bonus_per_friendly_minion` | 奥瑞利安·索尔 | “造成1点伤害，每有一个友方随从，伤害+1” |
| action.type | `if_drawn_tribe` | 音龙安宇 | “抽一张牌，若抽到龙族牌，使其费用减少1点” |
| action.type | `reduce_cost` | 音龙安宇 | 同上，目标为刚抽到的牌 |
| action.type | `if_kill` | 火焰领主 | “造成4点伤害，若击杀随从，获得+2/+2” |
| action.type | `buff_per_kill` | 炎帝降世、圣主 | “每消灭一个随从，获得+1/+1” |
| action.type | `buff_per_damage_dealt` | 炎帝 | “造成6点伤害，每造成1点伤害，获得+1/+1” |
| action.type | `aura_until_next_turn` | 窥伺 | “你对手在下个回合中每使用一张牌，便将那张牌的镜像置入你的手牌” |
| action.type | `heal_full` | 屉死一生 | “回复你所有生命值” |
| action.type | `spell_damage_aura` | 稍事休息 | “随后你的英雄获得法术伤害+1” |
| action.type（custom_script） | `on_play_choose_card_add_remaining_options_copy` | 薛定谔的猫 | “将仅含其余抉择选项的该牌置入你的手牌……若其余选项多于一项，合并为一项”；规范明确允许此卡特判 |
| trigger | `opponent_play_card` | 窥伺的嵌套效果 | “对手在下个回合中每使用一张牌……” |
| duration | `own_next_2_turns` | 稍事休息 | “你接下来的两个回合不能造成任何伤害” |

## 其他已裁定结构扩展

这些值不是独立的 `action.type`，但也由校验器按固定枚举处理：

| 字段 | 值 | 依据/语义 |
|---|---|---|
| target | `effect_target` | v0.1.1 补充：显式继承所在效果块 target，用于三张修正后的龙族增益卡 |
| choose_mode_upgrade.scope | `this_game` | 荒野之主：本局影响之后打出的抉择牌 |
| choose_mode_upgrade.scope | `this_turn_next` | 兽魂觉醒：本回合下一个抉择 |
| gain_coin.cap_rule | `strict_no_overflow` | 引魂咒：普通+临时杀币合计不超过当前上限 |
| gain_coin.cap_rule | `allow_overflow` | 通用临时杀币：满额时可额外获得 |
| summon.token | `random_beast` | 兽王、兽群之怒：从可收集野兽随从池随机，不映射具体 token |

## 法术和随从大全

| 字段 | 扩展值 | 对应卡牌与语义 |
|---|---|---|
| action.type | `missiles`, `road_damage`, `explosion_rift`, `reincarnation_fire` | 奥术飞弹、多重射击、地狱公路、炎爆裂隙、轮回业火等牌的伤害与衍生结算 |
| action.type | `generate_pool`, `draw_filtered`, `spell_discount`, `deck_spell_discount` | 唤醒、远古谜团、奥术强化、咒术洪流等牌的生成、抽牌和费用修正 |
| action.type | `arm_card_rule`, `death_choice`, `twin_spell`, `shuffle_named` | 奥秘和任务、末影龙亡语、双生法术、凋零播种 |
| action.type | `transform_minion`, `freeze_neighbors`, `draw_on_kill`, `damage_drawn_cost`, `borrow_minion`, `shadowflame` | 变形术、冰锥术、碎冰打击、神圣愤怒、暗影狂乱、暗影烈焰 |
| condition.type | `chosen_frozen`, `card_corrupted` | 冰枪术、寒冰触碰、腐蚀术 |
| target | `all_characters`, `all_friendly_characters` | 地狱烈焰、神圣赞美诗 |
| target.filter | `friendly_beast`, `friendly_demon`, `frozen_minion`, `weak_enemy_minion` | 双重兽性、牺牲契约、急速冷冻、暗影狂乱 |
| keywords | `windfury`, `corrupt`, `secret`, `quest`, `questline`, `sidequest`, `twinspell`, `cast_when_drawn` | 两份大全的关键词注释 |
| classes | `shaman` | 风暴元素的职业为萨满 |

## 随从设计 V2、法术设计 V2 与英雄设计文档

| 字段 | 扩展值 | 对应卡牌与语义 |
|---|---|---|
| action.type | `feitong_wisdom`, `shadow_hero_power` | 绯瞳的伤害及生命取值、暗影形态的技能替换 |
| action.type | `attack_from_health`, `damage_by_health`, `copy_enemy_deck` | 心灵之火、圣光炸弹的数值处理，以及思维窃取的牌库镜像 |
| action.type | `return_minions`, `silence_minions`, `control_minion` | 消失、心灵尖啸、群体驱散、精神控制等效果 |
| action.type | `increase_coin_cap`, `blade_flurry`, `summon_random_tribe` | 野性成长、剑刃乱舞、虚空召唤者等牌的资源及召唤效果 |
| action.type | `fill_with_hakimi` | 王秀丽的战吼先填满己方空位，再结算新召唤哈基米的攻击 |
| action.type | `minion_tactic` | 本轮随从改版的复合条件。处理器复用现有伤害、治疗、发现、召唤与抉择，规则见 `scripts/resolution/minion_tactics.gd` |
| action.type | `healing_to_damage_capped`、`beast_rush_aura`、`attack_hero_armor_strip` | 奥金尼转伤额度、苔原犀牛的突袭光环、战鹰攻击英雄前移除护甲 |
| action.type | `no_solo_hero_attack`、`minion_only_first_attack` | 猎豹与奥蕾莉亚的攻击目标限制 |
| trigger | `friendly_choice_played`、`after_minion_combat`、`before_reborn` | 出牌抉择、随从交战和首次复生前的事件 |
| action field | `borrow_minion.turns` | 临时控制的持续时间，按控制者的后续回合计数。缺省时于本回合结束归还 |
| action.type | `healing_to_damage`, `adjacent_attack_aura`, `beast_charge_aura` | 奥金尼灵魂祭司、恐狼前锋、苔原犀牛的持续效果 |
| trigger | `friendly_healed`, `self_damaged`, `friendly_beast_died`, `friendly_spell_cast`, `own_turn_ended` | 北郡牧师、苦痛侍僧、食腐土狼、无羁元素等随从的触发时机 |
| target | `chosen_hero`, `all_other_minions`, `all_other_characters`, `all_other_friendly_minions`, `random_enemy_minion` | 指定英雄、排除来源随从，以及随机选取敌方随从 |
| target.filter | `healthy_minion`, `wounded_minion`、攻击力下限 | 背刺、斩杀与暗言术：灭的目标要求 |
| choose_one.target_after_choice | `true` | 愤怒、横扫、星辰坠落先选择分支，再按分支选择目标 |
| keywords | `counterspell` | 法力干扰的反制 |
| keywords | `random_minion_attack` | 哈基米在己方回合开始时自动攻击一个随机随从，候选包括友方随从 |
| classes | `ranger` | 奥蕾莉亚·风行者等随从的职业为游侠 |

## 不注册的内容

- 无设计文档程序文本依据的动作、触发器、条件和持续时间。
- 通过新增 `custom_script` 绕过通用解释器的卡牌；本阶段仍只允许薛定谔的猫和均衡之剪。
- 为让数据通过校验而临时加入的占位枚举。
