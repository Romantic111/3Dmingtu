class_name YXStarPrayerService
extends RefCounted
## 星祈运行时支付服务。
## X 合法区间：[1, 当前已填充杀币数]，同时受卡牌 X=1…12 限制；
## 敌方牌库无对应费用牌时仍支付 X 并消耗次数，仅不产生发现。


var discover: YXDiscoverService
var errors: Array[String] = []


func _init(discover_service: YXDiscoverService) -> void:
	discover = discover_service


func validate_x(state: YXGameState, player_index: int, x: int) -> Dictionary:
	## 只验证 X，不支付、不消耗次数。
	var player := state.players[player_index]
	var max_x: int = min(12, player.available_coins())
	if x < 1:
		return {"ok": false, "reason": "X 不能小于 1", "min": 1, "max": max_x}
	if x > 12:
		return {"ok": false, "reason": "X 不能大于 12", "min": 1, "max": max_x}
	if x > player.available_coins():
		return {"ok": false, "reason": "X 不能超过当前已填充杀币数", "min": 1, "max": max_x}
	return {"ok": true, "min": 1, "max": max_x}


func use(
	state: YXGameState,
	player_index: int,
	x: int,
	limit: YXLimitService
) -> Dictionary:
	## 支付 X 枚杀币、消耗一次整局限次，并从敌方牌库构建候选。
	## 候选不由本服务自动送入区域，选择后的发送由发现/抉择流程处理。
	var player := state.players[player_index]
	var validation := validate_x(state, player_index, x)
	if not bool(validation["ok"]):
		return {"ok": false, "reason": validation["reason"], "paid": 0, "candidates": []}
	var skill_limit := _skill_limit()
	if not limit.can_trigger("hero_power:hero_jisi", "hero_jisi", "hero_jisi", skill_limit):
		return {"ok": false, "reason": "星祈整局次数已用完", "paid": 0, "candidates": []}
	if not player.spend_coins(x):
		return {"ok": false, "reason": "支付杀币失败", "paid": 0, "candidates": []}
	var consumed := limit.consume("hero_power:hero_jisi", "hero_jisi", "hero_jisi", skill_limit)
	if consumed < 0:
		# 限次竞争失败时回滚支付，避免状态半提交。
		player.current_coins += x
		return {"ok": false, "reason": "星祈整局次数已用完", "paid": 0, "candidates": []}
	var enemy_index := state.opponent_index(player_index)
	var matching := discover.filter_by_cost(state.players[enemy_index].deck, x)
	var candidates := discover.build_candidates(matching, state.rng, 3)
	return {
		"ok": true,
		"paid": x,
		"used_count": consumed,
		"remaining": limit.remaining("hero_power:hero_jisi", "hero_jisi", "hero_jisi", skill_limit),
		"candidates": candidates,
		"matched": matching.size(),
	}


func _skill_limit() -> Dictionary:
	## 星祈：一局限 3 次。来源为 hero_jisi.skill.limit。
	return {"per": "game", "count": 3}
