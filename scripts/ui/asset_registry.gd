extends RefCounted

## 阶段三素材唯一映射；v2 暗黑伪像素（holopix）优先，旧 v1 九宫格保留作描边与回退。
## 所有路径保持只读，视觉调制由 PxTheme 统一提供。

const P = preload("res://scripts/ui/px_theme.gd")
const Illustrations := preload("res://scripts/ui/card_illustrations.gd")

const HOLOPIX := "res://assets/ui/holopix/"
const DUEL_TABLE := HOLOPIX + "backgrounds/duel-table.png"
const MINION_PORTRAIT_ATLAS := HOLOPIX + "cards/minion-portraits.png"
const MINION_TRIBES := ["human", "undead", "elemental", "beast", "demon", "dragon", "naga", "god"]
const MENU_OBSERVATORY := HOLOPIX + "backgrounds/observatory-menu.png"
const HERO_PORTRAIT_ATLAS := HOLOPIX + "hero/selection-portraits.png"
const HERO_PORTRAIT_ORDER := [
	"hero_aoruilian", "hero_huangquan", "hero_hulatang", "hero_jisi",
	"hero_leien", "hero_leikesa", "hero_xiaoyan", "hero_zhukuli",
]
const BORDER_DIR := "res://assets/ui/borders/Default/Transparent center/"
const PANEL_DIR := "res://assets/ui/panels_9slice/"
const ICON_DIR := "res://assets/icons/png/Default (64px)/"
const CURSOR := "res://assets/cursor/tiles/tile_0000.png"

const QUALITY_BORDERS := {
	"basic": "panel-transparent-center-015.png",
	"common": "panel-transparent-center-001.png",
	"rare": "panel-transparent-center-003.png",
	"epic": "panel-transparent-center-018.png",
	"legendary": "panel-transparent-center-024.png",
}
## v2 卡框：1086×1448，中心透明，直接整体拉伸贴合卡面。
const CARD_FRAMES := {
	"basic": HOLOPIX + "cards/basic.png",
	"common": HOLOPIX + "cards/common.png",
	"rare": HOLOPIX + "cards/rare.png",
	"epic": HOLOPIX + "cards/epic.png",
	"legendary": HOLOPIX + "cards/legendary.png",
}
const CARD_BACK := HOLOPIX + "cards/back.png"
## v2 控件：按钮三态与主操作按钮。
const BUTTON_STATES := {
	"normal": HOLOPIX + "controls/button-normal.png",
	"hover": HOLOPIX + "controls/button-hover.png",
	"pressed": HOLOPIX + "controls/button-pressed.png",
	"disabled": HOLOPIX + "controls/button-normal.png",
}
const HERO_ART := {
	"portrait": HOLOPIX + "hero/portrait-frame.png",
	"attack": HOLOPIX + "hero/attack.png",
	"armor": HOLOPIX + "hero/armor.png",
	"health_slot": HOLOPIX + "hero/health-slot.png",
	"health_fill": HOLOPIX + "hero/health-fill.png",
}
const BACKGROUNDS := {
	"battle": HOLOPIX + "backgrounds/battle-board.png",
	"menu": HOLOPIX + "backgrounds/main-menu.png",
}
const DECOR := {
	"kill_coin": HOLOPIX + "controls/kill-coin.png",
	"title_strip": HOLOPIX + "controls/title-strip.png",
	"progress": HOLOPIX + "controls/progress.png",
	"results_banner": HOLOPIX + "panels/results-banner.png",
	"arrow_up": HOLOPIX + "controls/arrow-up.png",
}
const PANELS := {
	"normal": HOLOPIX + "panels/large.png",
	"dialog": HOLOPIX + "panels/dialog.png",
	"brown": PANEL_DIR + "Ancient/brown.png",
	"pressed": PANEL_DIR + "Ancient/grey_pressed.png",
	"inlay": PANEL_DIR + "Ancient/grey_inlay.png",
	"outline": PANEL_DIR + "Outline/red.png",
	"space": PANEL_DIR + "space.png",
}
const ICONS := {
	"attack": "sword.png",
	"health": "suit_hearts.png",
	"armor": "shield.png",
	"coin": "rhombus.png",
	"death": "skull.png",
	"fire": "fire.png",
	"smoke": "exploding.png",
	"card": "hand_card.png",
	"log": "notepad.png",
	"hero": "pawn.png",
	"minion": "pawns.png",
	"spell": "notepad.png",
	"stealth": "direction_n.png",
	"freeze": "hexagon.png",
	"charge": "direction_e.png",
	"rush": "direction_n.png",
	"taunt": "shield.png",
	"mana": "hexagon.png",
	"deck": "cards_stack.png",
	"discard": "cards_skull.png",
	"hand": "hand_card.png",
	# 职业占位符：英雄立绘到位前，头像内先填 Board Game Icons 职业符号。
	"class_neutral": "chess_pawn.png",
	"class_druid": "resource_wood.png",
	"class_hunter": "bow.png",
	"class_ranger": "bow.png",
	"class_mage": "book_open.png",
	"class_rogue": "hand.png",
	"class_warlock": "skull.png",
}
const TOKEN_ART := {
	"魂种": HOLOPIX + "tokens/soul-seed.png",
	"狼": HOLOPIX + "tokens/wolf.png",
	"小鬼": HOLOPIX + "tokens/imp.png",
}
const TOKEN_FALLBACK := {
	"魂种": "res://assets/cards/png/Pieces (White)/pieceWhite_single10.png",
	"狼": "res://assets/cards/png/Pieces (White)/pieceWhite_single02.png",
	"小鬼": "res://assets/cards/png/Pieces (Red)/pieceRed_single05.png",
}

static func texture(path: String) -> Texture2D:
	if path.is_empty() or not ResourceLoader.exists(path):
		return null
	return load(path) as Texture2D


static func hero_portrait(hero_id: String) -> Texture2D:
	var updated := texture(HOLOPIX + "hero/portraits/%s.png" % hero_id)
	if updated != null:
		return updated
	var index := HERO_PORTRAIT_ORDER.find(hero_id)
	if index < 0:
		return null
	var sheet := texture(HERO_PORTRAIT_ATLAS)
	if sheet == null:
		return null
	var cell := sheet.get_size() / Vector2(4, 2)
	var origin := Vector2(index % 4, floori(float(index) / 4.0)) * cell
	var portrait := AtlasTexture.new()
	portrait.atlas = sheet
	portrait.region = Rect2(origin + Vector2(2, 2), cell - Vector2(4, 4))
	portrait.filter_clip = true
	return portrait


static func card_illustration(card_id: String) -> Texture2D:
	return Illustrations.portrait(card_id)


static func minion_portrait(card: Dictionary) -> Texture2D:
	var illustration := card_illustration(str(card.get("card_id", "")))
	if illustration != null:
		return illustration
	var card_name := str(card.get("name", ""))
	if TOKEN_ART.has(card_name):
		var token := token_texture(card_name)
		if token != null:
			return token
	var sheet := texture(MINION_PORTRAIT_ATLAS)
	if sheet == null:
		return null
	var index := maxi(0, MINION_TRIBES.find(str(card.get("tribe", ""))))
	var cell := sheet.get_size() / Vector2(4, 2)
	var origin := Vector2(index % 4, floori(float(index) / 4.0)) * cell
	var portrait := AtlasTexture.new()
	portrait.atlas = sheet
	portrait.region = Rect2(origin + Vector2(2, 2), cell - Vector2(4, 4))
	portrait.filter_clip = true
	return portrait


static func is_precolored(tex: Texture2D) -> bool:
	## v2 素材自带暗黑配色，不能再按品质/面板色调制，否则会二次压暗。
	return tex != null and tex.resource_path.begins_with(HOLOPIX)


static func quality_border(rarity: String) -> Texture2D:
	## 旧 v1 透明中心描边：只用于选中/目标/可攻击高亮。
	var file: String = QUALITY_BORDERS.get(rarity, QUALITY_BORDERS["basic"])
	return texture(BORDER_DIR + file)


static func card_frame(rarity: String, card_type: String = "minion") -> Texture2D:
	if rarity == "legendary":
		var legendary := texture(HOLOPIX + "cards/legendary-%s-frame.png" % card_type)
		if legendary != null:
			return legendary
	if card_type in ["spell", "equipment"]:
		var specialized := texture(HOLOPIX + "cards/%s-frame.png" % card_type)
		if specialized != null:
			return specialized
	var path: String = CARD_FRAMES.get(rarity, CARD_FRAMES["basic"])
	return texture(path)


static func button_texture(state: String) -> Texture2D:
	var path: String = BUTTON_STATES.get(state, BUTTON_STATES["normal"])
	return texture(path)


static func hero_art(kind: String) -> Texture2D:
	if not HERO_ART.has(kind):
		return null
	return texture(HERO_ART[kind])


static func background(kind: String) -> Texture2D:
	if not BACKGROUNDS.has(kind):
		return null
	return texture(BACKGROUNDS[kind])


static func decor(kind: String) -> Texture2D:
	if not DECOR.has(kind):
		return null
	return texture(DECOR[kind])


static func panel_texture(kind: String) -> Texture2D:
	return texture(str(PANELS.get(kind, PANELS["normal"])))


static func icon(kind: String) -> Texture2D:
	return texture(ICON_DIR + ICONS.get(kind, ICONS["card"]))


static func class_icon(class_id: String) -> Texture2D:
	## 英雄头像占位：职业符号，未收录的职业退回中立。
	var key := "class_" + class_id
	if not ICONS.has(key):
		key = "class_neutral"
	return texture(ICON_DIR + ICONS[key])


static func token_texture(card_name: String) -> Texture2D:
	for key in TOKEN_ART:
		if card_name.contains(key):
			var art := texture(TOKEN_ART[key])
			if art != null:
				return art
			return texture(TOKEN_FALLBACK[key])
	return null


static func card_back() -> Texture2D:
	var art := texture(CARD_BACK)
	if art != null:
		return art
	var sheet := texture("res://assets/cards/spritesheets/playingCardBacks.png")
	if sheet == null:
		return null
	var atlas := AtlasTexture.new()
	atlas.atlas = sheet
	atlas.region = Rect2(0, 570, 140, 190)
	return atlas


static func audio(path: String) -> AudioStream:
	if ResourceLoader.exists(path):
		return load(path) as AudioStream
	return null
