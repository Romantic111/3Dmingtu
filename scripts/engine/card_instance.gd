class_name YXCardInstance
extends RefCounted
## 卡牌实例。手牌、牌库、弃牌堆、装备位和战场都引用实例，不直接修改 CardDef。


var instance_id: int = 0
var card_def: YXCardDef = null
var owner_index: int = -1
var zone: String = ""
var remaining_durability: int = 0
var corrupted: bool = false
var twin_copy: bool = false
var expires_at_end: bool = false
var revision_used: bool = false
var choice_fragment: bool = false


static func create(def: YXCardDef, owner: int, instance_id: int, zone: String = "deck") -> YXCardInstance:
	## 创建实例。instance_id 由 GameState 统一分配，保证全局长度稳定。
	var card := YXCardInstance.new()
	card.instance_id = instance_id
	card.card_def = def
	card.remaining_durability = def.durability
	card.owner_index = owner
	card.zone = zone
	return card


func get_id() -> String:
	## 卡牌逻辑 ID；用于日志 source_id。
	return card_def.id if card_def != null else ""


func is_system_card() -> bool:
	## 系统牌（哈气）不进构筑池，但会出现在起手与手牌中。
	return card_def != null and card_def.card_type == "spell" and not card_def.collectible and card_def.id.begins_with("sys_")
