class_name YXMinionState
extends RefCounted
## 战场随从运行时状态。当前里程碑只支持无效果随从的召唤与攻击；
## 战吼/亡语等效果结算由后续效果解释器启用。


var instance_id: int = 0
var card_def: YXCardDef = null
var card_instance: YXCardInstance = null
var owner_index: int = -1
var slot: int = -1
var entry_order: int = 0
var temporary_attack: int = 0
var temporary_keywords: Array[String] = []
var revision_turns: Dictionary = {}
var affected_by_friendly_spell: bool = false
var dynamic_attack_bonus: int = 0
var borrowed_slot: int = -1
var borrowed_until_turn: int = -1
var sick_before_borrow: bool = false
var reborn_attack_lock: bool = false

var attack: int = 0
var health: int = 0
var max_health: int = 0
var keywords: Array = []

# 攻击状态：召唤失调、每回合一次、冻结。
var summoning_sick: bool = true
var attacks_this_turn: int = 0
var frozen: bool = false
var stealth: bool = false
var silenced: bool = false
var marked: bool = false

# 死亡阶段所需状态（里程碑 3）。
var reborn: bool = false          # 复生关键词：死亡后 1 血原位回场
var reborn_used: bool = false     # 复生只发生一次
var removed: bool = false         # 移除标记：绕过死亡/亡语/复生/弃牌堆
var death_processed: bool = false # 本次死亡阶段是否已结算，防止重复处理
var entered_this_turn: bool = true # 本回合入场：复生体当回合不能攻击


static func create(def: YXCardDef, owner: int, slot: int, instance_id: int) -> YXMinionState:
	## 从静态定义创建随从实体。入场位置由召唤指令选择。
	var minion := YXMinionState.new()
	minion.instance_id = instance_id
	minion.card_def = def
	minion.owner_index = owner
	minion.slot = slot
	minion.entry_order = instance_id
	minion.attack = def.attack
	minion.health = def.health
	minion.max_health = def.health
	minion.keywords = def.keywords.duplicate()
	minion.stealth = minion.keywords.has("stealth")
	minion.reborn = minion.keywords.has("reborn")
	return minion


func has_keyword(keyword: String) -> bool:
	return keywords.has(keyword)


func apply_corruption() -> void:
	if card_instance == null or not card_instance.corrupted:
		return
	var upgrade: Dictionary = card_def.raw.get("corrupt_upgrade", {})
	attack += int(upgrade.get("attack", 0))
	var bonus_health := int(upgrade.get("health", 0))
	health += bonus_health
	max_health += bonus_health
	var keyword := str(upgrade.get("keyword", ""))
	if not keyword.is_empty() and not has_keyword(keyword):
		keywords.append(keyword)


func attack_limit() -> int:
	return 2 if has_keyword("windfury") else 1


func can_attack_this_turn() -> bool:
	## 无效果随从基础攻击条件：未召唤失调、本回合未攻击、未冻结、攻击力大于 0。
	return not reborn_attack_lock and (not summoning_sick or has_keyword("charge") or has_keyword("rush")) and attacks_this_turn < attack_limit() and not frozen and attack > 0


func begin_turn() -> void:
	## 新回合开始时重置攻击次数与召唤失调。
	attacks_this_turn = 0
	summoning_sick = false
	reborn_attack_lock = false


func remove_stealth() -> void:
	## 潜行破隐条件①：主动发起攻击后立即移除，无论结果。
	stealth = false
	keywords.erase("stealth")


func take_damage(amount: int) -> int:
	## 随从受伤原语。护甲不属于随从；后续闪避/践踏在战斗系统处理。
	if amount <= 0:
		return 0
	health -= amount
	return amount


func is_dead() -> bool:
	return health <= 0


func revive_in_place() -> void:
	## 复生：亡语结算后 1 血原位回场。复生体当回合不能攻击（重新进入召唤失调）。
	health = 1
	max_health = max(max_health, 1)
	reborn_used = true
	reborn_attack_lock = true
	summoning_sick = true
	entered_this_turn = true
	frozen = false


func mark_removed() -> void:
	## 移除：绕过死亡、亡语、复生与弃牌堆。
	removed = true
