extends RefCounted
## 攻击状态的 UI 投影与中文原因。合法性指令仍由 MatchController 判定。

const STATE_READY := "ready"
const STATE_EXHAUSTED := "exhausted"
const STATE_SUMMONING_SICK := "summoning_sick"
const STATE_FROZEN := "frozen"
const STATE_ZERO_ATTACK := "zero_attack"
const STATE_NO_EQUIPMENT := "no_equipment"
const STATE_NOT_ACTIVE := "not_active"
const STATE_DAMAGE_RESTRICTED := "damage_restricted"
const STATE_RANDOM_ATTACK := "random_minion_attack"

const REASONS := {
	STATE_READY: "可以攻击",
	STATE_EXHAUSTED: "已攻击过：本回合攻击次数已用尽",
	STATE_SUMMONING_SICK: "召唤失调：入场当回合不能攻击",
	STATE_FROZEN: "已冻结：跳过下一次攻击机会",
	STATE_ZERO_ATTACK: "攻击力为0",
	STATE_NO_EQUIPMENT: "未装备武器",
	STATE_NOT_ACTIVE: "当前不是己方回合",
	STATE_DAMAGE_RESTRICTED: "当前不能造成伤害",
	STATE_RANDOM_ATTACK: "回合开始时自动随机攻击一名其他随从",
}


static func minion_state(minion: Dictionary, attacked_this_turn: bool = false) -> Dictionary:
	var attack := int(minion.get("attack", 0))
	var frozen := bool(minion.get("frozen", false))
	var sick := bool(minion.get("summoning_sick", false))
	var keywords: Array = minion.get("keywords", [])
	var can_attack := bool(minion.get("can_attack", false))
	var state := STATE_READY
	if frozen:
		state = STATE_FROZEN
	elif attack <= 0:
		state = STATE_ZERO_ATTACK
	elif bool(minion.get("damage_restricted", false)):
		state = STATE_DAMAGE_RESTRICTED
	elif keywords.has("random_minion_attack"):
		state = STATE_RANDOM_ATTACK
	elif bool(minion.get("reborn_attack_lock", false)):
		state = STATE_SUMMONING_SICK
	elif attacked_this_turn and not (keywords.has("windfury") and can_attack):
		state = STATE_EXHAUSTED
	elif can_attack:
		state = STATE_READY
	elif sick and (keywords.has("charge") or keywords.has("rush")):
		state = STATE_READY
	elif sick:
		state = STATE_SUMMONING_SICK
	else:
		state = STATE_EXHAUSTED
	return _result(state)


static func hero_state(player: Dictionary, can_act: bool) -> Dictionary:
	var equipment: Variant = player.get("equipment", null)
	var temporary := int(player.get("temporary_attack", 0))
	if not equipment is Dictionary and temporary <= 0:
		return _result(STATE_NO_EQUIPMENT, false)
	var attack := temporary + (int(equipment.get("attack", 0)) if equipment is Dictionary else 0)
	if attack <= 0:
		return _result(STATE_ZERO_ATTACK)
	if not can_act:
		return _result(STATE_NOT_ACTIVE)
	if bool(player.get("hero_attacked", false)):
		return _result(STATE_EXHAUSTED)
	return _result(STATE_READY)


static func reason(state: String) -> String:
	return str(REASONS.get(state, state))


static func _result(state: String, dimmed: bool = true) -> Dictionary:
	return {
		"state": state,
		"can_attack": state == STATE_READY,
		"dimmed": dimmed and state != STATE_READY,
		"reason": reason(state),
	}
