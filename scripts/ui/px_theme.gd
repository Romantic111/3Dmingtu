extends Node
## 《异学命途》暗黑像素风视觉规范集中定义（v2.0 · 类暗黑破坏神）。
## 依据：docs/ui_visual_spec_v2.md（SKILL.md）与 docs/ui_reference_pack.md。
## 用途：颜色/字号/像素单位/动画帧全部集中于此，禁止散落硬编码。
## 阶段三接入真实素材；旧常量保留供冻结测试与回退组件使用。
##
## 注意：本文件属于 UI 层，允许引用 Node（autoload）。规则引擎目录仍禁止任何 UI 引用。

# ---- 像素单位与字号（8 的倍数）----
const PX: int = 4
const FS_8: int = 8
const FS_16: int = 16
const FS_24: int = 24
const FS_32: int = 32
const FS_48: int = 48
# Zpix 正文只用 12/24/36；英文标题与数字仍按 8 的倍数。
const CJK_12: int = 12
const CJK_24: int = 24
const CJK_36: int = 36
const FONT_CJK := "res://assets/fonts/Fusion_Pixel/fusion-pixel-12px-proportional-zh_hans.ttf"
const FONT_TITLE := "res://assets/fonts/Germania_One/GermaniaOne-Regular.ttf"
const FONT_NUMBER := "res://assets/fonts/IM_Fell_English/IMFellEnglish-Regular.ttf"
# 文字安全区：控件内文字与装饰边框之间的最小内距（像素）。
# 水平 12px：按钮/面板的九宫格亮边宽度；垂直 8px：上下铭牌压边厚度。
const TEXT_SAFE_X: int = 12
const TEXT_SAFE_Y: int = 8
const C_HEALTH_BRIGHT := Color("d42020")
const C_PARCHMENT := Color("1a1512")
const TINT_PANEL := Color(0.22, 0.20, 0.18, 1.0)
const TINT_ICON := Color(0.65, 0.62, 0.58, 1.0)
const DIM_DISABLED := Color(0.16, 0.15, 0.14, 1.0)

# ---- 调色板（SKILL.md §4）----
const C_BG := Color("12100e")        # 面板底色（近黑暗棕）
const C_BG_DARK := Color("0a0908")   # 最深底
const C_IRON := Color("3a3430")      # 浮雕亮线
const C_IRON_DARK := Color("211d1a") # 金属暗部
const C_BLOOD := Color("a81212")     # 生命/危险
const C_BLOOD_DK := Color("6b0f0f")  # 血槽底
const C_EMBER := Color("d45500")     # 火焰橙/传说
const C_SOUL := Color("3a6b35")      # 灵魂绿（亡灵/史诗微光）
const C_COIN := Color("6b2a8b")      # 杀币紫晶
const C_MENU_PANEL := Color(0.103, 0.079, 0.069, 0.94)
const C_MENU_SURFACE := Color("2c231e")
const C_MENU_HOVER := Color("3d2b1e")
const C_MENU_LINE := Color("74513b")
const C_MENU_GOLD := Color("ddb685")
const C_MENU_SUBTLE := Color("b4a292")
const C_MENU_DANGER := Color("ef9e85")
const C_GOLD := Color("8a6a20")      # 暗金
const C_BONE := Color("d8cfc0")      # 骨白（主要文字）
const C_BONE_DIM := Color("8a8276")  # 弱化骨白（次要文字）
const C_ATTACK_READY := Color("63b34e") # 可攻击功能指示绿（用户任务 D 豁免）
const C_ICE := Color("d8cfc0")       # 冻结冰晶的骨白色

# ---- 品质五色框（SKILL.md §2.2）----
const QUALITY_BASIC := Color("4a4a4a")   # 基础：暗铁灰
const QUALITY_COMMON := Color("8a8a8a")  # 普通：白银
const QUALITY_RARE := Color("3a5a78")    # 稀有：寒铁蓝
const QUALITY_EPIC := Color("5a2a6b")    # 史诗：邪紫（+灵魂绿微光内描边）
const QUALITY_LEGEND := Color("8a6a20")  # 传说：熔金（+内缘橙 #d45500 火焰）

# ---- 杀币/状态色 ----
const C_COIN_TEMP_RING := C_SOUL        # 临时杀币外绕灵魂绿圈
const C_HEALTH_LOW := Color("d45500")   # 低血(<25%)闪橙
const C_MANA := Color("4a6fa5")         # 法力水晶冷蓝（右下角）

# ---- 动画帧（硬切帧为主，禁用缓动）----
const FRAME_DRAW: float = 0.08      # 抽牌 3 帧跳格
const FRAME_ATTACK: float = 0.06    # 攻击抖动 2-4 帧
const FRAME_DEATH: float = 0.10     # 死亡 4 帧
const FRAME_PRESS: float = 0.0      # 按钮按压：硬切位移 2px，无补间
const PRESS_OFFSET: int = 2         # 按钮按下位移像素

# ---- 旧占位素材路径（保留给冻结回退测试；新素材见 asset_registry.gd）----
const ASSET_CARD_BACK := "res://assets/ui/card_back.png"
const ASSET_FRAME_Border := "res://assets/ui/iron_frame.png"
const ASSET_FONT_GOTHIC := "res://assets/fonts/gothic_title.ttf"
const ASSET_FONT_CJK := "res://assets/fonts/zpix.ttf"
const ASSET_FX_FIRE := "res://assets/fx/fire_2frame.png"
const ASSET_FX_SOUL := "res://assets/fx/soul_smoke.png"

var _texture_cache: Dictionary = {}


static func quality_color(rarity: String) -> Color:
	## 按品质返回框色；未知品质回退基础灰。
	match rarity:
		"basic":
			return QUALITY_BASIC
		"common":
			return QUALITY_COMMON
		"rare":
			return QUALITY_RARE
		"epic":
			return QUALITY_EPIC
		"legendary":
			return QUALITY_LEGEND
		_:
			return QUALITY_BASIC


static func quality_glow(rarity: String) -> Color:
	## 品质的辉光内描边色；无辉光返回透明。仅允许橙/绿两色（SKILL.md 铁律1）。
	match rarity:
		"epic":
			return C_SOUL
		"legendary":
			return C_EMBER
		_:
			return Color(1, 1, 1, 0)


func load_texture(path: String) -> Texture2D:
	## 素材位加载接口：文件不存在返回 null，UI 层据此回退到色块+文字。
	if _texture_cache.has(path):
		return _texture_cache[path] as Texture2D
	var tex: Texture2D = null
	if ResourceLoader.exists(path):
		tex = load(path) as Texture2D
	_texture_cache[path] = tex
	return tex


func has_asset(path: String) -> bool:
	## 供旧占位路径判断是否走色块回退；新素材由 asset_registry.gd 加载。
	return load_texture(path) != null
