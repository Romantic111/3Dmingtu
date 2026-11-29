class_name YXSystemCards
extends RefCounted
## 系统牌不进入卡库和构筑池。“哈气”为后手补偿，0费获得1枚可溢出的临时杀币。

const HAQI = {
	"id": "sys_haqi",
	"name": "哈气",
	"text": "本回合获得 1 枚可超过上限的临时杀币。",
	"rarity": "basic",
	"classes": ["neutral"],
	"school": "arcane",
	"cost": 0,
	"collectible": false,
	"effects": [
		{
			"trigger": "on_play",
			"actions": [
				{
					"type": "gain_coin",
					"kind": "temp",
					"value": 1,
					"cap_rule": "allow_overflow",
				},
			],
		},
	],
}
