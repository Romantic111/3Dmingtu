class_name YXUIThemeTests
extends RefCounted
## 视觉规范层测试：验证 PxTheme v2.0 调色板、品质五色框、字号8倍数、素材回退接口。
## 通过 preload 脚本类直接访问常量（autoload 仅为运行时 UI 使用）。


const ThemeScript = preload("res://scripts/ui/px_theme.gd")
const AssertScript = preload("res://tests/assert.gd")


func run() -> int:
	var a = AssertScript.new()

	# 像素单位与字号均为 8 的倍数（PX 为 4，规范固定）。
	a.equal(ThemeScript.PX, 4, "像素单位为 4")
	for size in [ThemeScript.FS_8, ThemeScript.FS_16, ThemeScript.FS_24, ThemeScript.FS_32, ThemeScript.FS_48]:
		a.check(size > 0 and size % 8 == 0, "字号 %d 为 8 的倍数" % size)

	# 调色板关键色（骨白文字、暗底、血红、三色辉光）。
	a.equal(ThemeScript.C_BG, Color("12100e"), "面板底色为暗黑棕黑")
	a.equal(ThemeScript.C_BONE, Color("d8cfc0"), "主文字为骨白而非纯白")
	a.equal(ThemeScript.C_BLOOD, Color("a81212"), "生命色为血红")
	a.equal(ThemeScript.C_EMBER, Color("d45500"), "火焰橙辉光正确")
	a.equal(ThemeScript.C_SOUL, Color("3a6b35"), "灵魂绿辉光正确")

	# 品质五色框。
	a.equal(ThemeScript.quality_color("basic"), Color("4a4a4a"), "基础=暗铁灰")
	a.equal(ThemeScript.quality_color("common"), Color("8a8a8a"), "普通=白银")
	a.equal(ThemeScript.quality_color("rare"), Color("3a5a78"), "稀有=寒铁蓝")
	a.equal(ThemeScript.quality_color("epic"), Color("5a2a6b"), "史诗=邪紫")
	a.equal(ThemeScript.quality_color("legendary"), Color("8a6a20"), "传说=熔金")
	a.equal(ThemeScript.quality_color("unknown"), Color("4a4a4a"), "未知品质回退基础灰")

	# 辉光仅橙/绿/透明三态（禁止蓝紫霓虹）。
	a.equal(ThemeScript.quality_glow("epic"), ThemeScript.C_SOUL, "史诗灵魂绿微光")
	a.equal(ThemeScript.quality_glow("legendary"), ThemeScript.C_EMBER, "传说火焰橙辉光")
	a.check(ThemeScript.quality_glow("common").a == 0, "普通品质无辉光")
	a.check(ThemeScript.quality_glow("rare").a == 0, "稀有品质无辉光")

	# 素材位接口：本期无资源，加载返回 null，UI 走色块回退。
	var theme = ThemeScript.new()
	a.check(theme.load_texture(ThemeScript.ASSET_CARD_BACK) == null, "缺失素材返回 null（色块回退）")
	a.check(not theme.has_asset(ThemeScript.ASSET_FONT_GOTHIC), "缺失字体接口正确报告")

	# 硬切帧常量存在且无缓动时长。
	a.check(ThemeScript.FRAME_DRAW > 0 and ThemeScript.FRAME_PRESS == 0, "抽牌有硬切帧、按钮按压为零补间")
	a.equal(ThemeScript.PRESS_OFFSET, 2, "按钮按下位移 2px")

	return a.finish()
