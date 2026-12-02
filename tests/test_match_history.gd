class_name YXMatchHistoryTests
extends RefCounted
## 历史战绩、总胜率与分英雄胜率回归测试。

const Assert = preload("res://tests/assert.gd")
const HistoryService = preload("res://scripts/services/match_history_service.gd")

const TEST_HISTORY_PATH := "user://test_match_history_suite.json"


func run() -> int:
	var a := Assert.new()
	_cleanup()

	var svc := HistoryService.load_from_path(TEST_HISTORY_PATH)
	var empty_sum: Dictionary = svc.get_summary("Player01")
	a.equal(int(empty_sum["total"]), 0, "初始总场次为 0")
	a.check(is_equal_approx(float(empty_sum["win_rate"]), 0.0), "初始总胜率为 0%")

	svc.record_match("Player01", {
		"mode": "ai", "player_hero_id": "hero_huangquan", "player_hero_name": "黄泉",
		"opponent_hero_id": "hero_xiaoyan", "opponent_hero_name": "萧炎",
		"result": "win", "turns": 11,
	})
	svc.record_match("Player01", {
		"mode": "matchmaking", "player_hero_id": "hero_huangquan", "player_hero_name": "黄泉",
		"opponent_hero_id": "hero_leikesa", "opponent_hero_name": "雷克萨",
		"result": "loss", "turns": 9,
	})
	svc.record_match("Player01", {
		"mode": "room", "player_hero_id": "hero_huangquan", "player_hero_name": "黄泉",
		"opponent_hero_id": "hero_feitong", "opponent_hero_name": "绯瞳",
		"result": "win", "turns": 14,
	})
	svc.record_match("Player01", {
		"mode": "matchmaking", "player_hero_id": "hero_xiaoyan", "player_hero_name": "萧炎",
		"opponent_hero_id": "hero_jisi", "opponent_hero_name": "祭祀",
		"result": "win", "turns": 12,
	})
	svc.record_match("Player02", {
		"mode": "ai", "player_hero_id": "hero_jisi", "player_hero_name": "祭祀",
		"opponent_hero_id": "hero_leien", "opponent_hero_name": "雷恩",
		"result": "loss", "turns": 8,
	})

	var reloaded := HistoryService.load_from_path(TEST_HISTORY_PATH)
	var sum1: Dictionary = reloaded.get_summary("player01")
	a.equal(int(sum1["total"]), 4, "Player01 总场次为 4")
	a.equal(int(sum1["wins"]), 3, "Player01 胜场为 3")
	a.equal(int(sum1["losses"]), 1, "Player01 负场为 1")
	a.check(is_equal_approx(float(sum1["win_rate"]), 75.0), "Player01 总胜率为 75.0%")

	var sum2: Dictionary = reloaded.get_summary("Player02")
	a.equal(int(sum2["total"]), 1, "不同账号战绩相互隔离")
	a.check(is_equal_approx(float(sum2["win_rate"]), 0.0), "Player02 胜率为 0%")

	var heroes: Array = reloaded.get_hero_stats("Player01")
	a.equal(heroes.size(), 2, "Player01 分英雄统计包含 2 名英雄")
	a.equal(str(heroes[0]["hero_id"]), "hero_huangquan", "场次最多的英雄排在首位")
	a.equal(int(heroes[0]["total"]), 3, "黄泉出场 3 次")
	a.check(absf(float(heroes[0]["win_rate"]) - 66.6667) < 0.01, "黄泉胜率约为 66.7%")
	a.equal(str(heroes[1]["hero_id"]), "hero_xiaoyan", "萧炎排在第二位")
	a.check(is_equal_approx(float(heroes[1]["win_rate"]), 100.0), "萧炎胜率为 100%")

	var records: Array = reloaded.get_records("Player01", 10)
	a.equal(records.size(), 4, "历史记录返回全部 4 场")
	a.equal(str(records[0]["player_hero_id"]), "hero_xiaoyan", "最近一场排在最前")

	_cleanup()
	return a.finish()


func _cleanup() -> void:
	var abs_path := ProjectSettings.globalize_path(TEST_HISTORY_PATH)
	if FileAccess.file_exists(TEST_HISTORY_PATH):
		DirAccess.remove_absolute(abs_path)
