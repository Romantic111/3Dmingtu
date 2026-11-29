class_name YXHeroDef
extends Resource
## 英雄静态定义；技能效果与英雄被动分别规范化。

const EffectBlockScript = preload("res://scripts/data/effect_block.gd")

var id: String = ""
var name: String = ""
var hero_class: String = ""
var health: int = 0
var skill: Dictionary = {}
var skill_effects: Array[YXEffectBlock] = []
var effects: Array[YXEffectBlock] = []
var raw: Dictionary = {}

static func from_dict(data: Dictionary) -> YXHeroDef:
	var def = YXHeroDef.new()
	def.raw = data.duplicate(true)
	def.id = str(data.get("id", ""))
	def.name = str(data.get("name", ""))
	def.hero_class = str(data.get("cls", ""))
	def.health = int(data.get("health", 0))
	def.skill = data.get("skill", {}).duplicate(true)
	for effect in def.skill.get("effects", []):
		def.skill_effects.append(EffectBlockScript.from_dict(effect, def.id, "hero", true))
	for effect in data.get("effects", []):
		def.effects.append(EffectBlockScript.from_dict(effect, def.id, "hero", false))
	return def
