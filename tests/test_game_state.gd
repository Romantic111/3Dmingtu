class_name YXGameStateTests
extends RefCounted
## GameState 与基础服务测试：状态字段、卡牌实例、种子随机、杀币原语、抽牌边界。


const DatabaseScript = preload("res://scripts/data/card_database.gd")
const RngScript = preload("res://scripts/services/rng_service.gd")
const LogScript = preload("res://scripts/services/log_service.gd")
const AssertScript = preload("res://tests/assert.gd")
const LIBRARY_PATH = "res://data/card_library_v0.1.2.json"

var db: YXCardDatabase


func run() -> int:
	var a = AssertScript.new()
	db = DatabaseScript.load_from_path(LIBRARY_PATH)
	a.check(db.valid, "GameState 测试依赖数据层校验通过")
	if not db.valid:
		return a.finish()

	_test_state_creation(a)
	_test_battlefield_capacity(a)
	_test_rng_seed(a)
	_test_card_instances(a)
	_test_coin_primitives(a)
	_test_draw_and_fatigue(a)
	_test_damage_and_victory(a)
	return a.finish()


func _test_state_creation(a) -> void:
	var rng = RngScript.new()
	rng.set_seed(2026)
	var state = YXGameState.create([db.get_hero("hero_aoruilian"), db.get_hero("hero_huangquan")], rng)
	a.equal(state.players.size(), 2, "GameState 恰好两名玩家")
	a.equal(state.players[0].hero_def.id, "hero_aoruilian", "玩家 0 英雄为奥瑞利安")
	a.equal(state.players[1].hero_def.id, "hero_huangquan", "玩家 1 英雄为黄泉")
	a.equal(state.players[0].health, state.players[0].max_health, "玩家 0 初始生命等于上限")
	a.equal(state.players[0].battlefield.size(), 10, "玩家战场固定 10 位")
	a.check(state.players[0].battlefield.all(func(slot): return slot == null), "初始战场全部为空")
	a.check(state.players[0].equipment == null, "初始装备位为空")
	a.check(state.players[0].hero_power_available, "初始英雄技能可用")
	a.equal(state.game_over, false, "新对局未结束")
	a.equal(state.winner_index, -1, "新对局无胜者")
	a.check(state.log != null, "GameState 自带统一日志服务")


func _test_battlefield_capacity(a) -> void:
	var rng := RngScript.new()
	var state := YXGameState.create([db.get_hero("hero_jisi"), db.get_hero("hero_xiaoyan")], rng)
	var board := YXBoardService.new(state, YXEventQueue.new(state))
	var def := db.get_card("min_youlang")
	for slot in 10:
		a.check(board.summon(state.make_card(def, 0), slot).ok, "可以召唤到第 %d 格" % (slot + 1))
	a.check(not state.players[0].has_empty_battlefield_slot(), "第 10 格占满后战场容量耗尽")
	a.check(not board.summon(state.make_card(def, 0), 10).ok, "第 11 个槽位的召唤被拒绝")


func _test_rng_seed(a) -> void:
	var rng_a = RngScript.new()
	rng_a.set_seed(42)
	var rng_b = RngScript.new()
	rng_b.set_seed(42)
	var values_a: Array = []
	var values_b: Array = []
	for _index in 10:
		values_a.append(rng_a.next_int(0, 999))
		values_b.append(rng_b.next_int(0, 999))
	a.check(values_a == values_b, "相同种子产生相同随机序列")
	a.equal(rng_a.current_step(), 10, "随机服务记录步数")
	var rng_c = RngScript.new()
	rng_c.set_seed(43)
	var values_c: Array = []
	for _index in 10:
		values_c.append(rng_c.next_int(0, 999))
	a.check(values_a != values_c, "不同种子产生不同随机序列")
	var before = rng_a.current_step()
	rng_a.set_seed(42)
	a.equal(rng_a.current_step(), 0, "重新注入种子会重置随机步数")
	a.check(before == 10, "重置前步数保持 10")


func _test_card_instances(a) -> void:
	var rng = RngScript.new()
	rng.set_seed(7)
	var state = YXGameState.create([db.get_hero("hero_jisi"), db.get_hero("hero_xiaoyan")], rng)
	var card_a = state.make_card(db.get_card("min_youlang"), 0)
	var card_b = state.make_card(db.get_card("spl_huohua"), 1, "hand")
	a.equal(card_a.instance_id, 1, "实例 ID 从 1 开始递增")
	a.equal(card_b.instance_id, 2, "第二个实例 ID 为 2")
	a.equal(card_a.card_def.id, "min_youlang", "实例引用卡牌定义")
	a.equal(card_a.owner_index, 0, "实例记录所属玩家")
	a.equal(card_b.zone, "hand", "实例记录初始区域")
	var haqi = state.make_card(db.get_card("sys_haqi"), 1, "hand")
	a.check(haqi.is_system_card(), "哈气被识别为系统牌")


func _test_coin_primitives(a) -> void:
	a.equal(YXPlayerState.coin_cap_for_turn(1), 3, "第 1 回合杀币上限为 3")
	a.equal(YXPlayerState.coin_cap_for_turn(2), 4, "第 2 回合杀币上限为 4")
	a.equal(YXPlayerState.coin_cap_for_turn(10), 12, "第 10 回合杀币上限封顶 12")
	a.equal(YXPlayerState.coin_cap_for_turn(15), 12, "超过 10 回合仍封顶 12")
	var player = YXPlayerState.create(db.get_hero("hero_jisi"), 0)
	player.turn_count = 3
	player.current_coins = 1
	player.temp_coins = 0
	player.coin_gain_penalty = 0
	player.reset_coins_for_turn()
	a.equal(player.coin_cap, 5, "第 3 回合上限为 5")
	a.equal(player.current_coins, 5, "准备阶段重置不保留旧杀币")
	a.equal(player.available_coins(), 5, "可用杀币包含临时杀币")
	player.temp_coins = 2
	a.equal(player.available_coins(), 7, "临时杀币加入可用量")
	a.check(player.spend_coins(3), "支付 3 杀币成功")
	a.equal(player.temp_coins, 0, "支付优先消耗临时杀币")
	a.equal(player.current_coins, 4, "剩余普通杀币为 4")
	a.check(not player.spend_coins(5), "超出可用杀币支付失败")
	player.clear_temp_coins()
	a.equal(player.temp_coins, 0, "清除阶段移除临时杀币")


func _test_draw_and_fatigue(a) -> void:
	var player = YXPlayerState.create(db.get_hero("hero_aoruilian"), 0)
	var def = db.get_card("min_youlang")
	for _index in 3:
		player.deck.append(YXCardInstance.create(def, 0, 100 + _index))
	var card = player.draw_top()
	a.not_null(card, "牌库非空时可以抽牌")
	a.equal(player.deck.size(), 2, "抽牌后牌库减少")
	var route = player.add_drawn_card(card)
	a.equal(route, "hand", "手牌未满时抽到的牌进入手牌")
	a.equal(player.hand.size(), 1, "手牌数量增加")
	for _index in 9:
		player.add_drawn_card(YXCardInstance.create(def, 0, 200 + _index))
	a.equal(player.hand.size(), 10, "手牌上限为 10")
	var overflow = player.draw_top()
	var overflow_route = player.add_drawn_card(overflow)
	a.equal(overflow_route, "discard", "手牌满时抽到的牌进入弃牌堆")
	a.equal(player.hand.size(), 10, "手牌满时不再增加")
	a.equal(player.discard.size(), 1, "溢出牌进入弃牌堆")
	player.deck.clear()
	player.armor = 2
	player.health = 20
	var fatigue_card = player.draw_top()
	a.check(fatigue_card == null, "空牌库抽牌不产生卡牌")
	a.equal(player.fatigue_count, 1, "第 1 次疲劳计数为 1")
	a.equal(player.armor, 1, "疲劳伤害先扣护甲")
	a.equal(player.health, 20, "护甲吸收后生命不变")
	player.draw_top()
	a.equal(player.fatigue_count, 2, "第 2 次疲劳计数为 2")
	a.equal(player.health, 19, "第 2 次疲劳 2 点伤害被剩余 1 护甲吸收 1 点")


func _test_damage_and_victory(a) -> void:
	var rng = RngScript.new()
	rng.set_seed(9)
	var state = YXGameState.create([db.get_hero("hero_jisi"), db.get_hero("hero_xiaoyan")], rng)
	state.players[0].armor = 3
	state.players[0].health = 15
	var loss = state.players[0].take_damage(5)
	a.equal(loss, 2, "5 点伤害在 3 护甲下造成 2 点生命损失")
	a.equal(state.players[0].armor, 0, "伤害先耗尽护甲")
	a.equal(state.players[0].health, 13, "生命扣除剩余伤害")
	state.check_victory()
	a.check(not state.game_over, "双方存活时不产生胜负")
	state.players[1].take_damage(99)
	state.check_victory()
	a.check(state.game_over, "一方死亡后对局结束")
	a.equal(state.winner_index, 0, "存活方获胜")
	a.equal(state.phase, "game_over", "结束后阶段标记为 game_over")
	state.surrender(0)
	a.equal(state.winner_index, 0, "对局结束后投降不改变胜负")
