class_name YXTokenAliases
extends RefCounted
## 卡库动作引用到内嵌 token ID 的唯一别名表，不修改卡库 JSON。

const ALIASES = {
	"hunzhong": "tok_hunzhong",
	"wolf": "tok_lang",
	"imp": "tok_xiaogui",
	"bear_taunt": "tok_xiong_taunt",
	"panther_charge": "tok_bao_chongfeng",
	"fox": "tok_huli",
	"horse": "tok_baima",
	"wolf_4_4_charge": "tok_lang_4_4_chongfeng",
	"wolf_3_2_rush": "tok_lang_3_2_tuxi",
	"wolf_2_2": "tok_lang_2_2",
	"giant_wolf_6_6": "tok_julang_6_6",
	"demon_5_5": "tok_emo_5_5",
	"demon_3_3": "tok_emo_3_3",
}
const RANDOM_POOLS = ["random_beast"]

static func resolve(reference: String) -> String:
	return ALIASES.get(reference, reference)

static func is_random_pool(reference: String) -> bool:
	return RANDOM_POOLS.has(reference)
