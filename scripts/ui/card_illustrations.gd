extends RefCounted
## 卡牌 ID 与 4×4 插画图集的对应顺序，每行自左向右。

const ATLAS_PATH := "res://assets/cards/illustrations/cards-%02d.png"
const GRID_SIZE := 4
const STANDALONE_ART := {
	"min_yandi": "res://assets/cards/illustrations/min_yandi.png",
	"min_haizhigenamei": "res://assets/cards/illustrations/min_haizhigenamei.png",
	"min_wangxiuli": "res://assets/cards/illustrations/min_wangxiuli.png",
	"tok_hakimi_1": "res://assets/cards/illustrations/tok_hakimi.png",
	"tok_hakimi_2": "res://assets/cards/illustrations/tok_hakimi.png",
	"tok_hakimi_3": "res://assets/cards/illustrations/tok_hakimi.png",
}
const CARDS_BY_ATLAS := [
	[
		"min_kuangrexintu", "min_shizhezhe", "min_yinhundeng", "min_huolingxuetu",
		"min_huangyeyoulang", "min_shenyuanxiaogui", "min_youlang", "min_huoyanjingling",
		"min_xuejisi", "min_wangyuxinshi", "min_yanghunren", "min_yanxinshicong",
		"min_xuedingledemaomao", "min_shuangmianyouxia", "min_xuenukuangbaozhe", "min_liebao",
	],
	[
		"min_lieyanfashi", "min_yanlongshou", "min_fengyinlong", "min_yinlonganyu",
		"min_xingqishicong", "min_lueduozhe", "min_hunzhongpeiyuzhe", "min_haizhigenamei",
		"min_baoyanshushi", "min_shouqunlingxiu", "min_linghunlueduozhe", "min_zhanying",
		"min_huoyanwuzhe", "min_longjian", "min_baoyanlong", "min_shengzheyanlong",
	],
	[
		"min_hamuleite", "min_jitanshouwei", "min_linghunshengzhai", "min_zhaohunshushi",
		"min_yanbaoxuetu", "min_shangjinfabuyuan", "min_huangyejisi", "min_shenyuanzhaohuanzhe",
		"min_juxiong", "min_yanbaoshizhe", "min_yesha", "min_sandaihuolongwang",
		"min_dajisi", "min_huangquanyinlushou", "min_hundengshouwangzhe", "min_junhengzhusait",
	],
	[
		"min_fentianzhe", "min_baishouzhuwang", "min_xueqiemo", "min_baolongwang",
		"min_huoyanlingzhu", "min_chaojilie_kongzuo", "min_baolongshen", "min_juhundajisi",
		"min_yandidiangshi", "min_huangyezhu", "min_shenyuanlingzhu", "min_shouwang",
		"min_yandi", "min_hunzhongzhu", "min_zhandoubaolongshou", "min_guangzhidihuangzhanlong",
	],
	[
		"min_shengzhu", "min_moyinglong", "min_aoxilisitiankonglong", "min_siwangzhiyi",
		"tok_hunzhong", "tok_lang", "tok_xiaogui", "tok_xiong_taunt",
		"tok_bao_chongfeng", "tok_huli", "tok_baima", "tok_lang_4_4_chongfeng",
		"tok_lang_3_2_tuxi", "tok_lang_2_2", "tok_julang_6_6", "tok_emo_5_5",
	],
	[
		"tok_emo_3_3", "spl_hunhuo_dianran", "spl_huoxing", "spl_shaoshi_xiuxi",
		"spl_liangbai_jushang", "spl_yexing_huhuan", "spl_shenyuanzhihuo", "spl_kuaisu_sheji",
		"spl_huohua", "spl_yinhun_zhou", "spl_lieyan_kuosan", "spl_kuisi",
		"spl_lunhui_yehuo", "spl_shouxing_jifa", "spl_xueqi", "spl_duochong_sheji",
	],
	[
		"spl_huoyan_chongji", "spl_diyu_gonglu", "spl_hunzhong_baofa", "spl_yanbao_liexi",
		"spl_beige", "spl_huangye_paoxiao", "spl_linghun_ranshao", "spl_miaozhun_sheji",
		"spl_lieyan_fengbao", "spl_juhun_shu", "spl_julangdeenci", "spl_baishou_benteng",
		"spl_shenyuan_baofa", "spl_shalu_mingling", "spl_yanbao", "spl_jiujing_kaoyan",
	],
	[
		"spl_shouhun_juexing", "spl_emmo_qiyue", "spl_kuangye_nuhuo", "spl_huoyan_zhiyu",
		"spl_huangye_zhinu", "spl_shenyuan_jianglin", "spl_shouqun_zhinu", "spl_mori_lieyan",
		"spl_tiesi_yisheng",
	],
	[
		"min_siwangzhiyi", "min_aoxilisitiankonglong", "min_moyinglong", "min_yesha",
		"min_zhandoubaolongshou", "min_shengzhu", "min_hamuleite", "min_chaojilie_kongzuo",
		"min_baolongshen", "min_guangzhidihuangzhanlong", "min_yanlongshou", "min_longjian",
		"min_fengyinlong", "min_yinlonganyu", "min_baoyanlong", "min_shengzheyanlong",
	],
	[
		"spl_aoshu_chongji", "spl_aoshu_feidan", "spl_huanxing", "spl_mobao_shu",
		"spl_yuangu_mituan", "spl_buwending_chuansongmen", "spl_aoshu_qianghua", "spl_zhoushu_hongliu",
		"spl_aoshu_zhihui", "spl_jingxiang_shiti", "spl_fashu_gongming", "spl_fashu_fanzhi",
		"spl_bianxing_shu", "spl_fali_suxing", "spl_dafashi_kuizeng", "spl_shuangchong_huohua",
	],
	[
		"spl_huoqiu_shu", "spl_diyu_lieyan", "spl_huoyanzhidi_chuansongmen", "spl_bingqiang_shu",
		"spl_hanbing_chupeng", "spl_hanbing_jian", "spl_shuangzhi_xinxing", "spl_bingshuang_xianjing",
		"spl_hanbing_kelong", "spl_bingzhui_shu", "spl_hanbing_huti", "spl_jisu_lengdong",
		"spl_suibing_daji", "spl_bingchuan_bengta", "spl_jihan_tuxi", "spl_baofengxue",
	],
	[
		"spl_shengguang_shanxian", "spl_shensheng_chengji", "spl_zhenyanshu_dun", "spl_fusu",
		"spl_chanhui", "spl_shengguang_shu", "spl_guangming_zhici", "spl_xinling_zhenbao",
		"spl_zhiliao_daoyan", "spl_shensheng_zanmeishi", "spl_zhiliao_zhihuan", "spl_shensheng_zhihuo",
		"spl_shengguang_xinxing", "spl_shengshui", "spl_shensheng_fennu", "spl_hanbing_pingzhang",
	],
	[
		"spl_shouqun_shouhu", "spl_shuangchong_shouxing", "spl_huangye_shoulie", "spl_diaoling_bozhong",
		"spl_siwang_chanrao", "spl_fushi_shu", "spl_anying_jian", "spl_xiqu_shengming",
		"spl_anying_daji", "spl_chenmo_yiji", "spl_anying_kuangluan", "spl_shenyuan_zhimen",
		"spl_xisheng_qiyue", "spl_emo_zhihuo", "spl_anying_lieyan", "spl_linghun_hongxi",
	],
	[
		"spl_niuqu_xukong", "spl_shenyuan_zhaohuan", "spl_fushi_zhizhong", "spl_lieyan_shilian",
		"min_mengqin", "min_shenhai_lieshou", "min_chaoxi_zhuzai", "min_jumang",
		"min_fengbao_yuansu", "tok_mianyang", "tok_huoyan_yuansu", "tok_shouqun_xiong",
		"equip_siwangzhiyidietie", "equip_junhengzhijian", "sys_haqi", "min_sandaihuolongwang",
	],
	[
		"min_v2_twilight_drake", "min_v2_azure_drake", "min_v2_hungry_dragon", "min_v2_northshire_cleric",
		"min_v2_argent_squire", "min_v2_defias_leader", "min_v2_bloodmage_thalnos", "min_v2_si7_agent",
		"min_v2_acolyte_of_pain", "min_v2_senjin_guard", "min_v2_alleria", "min_v2_grave_crawler",
		"min_v2_shambling_ghoul", "min_v2_auchenai", "min_v2_tomb_robber", "min_v2_dark_cultist",
	],
	[
		"min_v2_banshee", "min_v2_voidcaller", "min_v2_abomination", "min_v2_bone_drake",
		"min_v2_sylvanas", "min_v2_ambush_lizard", "min_v2_dire_wolf", "min_v2_scavenging_hyena",
		"min_v2_iron_tusk", "min_v2_wolf_rider", "min_v2_shadow_panther", "min_v2_moon_owl",
		"min_v2_stormhoof", "min_v2_houndmaster", "min_v2_tundra_rhino", "min_v2_savannah_lion",
	],
	[
		"min_v2_thorn_bear", "min_v2_ripple_elemental", "min_v2_slag_elemental", "min_v2_unbound_elemental",
		"min_v2_ash_elemental", "min_v2_glacier_elemental", "min_v2_arcane_soul", "min_v2_breeze_elemental",
		"min_v2_water_elemental", "min_v2_thunder_elemental", "min_v2_magma_rager", "min_v2_baron_geddon",
		"min_v2_glacier_colossus", "min_v2_flame_imp", "min_v2_demon_seed", "min_v2_succubus",
	],
	[
		"min_v2_voidwalker", "min_v2_fel_imp", "min_v2_shadow_imp", "min_v2_doomguard",
		"min_v2_soul_golem", "min_v2_dread_infernal", "min_v2_fel_reaver", "min_v2_destroyer_demon",
		"min_v2_chaos_lord", "min_v2_slitherspear", "min_v2_scout_naga", "min_v2_coil_guard",
		"min_v2_tide_priest", "min_v2_coral_behemoth", "min_v2_serpent_gorgon", "min_v2_sea_singer",
	],
	[
		"min_v2_waterspeaker", "min_v2_darkscale_assassin", "min_v2_deep_diviner", "min_v2_illusion_spy",
		"min_v2_naga_siren", "min_v2_sea_witch", "min_v2_coil_warlord", "min_v2_tide_empress",
		"spl_v2_inner_fire", "spl_v2_thoughtsteal", "spl_v2_shadow_word_pain", "spl_v2_shadow_word_death",
		"spl_v2_shadowform", "spl_v2_mental_barrier", "spl_v2_psychic_scream", "spl_v2_mass_dispel",
	],
	[
		"spl_v2_lightbomb", "spl_v2_mind_control", "spl_v2_innervate", "spl_v2_wild_growth",
		"spl_v2_wrath", "spl_v2_mark_of_the_wild", "spl_v2_swipe", "spl_v2_greedy_gardener",
		"spl_v2_jungle_growth", "spl_v2_overgrowth", "spl_v2_savage_roar", "spl_v2_starfall",
		"spl_v2_nourish", "spl_v2_force_of_nature", "spl_v2_backstab", "spl_v2_preparation",
	],
	[
		"spl_v2_twin_darts", "spl_v2_shadowstep", "spl_v2_eviscerate", "spl_v2_sap",
		"spl_v2_venom_sac", "spl_v2_poison_strike", "spl_v2_fan_of_knives", "spl_v2_toxic_touch",
		"spl_v2_black_powder", "spl_v2_blade_flurry", "spl_v2_barrage", "spl_v2_assassinate",
		"spl_v2_vanish", "spl_v2_sprint", "spl_v2_mana_disruption", "tok_defias_bandit",
	],
	[
		"tok_hyena", "tok_treant", "tok_treant_charge",
	],
	[
		"min_v2_twilight_drake", "min_v2_azure_drake", "min_v2_northshire_cleric", "min_v2_argent_squire",
		"min_v2_defias_leader", "min_v2_bloodmage_thalnos", "min_v2_si7_agent", "min_v2_acolyte_of_pain",
		"min_v2_senjin_guard", "min_v2_shambling_ghoul", "min_v2_auchenai", "min_v2_dark_cultist",
		"min_v2_voidcaller", "min_v2_abomination", "min_v2_sylvanas", "min_v2_alleria",
	],
	[
		"min_v2_dire_wolf", "min_v2_scavenging_hyena", "min_v2_wolf_rider", "min_v2_houndmaster",
		"min_v2_tundra_rhino", "min_v2_savannah_lion", "min_v2_unbound_elemental", "min_v2_water_elemental",
		"min_v2_magma_rager", "min_v2_baron_geddon", "min_v2_flame_imp", "min_v2_succubus",
		"min_v2_voidwalker", "min_v2_doomguard", "min_v2_dread_infernal", "min_v2_fel_reaver",
	],
	[
		"min_v2_destroyer_demon", "min_v2_naga_siren",
	],
]


static func portrait(card_id: String) -> AtlasTexture:
	if card_id.is_empty():
		return null
	if card_id == "tok_rework_demon_2":
		card_id = "tok_emo_3_3"
	var standalone_path: String = STANDALONE_ART.get(card_id, "")
	if not standalone_path.is_empty() and ResourceLoader.exists(standalone_path):
		var updated := load(standalone_path) as Texture2D
		if updated != null:
			var art := AtlasTexture.new()
			art.atlas = updated
			art.region = Rect2(Vector2.ZERO, updated.get_size())
			return art
	# 新图集优先，龙族旧图集共享的其他插画继续可用。
	for sheet_index in range(CARDS_BY_ATLAS.size() - 1, -1, -1):
		var cell_index: int = CARDS_BY_ATLAS[sheet_index].find(card_id)
		if cell_index < 0:
			continue
		var path := ATLAS_PATH % (sheet_index + 1)
		if not ResourceLoader.exists(path):
			continue
		var sheet := load(path) as Texture2D
		if sheet == null:
			continue
		var size := sheet.get_size() / float(GRID_SIZE)
		var cell := Vector2(cell_index % GRID_SIZE, floori(float(cell_index) / GRID_SIZE))
		var art := AtlasTexture.new()
		art.atlas = sheet
		art.region = Rect2(cell * size + Vector2(2, 2), size - Vector2(4, 4))
		art.filter_clip = true
		return art
	return null
