extends Button
## 对局英雄技能的圆形徽章与费用。

const Factory = preload("res://scripts/ui/ui_factory.gd")
const A = preload("res://scripts/ui/asset_registry.gd")
const P = preload("res://scripts/ui/px_theme.gd")
const BADGE = preload("res://scripts/ui/shaders/hero_skill_badge.gdshader")
const ICONS := "res://assets/ui/holopix/hero/hero-skills.png"
const ANIMAL_TALK := "res://assets/ui/holopix/hero/animal-talk.png"
const HERO_SLOTS := {
	"hero_jisi": 0, "hero_huangquan": 1, "hero_xiaoyan": 2, "hero_leikesa": 3,
	"hero_leien": 4, "hero_hulatang": 5, "hero_zhukuli": 6, "hero_aoruilian": 7, "hero_feitong": 8,
}

var _badge: ShaderMaterial
var _cost: Label
var _name: Label
var _animal_talk_art: Texture2D

func _ready() -> void:
	size = Vector2(64, 64)
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	for key in ["normal", "hover", "pressed", "disabled", "focus"]:
		add_theme_stylebox_override(key, StyleBoxEmpty.new())
	var ring := Factory.color_rect(Color.WHITE)
	ring.name = "SkillArt"
	add_child(ring)
	Factory.set_anchors(ring, 0, 0, 1, 1)
	_badge = ShaderMaterial.new()
	_badge.shader = BADGE
	_badge.set_shader_parameter("skill_atlas", A.texture(ICONS))
	_animal_talk_art = A.texture(ANIMAL_TALK)
	_badge.set_shader_parameter("skill_portrait", _animal_talk_art)
	ring.material = _badge
	mouse_entered.connect(func(): _badge.set_shader_parameter("highlighted", not disabled))
	mouse_exited.connect(func(): _badge.set_shader_parameter("highlighted", false))

	var gem := Factory.panel(Color("151829"), P.C_MANA, 1)
	gem.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gem.position = Vector2(-3, 0)
	gem.size = Vector2(22, 20)
	add_child(gem)
	_cost = Factory.cjk_label("", P.CJK_12, P.C_BONE)
	_cost.name = "SkillCost"
	_cost.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_cost.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	gem.add_child(_cost)
	Factory.set_anchors(_cost, 0, 0, 1, 1)

	_name = Factory.cjk_label("", P.CJK_12, P.C_MENU_GOLD)
	_name.name = "SkillName"
	_name.position = Vector2(-33, 63)
	_name.size = Vector2(130, 19)
	_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_name.add_theme_color_override("font_outline_color", P.C_BG_DARK)
	_name.add_theme_constant_override("outline_size", 3)
	add_child(_name)

func display(player: Dictionary, skill: Dictionary, usable: bool) -> void:
	var title := str(skill.get("name", "英雄技能"))
	var cost := str(player.get("hero_power_cost", 0))
	var slot := 9 if title == "暗影之力" else int(HERO_SLOTS.get(player.get("hero_id", ""), 0))
	_badge.set_shader_parameter("cell", Vector2(slot % 4, floori(slot / 4.0)))
	_badge.set_shader_parameter("use_skill_portrait", _animal_talk_art != null and player.get("hero_id", "") == "hero_sylvan_ranger")
	_badge.set_shader_parameter("available", usable)
	if not usable:
		_badge.set_shader_parameter("highlighted", false)
	_cost.text = cost
	_name.text = title
	tooltip_text = "%s · %s\n%s" % [title, cost, skill.get("text", "")]
	disabled = not usable
