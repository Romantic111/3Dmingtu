extends RefCounted

const Assert = preload("res://tests/assert.gd")
const DECK_FILLER := "min_youlang"

var db: YXCardDatabase


func run() -> int:
	var a = Assert.new()
	db = YXCardDatabase.load_from_path("res://data/card_library_v0.1.2.json")
	a.check(db.valid, "V2卡库有效")
	if not db.valid:
		return a.finish()
	_priest(a)
	_targeted_choices(a)
	_mana_and_combo(a)
	_minion_abilities(a)
	_zone_and_spell_passives(a)
	_test_wangxiuli(a)
	_test_sylvan_ranger(a)
	_test_balance_changes(a)
	_test_reviewed_minion_limits(a)
	return a.finish()


func _game(hero: String = "hero_feitong", additional: Array = []) -> YXMatchController:
	var controller := YXMatchController.new(db)
	var deck: Array = []
	deck.resize(25)
	deck.fill(DECK_FILLER)
	controller.start_match([hero, "hero_huangquan"], [deck + additional, deck], 129, 0, false)
	return controller


func _add(m: YXMatchController, id: String, owner: int = 0) -> YXCardInstance:
	var card := m.state.make_card(db.get_card(id), owner, "hand")
	m.state.players[owner].hand.append(card)
	return card


func _play(m: YXMatchController, id: String, target: Variant = null, slot: int = 0) -> Dictionary:
	var player := m.state.current_player()
	player.current_coins = 12
	var card := _add(m, id, player.player_index)
	var descriptor: Dictionary = {}
	if target is YXMinionState:
		descriptor = {"type": "minion", "instance_id": target.instance_id}
	elif target is YXPlayerState:
		descriptor = {"type": "hero", "player": target.player_index}
	var result := m.issue_command({"type": "play_card", "instance_id": card.instance_id, "slot": slot, "chosen": descriptor})
	if not result.get("ok", false):
		print(id, " ", result)
	return result


func _board(m: YXMatchController, id: String, owner: int, slot: int) -> YXMinionState:
	var card := m.state.make_card(db.get_card(id), owner, "battlefield")
	var minion := YXMinionState.create(card.card_def, owner, slot, card.instance_id)
	minion.card_instance = card
	m.state.players[owner].battlefield[slot] = minion
	m.dispatcher.register_entity_effects(minion)
	return minion


func _turn(m: YXMatchController) -> void:
	m.issue_command({"type": "end_turn"})
	m.issue_command({"type": "acknowledge_handoff"})


func _priest(a) -> void:
	for def in db.cards.values():
		if def.card_type == "spell" and def.school == "holy":
			a.equal(def.classes, ["priest"], def.name + "转为牧师")
	var mixed := _game("hero_feitong", ["spl_v2_inner_fire", "spl_shengguang_shanxian"])
	a.check(not mixed.started and mixed.last_error.contains("神圣"), "对局入口拒绝暗影和神圣混带")
	var ordinary := _game("hero_feitong", ["spl_shengguang_shanxian"])
	a.check(not ordinary.state.players[0].shadow_priest, "神圣牧师使用普通形态")
	var m := _game("hero_feitong", ["spl_v2_inner_fire", "spl_v2_mana_disruption"])
	a.check(m.state.players[0].shadow_priest, "牧师带一张暗影法术触发暗牧")
	a.equal(m.get_active_view()["players"][0]["hero_portrait_id"], "hero_feitong_shadow", "暗牧对局切换立绘")
	a.equal(m.get_hero_power_targeting(0)["targets"].size(), 2, "绯瞳技能仅能指定双方英雄")
	m.state.players[1].health = 3
	m.state.players[1].armor = 1
	var command := {"type": "hero_power", "chosen": {"type": "hero", "player": 1}}
	a.check(m.issue_command(command).ok and m.state.game_over and m.state.winner_index == 0, "先扣护甲，致死直接判负")
	m = _game()
	m.state.players[1].health = 4
	m.state.players[1].armor = 3
	a.check(m.issue_command(command).ok and not m.state.game_over and m.state.players[1].health == 2, "绯瞳技能正常扣护甲，对存活目标取绝对值")
	m = _game()
	_play(m, "spl_v2_shadowform")
	a.check(m.get_active_view()["players"][0]["hero_skill"]["name"] == "暗影之力", "暗影形态正确替换技能")
	a.check(m.issue_command(command).ok and m.state.players[1].health == 28, "暗影形态技能只造成2点伤害")


func _targeted_choices(a) -> void:
	var m := _game("hero_zhukuli")
	a.check(_play(m, "spl_v2_swipe").ok, "横扫在空场可打出")
	a.check(not m.get_active_view()["pending_interaction"]["options"][0]["available"], "空场仅禁用横扫单体分支")
	m.issue_command({"type": "choice_pick", "index": 1})
	var enemy := _board(m, "min_v2_bone_drake", 1, 0)
	a.check(_play(m, "spl_v2_swipe").ok and m.issue_command({"type": "choice_pick", "index": 0}).ok, "横扫先选分支后选目标")
	a.check(m.get_active_view()["pending_interaction"]["public"] and enemy.health == 6, "选择目标前不提前结算")
	m.issue_command({"type": "choice_pick", "index": 0})
	a.equal(enemy.health, 2, "横扫对选中的随从造成4点伤害")
	_play(m, "spl_v2_starfall")
	m.issue_command({"type": "choice_pick", "index": 0})
	a.equal(m.state.players[0].battlefield.filter(func(x): return x is YXMinionState and x.card_def.id == "tok_treant").size(), 2, "星辰坠落可选择召唤树人")


func _mana_and_combo(a) -> void:
	var m := _game("hero_hulatang")
	a.check(_play(m, "spl_v2_preparation").ok, "伺机待发可施放")
	var evis := _add(m, "spl_v2_eviscerate")
	a.equal(_hand_cost(m, evis.instance_id), 0, "伺机待发减免本回合下一张法术")
	var result := m.issue_command({"type": "play_card", "instance_id": evis.instance_id, "chosen": {"type": "hero", "player": 1}})
	a.check(result.ok and m.state.players[1].health == 26, "刺骨检查本回合此前出牌")
	var later := _add(m, "spl_v2_eviscerate")
	a.equal(_hand_cost(m, later.instance_id), 2, "减费消耗后费用恢复")
	_play(m, "spl_v2_preparation")
	_turn(m)
	_turn(m)
	a.equal(_hand_cost(m, later.instance_id), 2, "伺机待发未消耗时在回合结束后失效")
	m = _game("hero_zhukuli")
	a.check(_play(m, "spl_v2_overgrowth").ok and m.state.players[0].coin_cap == 5, "过度生长提高杀币上限")
	_turn(m)
	_turn(m)
	a.check(m.state.players[0].coin_cap == 6 and m.state.players[0].current_coins == 6, "上限成长跨回合保留")


func _minion_abilities(a) -> void:
	var m := _game()
	var attack_target := _board(m, "min_v2_azure_drake", 0, 1)
	var dire_wolf := _board(m, "min_v2_dire_wolf", 0, 0)
	a.equal(m.state.minion_attack(attack_target), 5, "恐狼为相邻随从提供攻击")
	_play(m, "spl_v2_inner_fire", attack_target)
	m.state.players[0].battlefield[0] = null
	a.equal(m.state.minion_attack(attack_target), 4, "心灵之火设置当前攻击为生命，邻接光环独立移除")
	var acolyte := _board(m, "min_v2_acolyte_of_pain", 1, 0)
	var enemy_hand := m.state.players[1].hand.size()
	_play(m, "spl_shengguang_shanxian", m.state.players[0])
	_play(m, "spl_v2_backstab", acolyte)
	a.equal(m.state.players[1].hand.size(), enemy_hand + 1, "苦痛侍僧受伤抽牌")
	a.check(acolyte.is_dead(), "碧蓝幼龙为背刺增加法术伤害")
	var tide := _add(m, "min_v2_tide_priest")
	m.state.players[0].health = 12
	m.state.players[0].current_coins = 12
	m.issue_command({"type": "play_card", "instance_id": tide.instance_id, "slot": 0})
	a.equal(m.state.players[0].health, 15, "未腐蚀海潮祭司回复3点")
	var next_tide := _add(m, "min_v2_tide_priest")
	_play(m, "min_v2_senjin_guard", null, 2)
	m.state.players[0].current_coins = 12
	m.issue_command({"type": "play_card", "instance_id": next_tide.instance_id, "slot": 3})
	a.check(next_tide.corrupted and m.state.players[0].health == 21, "海潮祭司腐蚀后战吼回复6点")
	var priest := _board(m, "min_v2_auchenai", 0, 4)
	m.state.players[0].armor = 0
	var before := m.state.players[0].health
	_play(m, "spl_shengguang_shanxian", m.state.players[0])
	a.equal(m.state.players[0].health, before - 2, "奥金尼转化恢复为等量伤害")
	_board(m, "min_v2_auchenai", 0, 5)
	_play(m, "spl_shengguang_shanxian", m.state.players[0])
	a.equal(m.state.players[0].health, before - 4, "第二次恢复仍转化为伤害")
	_play(m, "spl_shengguang_shanxian", m.state.players[0])
	a.equal(m.state.players[0].health, before - 2, "多只奥金尼共享两次治疗转化额度")
	a.check(dire_wolf.card_def.id != priest.card_def.id, "不同随从保留独立实例")


func _zone_and_spell_passives(a) -> void:
	var m := _game()
	var enemy := _board(m, "min_v2_sylvanas", 1, 0)
	var cast_minion := _board(m, "min_v2_unbound_elemental", 0, 5)
	var original_card := enemy.card_instance
	_play(m, "spl_v2_mass_dispel")
	a.check(enemy.silenced and enemy.keywords.is_empty(), "群体驱散移除目标的效果")
	a.equal(cast_minion.attack, 3, "无羁元素响应法术施放")
	_play(m, "spl_v2_mind_control", enemy)
	a.check(enemy.owner_index == 0 and original_card.owner_index == 1, "精神控制改变控制者，保留原拥有者")
	_play(m, "spl_v2_psychic_scream")
	a.check(m.state.players[1].deck.has(original_card) and not m.state.players[0].deck.has(original_card), "心灵尖啸洗回原拥有者牌库")
	var own_hand := m.state.players[0].hand.size()
	var enemy_deck := m.state.players[1].deck.size()
	_play(m, "spl_v2_thoughtsteal")
	a.check(m.state.players[0].hand.size() == own_hand + 2 and m.state.players[1].deck.size() == enemy_deck, "思维窃取生成镜像，不移走对手牌库卡")


func _test_wangxiuli(a) -> void:
	var m := _game()
	var star := db.get_card("min_wangxiuli")
	a.check(star.cost == 8 and star.attack == 1 and star.health == 8 and star.tribe == "human" and star.rarity == "legendary", "王秀丽是8费1/8传说人类")
	for slot in range(1, 9):
		_board(m, "min_v2_fel_reaver", 0, slot)
	a.check(_play(m, star.id).ok, "从手牌打出王秀丽")
	var summons := m.get_log_entries().filter(func(e): return e.event == "minion_summoned" and str(e.data.get("card_id", "")).begins_with("tok_hakimi_"))
	a.check(summons.size() == 1 and summons[0].data.slot == 9, "哈基米只填补王秀丽入场后的空位")
	var attacks := m.get_log_entries().filter(func(e): return e.event == "attack_declared")
	a.check(attacks.size() == 1 and int(attacks[0].targets[0]) == 0 and int(attacks[0].targets[1]) == 0 and attacks[0].data.target_type == "minion", "没有敌方随从时立即攻击友方随从")
	m = _game()
	a.check(_play(m, star.id).ok, "空场可打出王秀丽")
	summons = m.get_log_entries().filter(func(e): return e.event == "minion_summoned" and str(e.data.get("card_id", "")).begins_with("tok_hakimi_"))
	a.equal(summons.size(), 9, "战吼先填满其余九格再攻击")
	a.check(summons.all(func(e): return int(e.data.attack) in [1, 2, 3] and e.data.attack == e.data.health), "哈基米只使用1/1、2/2、3/3三档")
	m = _game()
	var cat := _board(m, "tok_hakimi_1", 0, 0)
	var prey := _board(m, "min_v2_fel_reaver", 1, 0)
	a.check(m.get_legal_targets(cat.instance_id).is_empty(), "哈基米禁止手动选择攻击目标")
	_turn(m)
	_turn(m)
	a.equal(prey.health, 7, "下个己方回合开始，哈基米自动与敌方随从交战")
	a.check(not m.state.players[0].battlefield.has(cat) and m.state.players[1].health == 30 and m.machine.queue.errors.is_empty(), "正常反击及死亡且不攻击英雄")


func _test_sylvan_ranger(a) -> void:
	var m := _game("hero_sylvan_ranger")
	var beast := _board(m, "min_v2_dire_wolf", 1, 0)
	var human := _board(m, "min_v2_senjin_guard", 1, 1)
	var own := _board(m, "min_v2_dire_wolf", 0, 1)
	var targeting := m.get_hero_power_targeting(0)
	a.check(targeting.required and targeting.targets.size() == 1 and targeting.targets[0].instance_id == beast.instance_id, "动物交谈只能选择敌方野兽")
	var command := {"type": "hero_power", "chosen": {"type": "minion", "instance_id": human.instance_id}}
	a.check(not m.issue_command(command).ok and m.state.players[0].available_coins() == 3, "非法目标不消耗杀币")
	command.chosen.instance_id = beast.instance_id
	a.check(m.issue_command(command).ok and beast.owner_index == 0 and beast.summoning_sick and beast.card_instance.owner_index == 1, "动物交谈花2费暂时控制，原持有者不变")
	a.equal(m.state.players[0].available_coins(), 1, "动物交谈消耗2枚杀币")
	for _round in 5:
		_turn(m)
		_turn(m)
		a.check(beast.owner_index == 0, "五个后续己方回合结束前保持控制")
	_turn(m)
	a.check(beast.owner_index == 1 and beast.borrowed_slot == -1 and m.state.players[1].battlefield.has(beast), "第五个后续己方回合结束归还野兽")
	a.check(m.state.players[0].battlefield.has(own), "归还未影响己方野兽")


func _test_balance_changes(a) -> void:
	a.equal(db.get_card("spl_lieyan_shilian").cost, 2, "烈焰试炼为2费")
	a.equal(db.get_hero("hero_feitong").skill.effects[0].actions[0].value, 5, "绯瞳技能依然造成5点伤害")
	var m := _game()
	a.check(_play(m, "min_aoxilisitiankonglong").ok, "天空龙入场")
	var dragon: YXMinionState = m.state.players[0].battlefield[0]
	a.equal(dragon.attack, 17, "满血天空龙的生命攻击加成最多+10")
	m.state.players[0].health = 4
	m._refresh_dynamic_minions()
	a.equal(dragon.attack, 11, "英雄生命低于10时按实际血量计算")


func _test_reviewed_minion_limits(a) -> void:
	var m := _game("hero_leien")
	_board(m, "min_xuedingledemaomao", 0, 0)
	_board(m, "min_xuedingledemaomao", 0, 1)
	_play(m, "min_shuangmianyouxia", null, 2)
	var hand_before := m.state.players[0].hand.size()
	m.issue_command({"type":"choice_pick", "index":0})
	a.equal(m.state.players[0].hand.size(), hand_before + 1, "两只猫共享一次生成剩余分支")
	var fragment: YXCardInstance = m.state.players[0].hand.back()
	a.check(fragment.choice_fragment and not fragment.card_def.keywords.has("choose_one"), "剩余分支镜像带防循环标记")
	_play(m, "min_shuangmianyouxia", null, 3)
	hand_before = m.state.players[0].hand.size()
	m.issue_command({"type":"choice_pick", "index":1})
	a.equal(m.state.players[0].hand.size(), hand_before, "第二次抉择不再次生成镜像")
	var rider: YXMinionState = m.state.players[0].battlefield[2]
	_turn(m)
	a.check(rider.attack == 2 and not rider.has_keyword("rush"), "双面游侠回合结束移除临时攻击和突袭")

	m = _game("hero_leikesa")
	_board(m, "min_v2_tundra_rhino", 0, 0)
	_play(m, "min_youlang", null, 1)
	_play(m, "min_youlang", null, 2)
	var first: YXMinionState = m.state.players[0].battlefield[1]
	var second: YXMinionState = m.state.players[0].battlefield[2]
	a.check(m.state.minion_has_charge(first) and not m.state.minion_has_charge(second), "犀牛本回合只给第一只手打野兽冲锋")
	a.check(m.state.minion_has_rush(first) and m.state.minion_has_rush(second), "犀牛其他友方野兽都有突袭")
	_turn(m)
	a.check(not m.state.minion_has_charge(first), "犀牛临时冲锋于当回合结束移除")

	m = _game()
	var body := _board(m, "min_v2_senjin_guard", 0, 0)
	var corpse := _board(m, "min_v2_soul_golem", 0, 1)
	var enemy := _board(m, "min_v2_senjin_guard", 1, 0)
	_play(m, "spl_v2_shadow_word_death", enemy)
	corpse.health = 0
	m.deaths.register_death(corpse)
	m.deaths.process_deaths()
	a.check(corpse.reborn_used and body.health == 8, "灵魂魔像首次死亡强化友军后复生")
	corpse.health = 0
	m.deaths.register_death(corpse)
	m.deaths.process_deaths()
	a.equal(body.health, 8, "灵魂魔像不会在第二次死亡重复强化")


func _hand_cost(m: YXMatchController, instance_id: int) -> int:
	for card in m.get_active_view()["players"][0]["hand_cards"]:
		if card["instance_id"] == instance_id:
			return int(card["cost"])
	return -1
