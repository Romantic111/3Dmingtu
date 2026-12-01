class_name YXActionSequence
extends RefCounted
## 多段动作执行序列。
## 用户裁定：多段动作之间进行目标存活复检；锁定的目标已离场/死亡时，
## 后续指向该目标的动作跳过，非指向动作照常执行。


const CHOSEN_TARGETS: Array[String] = [
	"chosen", "chosen_hero", "chosen_minion", "chosen_friendly_minion", "chosen_friendly_character",
	"opposite_of_chosen", "adjacent_of_chosen",
]
const TARGETLESS_ACTIONS: Array[String] = [
	"summon", "draw", "gain_coin", "reduce_coin_cap", "reduce_coins",
	"discover", "discover_mirror", "choose_one", "choose_mode_upgrade",
	"repeat_first_choose_effect_this_turn", "delayed_debuff", "reset_hero_power",
	"pay_coins", "random_card_from_discard", "random_card_from_deck",
	"copy_enemy_deck", "shadow_hero_power", "arm_card_rule", "increase_coin_cap",
	"spell_discount", "twin_spell", "draw_on_kill", "blade_flurry",
]

static func run(actions: Array, registry: YXActionRegistry, context: Dictionary) -> Array:
	## 顺序执行动作。每个动作执行前复检 chosen 目标状态。
	var results: Array = []
	for index in actions.size():
		var action: Variant = actions[index]
		if not action is Dictionary:
			results.append({"ok": false, "reason": "动作必须是对象", "skipped": false})
			continue
		if _chosen_target_unavailable(action, context):
			results.append({
				"ok": true,
				"skipped": true,
				"reason": "目标已死亡或离场，指向动作跳过",
				"action": action,
			})
			continue
		var result: Dictionary = registry.execute(action, context)
		result["skipped"] = false
		results.append(result)
		if result.has("resume_actions") and registry.defer_card_actions.is_valid():
			var deferred: Array = result["resume_actions"]
			deferred.append_array(actions.slice(index + 1))
			registry.defer_card_actions.call(deferred, context)
			break
	return results


static func requires_chosen(action: Dictionary) -> bool:
	## 只有真正消费 chosen 的动作才需要 UI 预选目标。
	if TARGETLESS_ACTIONS.has(str(action.get("type", ""))):
		return false
	var target: Variant = action.get("target", null)
	if target is Dictionary:
		return str(target.get("scope", "")) == "chosen"
	return target is String and CHOSEN_TARGETS.has(target)


static func _chosen_target_unavailable(action: Dictionary, context: Dictionary) -> bool:
	## 只复检显式指向 chosen 的动作；self/all/hero 等非锁定目标不复检。
	if not requires_chosen(action):
		return false
	var chosen = context.get("chosen", null)
	if chosen == null:
		return not bool(action.get("allow_no_target", false))
	if not chosen is YXMinionState:
		return false
	if chosen.removed or bool(context.get("chosen_removed", false)):
		return true
	return chosen.is_dead()
