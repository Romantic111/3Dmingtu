class_name YXCardDef
extends Resource
## 随从、法术、装备、衍生随从和系统牌的静态定义。

const EffectBlockScript = preload("res://scripts/data/effect_block.gd")

var id: String = ""
var name: String = ""
var card_type: String = ""
var rarity: String = ""
var classes: Array = []
var tribe: String = ""
var school: String = ""
var cost: int = 0
var attack: int = 0
var health: int = 0
var durability: int = 0
var collectible: bool = true
var keywords: Array = []
var effects: Array[YXEffectBlock] = []
var growth_rule: Dictionary = {}
var raw: Dictionary = {}

static func from_dict(data: Dictionary, type_value: String, force_not_collectible: bool = false) -> YXCardDef:
	var def = YXCardDef.new()
	def.raw = data.duplicate(true)
	def.id = str(data.get("id", ""))
	def.name = str(data.get("name", ""))
	def.card_type = type_value
	def.rarity = str(data.get("rarity", ""))
	def.classes = data.get("classes", []).duplicate()
	def.tribe = str(data.get("tribe", ""))
	def.school = str(data.get("school", ""))
	def.cost = int(data.get("cost", 0))
	def.attack = int(data.get("attack", 0))
	def.health = int(data.get("health", 0))
	def.durability = int(data.get("durability", 0))
	def.collectible = bool(data.get("collectible", true)) and not force_not_collectible
	def.keywords = data.get("keywords", []).duplicate()
	def.growth_rule = data.get("growth_rule", {}).duplicate(true)
	for effect in data.get("effects", []):
		def.effects.append(EffectBlockScript.from_dict(effect, def.id, type_value, false))
	return def

func is_multi_class() -> bool:
	return classes.size() > 1

func supports_class(hero_class: String) -> bool:
	return classes.has("neutral") or classes.has(hero_class)
