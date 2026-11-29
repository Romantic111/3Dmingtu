class_name YXDiscoverService
extends RefCounted
## 发现服务：
## - 候选按牌名去重；
## - 最多 3 个，池不足 3 个时允许少于 3 个；
## - 支持置入手牌与洗入自己牌库。


const MAX_CANDIDATES := 3

var errors: Array[String] = []


func build_candidates(pool: Array, rng: YXRngService, max_count: int = MAX_CANDIDATES) -> Array:
	## 从卡池构建候选：先按牌名去重，再由权威 RNG 随机取最多 max_count 个。
	if rng == null:
		errors.append("发现服务缺少权威 RNG")
		return []
	if max_count < 0:
		errors.append("发现候选数量不能为负")
		return []
	var unique: Array = []
	var seen_names: Dictionary = {}
	for item in pool:
		var card_name := _card_name(item)
		if card_name.is_empty() or seen_names.has(card_name):
			continue
		seen_names[card_name] = true
		unique.append(item)
	var shuffled: Array = rng.shuffle(unique)
	var count: int = min(max_count, shuffled.size())
	return shuffled.slice(0, count)


func filter_by_cost(pool: Array, cost: int) -> Array:
	## 按费用过滤卡池；星祈发现敌方牌库中费用为 X 的牌。
	var result: Array = []
	for item in pool:
		if _card_cost(item) == cost:
			result.append(item)
	return result


func send_candidate(
	card: Variant,
	state: YXGameState,
	owner_index: int,
	send_mode: String,
	rng: YXRngService
) -> Dictionary:
	## 将发现的候选送入区域。send_mode 只能是 hand 或 own_deck。
	if state == null:
		return {"ok": false, "reason": "缺少 GameState"}
	var def := _card_def(card)
	if def == null:
		return {"ok": false, "reason": "发现候选缺少卡牌定义"}
	var instance := state.make_card(def, owner_index, "hand")
	var player := state.players[owner_index]
	if send_mode == "hand":
		if player.hand.size() >= YXPlayerState.HAND_LIMIT:
			# 发现候选送入手牌同样受手牌上限约束；本里程碑先按溢出进弃牌堆处理并返回标记。
			instance.zone = "discard"
			player.discard.append(instance)
			return {"ok": true, "instance": instance, "zone": "discard", "overflow": true}
		player.hand.append(instance)
		return {"ok": true, "instance": instance, "zone": "hand", "overflow": false}
	if send_mode == "own_deck":
		instance.zone = "deck"
		var insert_position := rng.next_int(0, player.deck.size())
		player.deck.insert(insert_position, instance)
		return {"ok": true, "instance": instance, "zone": "deck", "position": insert_position}
	return {"ok": false, "reason": "未知发现区域：" + send_mode}


func _card_name(item: Variant) -> String:
	var def := _card_def(item)
	return def.name if def != null else ""


func _card_cost(item: Variant) -> int:
	var def := _card_def(item)
	return def.cost if def != null else -1


func _card_def(item: Variant) -> YXCardDef:
	if item is YXCardDef:
		return item
	if item is YXCardInstance:
		return item.card_def
	return null
