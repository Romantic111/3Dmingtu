class_name YXHeroPowerInteractionTests
extends RefCounted
## 里程碑 4 修复：八名英雄技能、目标选择、发现/抉择与被动刷新回归测试。

const DatabaseScript = preload("res://scripts/data/card_database.gd")
const ControllerScript = preload("res://scripts/engine/match_controller.gd")
const AssertScript = preload("res://tests/assert.gd")
const LIBRARY_PATH = "res://data/card_library_v0.1.2.json"

var db: YXCardDatabase


func run() -> int:
	var a = AssertScript.new()
	db = DatabaseScript.load_from_path(LIBRARY_PATH)
	a.check(db.valid, "技能交互测试依赖数据层校验通过")
	if not db.valid:
		return a.finish()
	_test_huangquan_discover_and_reset(a)
	_test_aoruilian_targeting(a)
	_test_leikesa_else_actions(a)
	_test_leien_choice(a)
	_test_hulatang_loan(a)
	_test_zhukuli_two_sided_summon(a)
	_test_jisi_star_prayer(a)
	_test_xiaoyan_all_minions(a)
	return a.finish()


func _make_controller(hero_id: String) -> YXMatchController:
	var opponent := "hero_aoruilian" if hero_id != "hero_aoruilian" else "hero_huangquan"
	var deck: Array = []
	for _i in 30:
		deck.append("min_youlang")
	var controller = ControllerScript.new(db)
	controller.start_match([hero_id, opponent], [deck, deck.duplicate()], 8200, 0, false)
	return controller


func _summon(controller: YXMatchController, owner_index: int, slot: int, card_id: String = "min_shizhezhe") -> YXMinionState:
	var card = controller.state.make_card(db.get_card(card_id), owner_index, "hand")
	var result = controller.board.summon(card, slot, {"owner_index": owner_index, "source": card})
	return result.get("minion", null)


func _test_huangquan_discover_and_reset(a) -> void:
	var c := _make_controller("hero_huangquan")
	var targeting := c.get_hero_power_targeting(0)
	a.check(not bool(targeting["required"]), "黄泉引魂不需要预选目标")
	var result := c.issue_command({"type": "hero_power", "player": 0})
	a.check(bool(result.get("ok", false)), "黄泉技能指令成功")
	a.equal(c.state.players[0].available_coins(), 1, "黄泉技能扣除 2 杀币")
	a.equal(c._pending_interaction.get("kind", ""), "discover", "黄泉技能产生发现交互")
	a.equal(c._pending_interaction.get("candidates", []).size(), 1, "同名卡组发现候选按牌名去重")
	var picked := c.issue_command({"type": "discover_pick", "player": 0, "index": 0})
	a.check(bool(picked.get("ok", false)), "黄泉发现候选置入手牌")
	var mirror: YXCardInstance = picked.get("instance", null)
	a.not_null(mirror, "发现返回新卡牌实例")
	if mirror != null:
		a.equal(mirror.card_def.attack, 1, "镜像随从攻击力覆盖为 1")
		a.equal(mirror.card_def.health, 1, "镜像随从生命覆盖为 1")
		a.equal(mirror.card_def.cost, db.get_card("min_youlang").cost, "镜像随从保留原费用")
		a.check(c.state.players[0].hero_power_used_this_turn, "打出随从前技能已用")
		var played := c.issue_command({
			"type": "play_card", "player": 0, "instance_id": mirror.instance_id, "slot": 0,
		})
		a.check(bool(played.get("ok", false)), "镜像随从可正常打出")
		a.check(not c.state.players[0].hero_power_used_this_turn, "黄泉打出随从后刷新技能")


func _test_aoruilian_targeting(a) -> void:
	var c := _make_controller("hero_aoruilian")
	var targeting := c.get_hero_power_targeting(0)
	a.check(bool(targeting["required"]), "奥瑞利安技能需要目标")
	a.check(targeting["targets"].size() >= 2, "技能目标包含双方英雄")
	var missing := c.issue_command({"type": "hero_power", "player": 0})
	a.check(not bool(missing.get("ok", false)), "未选目标时技能被拒绝")
	a.equal(c.state.players[0].available_coins(), 3, "未选目标不扣杀币")
	a.check(not c.state.players[0].hero_power_used_this_turn, "未选目标不消耗技能次数")
	var powered := c.issue_command({
		"type": "hero_power", "player": 0, "chosen": {"type": "hero", "player": 1},
	})
	a.check(bool(powered.get("ok", false)), "选择敌方英雄后技能成功")
	a.equal(c.state.players[1].health, 29, "无友方随从时造成 1 点伤害")
	var c2 := _make_controller("hero_aoruilian")
	_summon(c2, 0, 0)
	c2.issue_command({
		"type": "hero_power", "player": 0, "chosen": {"type": "hero", "player": 1},
	})
	a.equal(c2.state.players[1].health, 28, "每名友方随从使技能额外增加 1 点伤害")


func _test_leikesa_else_actions(a) -> void:
	var c := _make_controller("hero_leikesa")
	a.check(bool(c.get_hero_power_targeting(0)["required"]), "雷克萨技能需要目标")
	c.issue_command({
		"type": "hero_power", "player": 0, "chosen": {"type": "hero", "player": 1},
	})
	a.equal(c.state.players[1].health, 28, "未打出两个随从时执行 else 的 2 点伤害")
	var c2 := _make_controller("hero_leikesa")
	_summon(c2, 0, 0)
	_summon(c2, 0, 1)
	c2.issue_command({
		"type": "hero_power", "player": 0, "chosen": {"type": "hero", "player": 1},
	})
	a.equal(c2.state.players[1].health, 26, "打出两个随从后执行 4 点伤害分支")


func _test_leien_choice(a) -> void:
	var c := _make_controller("hero_leien")
	var result := c.issue_command({"type": "hero_power", "player": 0})
	a.check(bool(result.get("ok", false)), "雷恩技能指令成功")
	a.equal(c._pending_interaction.get("kind", ""), "choice", "雷恩技能产生抉择交互")
	a.equal(c._pending_interaction.get("options", []).size(), 2, "御契提供两个分支")
	var picked := c.issue_command({"type": "choice_pick", "player": 0, "index": 0})
	a.check(bool(picked.get("ok", false)), "御契分支选择成功")
	a.not_null(c.state.players[0].battlefield[0], "选择巨熊分支后召唤随从")
	a.check(c._pending_interaction.is_empty(), "抉择完成后清除交互")


func _test_hulatang_loan(a) -> void:
	var c := _make_controller("hero_hulatang")
	var result := c.issue_command({"type": "hero_power", "player": 0})
	a.check(bool(result.get("ok", false)), "贷款买 mac 技能成功")
	a.equal(c.state.players[0].available_coins(), 5, "当前回合立即获得 2 杀币")
	a.equal(c.state.players[0].coin_gain_penalty, 3, "记录下一回合 3 点重置惩罚")
	c.issue_command({"type": "end_turn", "player": 0})
	c.issue_command({"type": "acknowledge_handoff"})
	c.issue_command({"type": "end_turn", "player": 1})
	c.issue_command({"type": "acknowledge_handoff"})
	a.equal(c.state.players[0].coin_cap, 4, "第二回合基础上限正常增长到 4")
	a.equal(c.state.players[0].available_coins(), 1, "贷款下一回合实际重置为 1")


func _test_zhukuli_two_sided_summon(a) -> void:
	var c := _make_controller("hero_zhukuli")
	var result := c.issue_command({"type": "hero_power", "player": 0})
	a.check(bool(result.get("ok", false)), "动物朋友技能成功")
	a.not_null(c.state.players[0].battlefield[0], "己方召唤战马")
	a.not_null(c.state.players[1].battlefield[0], "敌方召唤狐狸")
	if c.state.players[1].battlefield[0] != null:
		a.equal(c.state.players[1].battlefield[0].owner_index, 1, "敌方随从归属对手")


func _test_jisi_star_prayer(a) -> void:
	var c := _make_controller("hero_jisi")
	var invalid := c.issue_command({"type": "hero_power", "player": 0, "x": 0})
	a.check(not bool(invalid.get("ok", false)), "星祈拒绝 X=0")
	var deck_before: int = c.state.players[0].deck.size()
	var result := c.issue_command({"type": "hero_power", "player": 0, "x": 1})
	a.check(bool(result.get("ok", false)), "星祈 X=1 使用成功")
	a.equal(c._pending_interaction.get("kind", ""), "discover", "星祈产生发现交互")
	var picked := c.issue_command({"type": "discover_pick", "player": 0, "index": 0})
	a.check(bool(picked.get("ok", false)), "星祈候选选择成功")
	a.equal(c.state.players[0].deck.size(), deck_before + 1, "星祈候选洗入自己牌库")
	a.check(c.state.players[0].hero_power_used_this_turn, "星祈消耗本回合技能次数")


func _test_xiaoyan_all_minions(a) -> void:
	var c := _make_controller("hero_xiaoyan")
	var own := _summon(c, 0, 0)
	var enemy := _summon(c, 1, 0)
	var own_before := own.health
	var enemy_before := enemy.health
	a.check(not bool(c.get_hero_power_targeting(0)["required"]), "萧炎全体伤害技能不需要目标")
	var result := c.issue_command({"type": "hero_power", "player": 0})
	a.check(bool(result.get("ok", false)), "萧炎技能使用成功")
	a.equal(own.health, own_before - 1, "己方随从受到 1 点伤害")
	a.equal(enemy.health, enemy_before - 1, "敌方随从受到 1 点伤害")
