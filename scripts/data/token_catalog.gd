class_name YXTokenCatalog
extends RefCounted
## 衍生随从内嵌定义与卡库交叉校验。
## 全场魂种随召唤次数成长。

const TOKEN_DEFS = [
	{
		"id": "tok_hunzhong", "name": "魂种", "tribe": "undead", "cost": 0,
		"attack": 1, "health": 1, "collectible": false,
		"growth_rule": {
			"type": "global_summon_count", "formula": "第N次召唤的新魂种为N/N；场上已有魂种各获得+1/+1",
			"applies_to": "all_soul_seeds", "retroactive": true,
		},
	},
	{"id": "tok_lang", "name": "狼", "tribe": "beast", "cost": 0, "attack": 1, "health": 1, "collectible": false},
	{"id": "tok_xiaogui", "name": "小鬼", "tribe": "demon", "cost": 0, "attack": 1, "health": 1, "collectible": false},
	{"id": "tok_xiong_taunt", "name": "熊", "tribe": "beast", "cost": 0, "attack": 1, "health": 2, "keywords": ["taunt"], "collectible": false},
	{"id": "tok_bao_chongfeng", "name": "豹", "tribe": "beast", "cost": 0, "attack": 2, "health": 1, "keywords": ["charge"], "collectible": false},
	{"id": "tok_huli", "name": "狐狸", "tribe": "beast", "cost": 0, "attack": 2, "health": 2, "collectible": false},
	{"id": "tok_baima", "name": "白马", "tribe": "beast", "cost": 0, "attack": 4, "health": 4, "collectible": false},
	{"id": "tok_lang_4_4_chongfeng", "name": "狼（冲锋）", "tribe": "beast", "cost": 0, "attack": 4, "health": 4, "keywords": ["charge"], "collectible": false},
	{"id": "tok_lang_3_2_tuxi", "name": "狼（突袭）", "tribe": "beast", "cost": 0, "attack": 3, "health": 2, "keywords": ["rush"], "collectible": false},
	{"id": "tok_lang_2_2", "name": "狼（2/2）", "tribe": "beast", "cost": 0, "attack": 2, "health": 2, "collectible": false},
	{"id": "tok_julang_6_6", "name": "巨狼", "tribe": "beast", "cost": 0, "attack": 6, "health": 6, "collectible": false},
	{"id": "tok_emo_5_5", "name": "恶魔", "tribe": "demon", "cost": 0, "attack": 5, "health": 5, "collectible": false},
	{"id": "tok_emo_3_3", "name": "恶魔（3/3）", "tribe": "demon", "cost": 0, "attack": 3, "health": 3, "collectible": false},
	{"id": "tok_mianyang", "name": "绵羊", "tribe": "beast", "cost": 0, "attack": 1, "health": 1, "collectible": false},
	{"id": "tok_huoyan_yuansu", "name": "火焰元素", "tribe": "elemental", "cost": 0, "attack": 5, "health": 5, "collectible": false},
	{"id": "tok_shouqun_xiong", "name": "守护熊", "tribe": "beast", "cost": 0, "attack": 2, "health": 3, "collectible": false, "keywords": ["taunt"]},
	{"id": "tok_defias_bandit", "name": "迪菲亚强盗", "tribe": "human", "attack": 2, "health": 1, "cost": 0, "collectible": false},
	{"id": "tok_hyena", "name": "土狼", "tribe": "beast", "attack": 2, "health": 2, "cost": 0, "collectible": false},
	{"id": "tok_treant", "name": "树人", "tribe": "elemental", "attack": 2, "health": 2, "cost": 0, "collectible": false},
	{"id": "tok_treant_charge", "name": "冲锋树人", "tribe": "elemental", "attack": 2, "health": 2, "keywords": ["charge"], "cost": 0, "collectible": false},
	{"id": "tok_hakimi_1", "name": "哈基米", "text": "召唤后或己方回合开始时，自动随机攻击一名其他随从，不分敌我。", "tribe": "beast", "cost": 0, "attack": 1, "health": 1, "collectible": false, "keywords": ["random_minion_attack"]},
	{"id": "tok_hakimi_2", "name": "哈基米", "text": "召唤后或己方回合开始时，自动随机攻击一名其他随从，不分敌我。", "tribe": "beast", "cost": 0, "attack": 2, "health": 2, "collectible": false, "keywords": ["random_minion_attack"]},
	{"id": "tok_hakimi_3", "name": "哈基米", "text": "召唤后或己方回合开始时，自动随机攻击一名其他随从，不分敌我。", "tribe": "beast", "cost": 0, "attack": 3, "health": 3, "collectible": false, "keywords": ["random_minion_attack"]},
	{"id": "tok_rework_demon_2", "name": "恶魔", "tribe": "demon", "attack": 2, "health": 2, "cost": 0, "collectible": false},
]
