extends RefCounted

const Assert = preload("res://tests/assert.gd")
const DECK_CARD := "min_kuangrexintu"

var db: YXCardDatabase


func run() -> int:
	var a = Assert.new()
	db = YXCardDatabase.load_from_path("res://data/card_library_v0.1.2.json")
	a.check(db.valid, "大全卡库通过启动校验")
	if not db.valid:
		return a.finish()
	_test_schools(a)
	_test_spell_rules(a)
	_test_quests_and_draw(a)
	_test_control_and_death_choice(a)
	_test_combat_keywords(a)
	return a.finish()


func _match(quest: String = "") -> YXMatchController:
	var ids: Array = db.heroes.keys()
	var deck: Array = []
	deck.resize(26)
	deck.fill(DECK_CARD)
	if not quest.is_empty():
		deck.append(quest)
	var match_controller := YXMatchController.new(db)
	match_controller.start_match(ids.slice(0, 2), [deck, deck], 6120, 0, false)
	return match_controller


func _play(m: YXMatchController, id: String, chosen: Dictionary = {}, slot: int = 0) -> Dictionary:
	var player := m.state.current_player()
	player.current_coins = 12
	var card := m.state.make_card(db.get_card(id), player.player_index, "hand")
	player.hand.append(card)
	return m.issue_command({"type": "play_card", "instance_id": card.instance_id, "slot": slot, "chosen": chosen})


func _put(m: YXMatchController, id: String, owner: int, slot: int) -> YXMinionState:
	var card := m.state.make_card(db.get_card(id), owner, "battlefield")
	var minion := YXMinionState.create(card.card_def, owner, slot, card.instance_id)
	minion.card_instance = card
	m.state.players[owner].battlefield[slot] = minion
	m.dispatcher.register_entity_effects(minion)
	return minion


func _turn(m: YXMatchController) -> void:
	m.issue_command({"type": "end_turn"})
	m.issue_command({"type": "acknowledge_handoff"})


func _test_schools(a) -> void:
	for expected in [
		["spl_diyu_gonglu", "shadow"], ["spl_kuaisu_sheji", "arcane"], ["spl_duochong_sheji", "fire"],
		["spl_miaozhun_sheji", "arcane"], ["spl_beige", "frost"],
	]:
		var card := db.get_card(expected[0])
		a.not_null(card, expected[0])
		if card != null:
			a.equal(card.school, expected[1], card.name + "派系")
	a.equal(db.get_card("spl_beige").classes, ["mage"], "悲歌属于法师")


func _test_spell_rules(a) -> void:
	var m := _match()
	var mine := _put(m, "min_kuangrexintu", 0, 4)
	var other := _put(m, "min_mengqin", 1, 4)
	a.check(_play(m, "spl_diyu_gonglu", {"type": "minion", "instance_id": mine.instance_id}).ok, "地狱公路可选择中心随从")
	a.check(mine.is_dead() and other.is_dead(), "中心随从和对位随从同时受到伤害")
	a.equal(m.state.players[1].health, 25, "命中中心额外伤害敌方英雄")
	var frozen := _put(m, "min_kuangrexintu", 1, 1)
	a.check(_play(m, "spl_beige", {"type": "minion", "instance_id": frozen.instance_id}).ok, "悲歌可使用")
	a.check(frozen.attack == 0 and frozen.frozen, "悲歌置零并冻结")
	_play(m, "spl_hanbing_pingzhang")
	_play(m, "spl_fashu_fanzhi")
	a.equal(m.get_view(0).players[0].secret_count, 2, "两个奥秘进入奥秘区")
	_turn(m)
	var target := {"type": "hero", "player": 0}
	m.state.players[0].health = 4
	a.check(_play(m, "spl_huoqiu_shu", target).ok, "反制法术仍消耗")
	a.equal(m.state.players[0].health, 4, "反制优先消耗，目标未受伤")
	_play(m, "spl_huoqiu_shu", target)
	_play(m, "spl_huoqiu_shu", target)
	a.equal(m.state.players[0].health, 4, "冰箱触发后，同回合后续伤害仍免疫")
	a.equal(m.get_view(1).players[0].secret_count, 0, "奥秘触发后消耗")


func _test_quests_and_draw(a) -> void:
	var m := _match("spl_lieyan_shilian")
	a.check(m.state.players[0].hand.any(func(card): return card.get_id() == "spl_lieyan_shilian"), "任务线必进起手")
	_play(m, "spl_lieyan_shilian")
	var target := {"type": "hero", "player": 1}
	_play(m, "spl_huoqiu_shu", target)
	_play(m, "spl_huoqiu_shu", target)
	var pending: Dictionary = m.get_active_view().pending_interaction
	a.check(bool(pending.get("public", false)), "火焰任务阶段奖励等待选目标")
	if bool(pending.get("public", false)):
		m.issue_command({"type": "choice_pick", "index": 1})
	a.equal(m.state.players[1].health, 15, "火焰首阶段奖励造成3点伤害")
	var seed_target := _put(m, DECK_CARD, 1, 0)
	var mine := m.state.players[0]
	mine.deck.append(m.state.make_card(db.get_card("spl_fushi_zhizhong"), 0, "deck"))
	var before_draw := mine.deck.size()
	_play(m, "spl_aoshu_zhihui")
	a.equal(mine.deck.size(), before_draw - 1, "腐蚀之种选择完成前暂停剩余抽牌")
	a.check(m.get_active_view().pending_interaction.get("options", []).size() == 1, "抽到腐蚀之种时等待选择随从")
	m.issue_command({"type": "choice_pick", "index": 0})
	a.check(seed_target.is_dead(), "腐蚀之种命中所选随从")
	a.equal(mine.deck.size(), before_draw - 2, "选择后继续抽完剩余卡牌")
	var portal := _match()
	_play(portal, "spl_shenyuan_zhaohuan")
	for index in 6:
		_play(portal, DECK_CARD, {}, 0)
		if index < 5:
			portal.state.players[0].battlefield[0] = null
	a.equal(portal.state.players[0].battlefield.filter(func(minion): return minion is YXMinionState and minion.card_def.id == "tok_emo_3_3").size(), 3, "深渊之门作为奖励立即召唤三个恶魔")


func _test_control_and_death_choice(a) -> void:
	var m := _match()
	var weak := _put(m, DECK_CARD, 1, 1)
	var target := {"type": "minion", "instance_id": weak.instance_id}
	a.check(_play(m, "spl_anying_kuangluan", target).ok, "暗影狂乱临时转移控制权")
	a.equal(weak.owner_index, 0, "被控制随从归己方")
	for slot in YXPlayerState.BATTLEFIELD_SLOTS:
		_put(m, DECK_CARD, 1, slot)
	_turn(m)
	a.check(weak.removed and not m.state.players[1].discard.has(weak.card_instance), "归还方满场时移除并绕过弃牌堆")
	_turn(m)
	m.state.players[1].battlefield.fill(null)
	_put(m, "min_moyinglong", 1, 0)
	_put(m, DECK_CARD, 1, 1)
	_play(m, "spl_niuqu_xukong")
	a.equal(m.state.players[1].health, 30, "末影龙选择前暂停后续亡语")
	a.equal(m.get_active_view().pending_interaction.get("owner", -1), 1, "末影龙亡语由其控制方选择")
	a.check(m.issue_command({"type": "choice_pick", "player": 1, "index": 1}).ok, "允许非当前行动方完成亡语")
	a.equal(m.state.players[0].health, 25, "末影龙的英雄伤害选项命中")
	a.equal(m.state.players[1].health, 29, "选择完成后处理排队的亡语")


func _test_combat_keywords(a) -> void:
	var m := _match()
	var scout := _put(m, DECK_CARD, 0, 0)
	scout.stealth = true
	var enemy := _put(m, DECK_CARD, 1, 0)
	enemy.stealth = true
	var targeting := {"type": "minion", "instance_id": enemy.instance_id}
	a.check(not _play(m, "spl_huoqiu_shu", targeting).ok, "不能指定敌方潜行随从")
	a.check(_play(m, "spl_zhenyanshu_dun", {"type": "minion", "instance_id": scout.instance_id}).ok, "可以指定友方潜行随从")
	var hunter := _put(m, "min_mengqin", 0, 2)
	hunter.summoning_sick = false
	hunter.keywords.append("windfury")
	var attack := {"type": "attack", "attacker_instance": hunter.instance_id, "target_type": "hero"}
	a.check(m.issue_command(attack).ok and m.issue_command(attack).ok, "风怒可攻击两次")
	a.check(not m.issue_command(attack).ok, "风怒第三次攻击被拒绝")
