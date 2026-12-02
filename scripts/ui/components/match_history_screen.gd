extends Control
## 历史战绩、总胜率与分英雄胜率查看界面（暗黑像素风）。

signal return_requested

const Factory = preload("res://scripts/ui/ui_factory.gd")
const A = preload("res://scripts/ui/asset_registry.gd")
const P = preload("res://scripts/ui/px_theme.gd")

const MODE_LABELS := {
	"ai": "人机对战",
	"matchmaking": "匹配对战",
	"room": "开房间",
	"local": "本地对战",
}


func setup(history_service: RefCounted, username: String, nickname: String) -> void:
	Factory.clear_children(self)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var background := Factory.background("menu")
	add_child(background)
	Factory.set_anchors(background, 0, 0, 1, 1)
	var shade := Factory.color_rect(Color(0.03, 0.02, 0.02, 0.56))
	add_child(shade)
	Factory.set_anchors(shade, 0, 0, 1, 1)

	var title := Factory.cjk_label("历史战绩", P.CJK_36, P.C_BONE)
	title.position = Vector2(52, 22)
	add_child(title)
	var player_display := nickname if not nickname.is_empty() else "访客"
	var subtitle := Factory.cjk_label("玩家：%s  ·  总胜率与各英雄胜率统计" % player_display, P.CJK_12, P.C_MENU_SUBTLE)
	subtitle.position = Vector2(54, 74)
	add_child(subtitle)

	var back_btn := Factory.menu_button("返回主菜单", Vector2(168, 42))
	back_btn.name = "HistoryBackButton"
	back_btn.position = Vector2(1060, 32)
	back_btn.pressed.connect(func(): return_requested.emit())
	add_child(back_btn)

	var summary: Dictionary = history_service.get_summary(username) if history_service != null else {}
	var hero_stats: Array = history_service.get_hero_stats(username) if history_service != null else []
	var records: Array = history_service.get_records(username, 50) if history_service != null else []

	_build_summary_bar(summary, hero_stats)
	_build_hero_stats_panel(hero_stats)
	_build_records_panel(records)


func _build_summary_bar(summary: Dictionary, hero_stats: Array) -> void:
	var bar := HBoxContainer.new()
	bar.name = "SummaryBar"
	bar.add_theme_constant_override("separation", 14)
	Factory.set_anchors(bar, 0.04, 0.145, 0.96, 0.275)
	add_child(bar)

	var total := int(summary.get("total", 0))
	var wins := int(summary.get("wins", 0))
	var losses := int(summary.get("losses", 0))
	var draws := int(summary.get("draws", 0))
	var win_rate := float(summary.get("win_rate", 0.0))
	var fav_text := "—"
	if not hero_stats.is_empty():
		var top: Dictionary = hero_stats[0]
		fav_text = "%s（%.1f%%）" % [str(top.get("hero_name", "")), float(top.get("win_rate", 0.0))]

	var rate_color := P.C_MENU_GOLD if win_rate >= 50.0 else (P.C_MENU_SUBTLE if total == 0 else P.C_MENU_DANGER)
	bar.add_child(_stat_card("TotalMatchesCard", "总场次", "%d 场" % total, P.C_BONE))
	bar.add_child(_stat_card("RecordSplitCard", "胜 / 负 / 平", "%d 胜  %d 负  %d 平" % [wins, losses, draws], P.C_BONE))
	bar.add_child(_stat_card("WinRateCard", "总胜率", ("%.1f%%" % win_rate) if total > 0 else "0.0%", rate_color))
	bar.add_child(_stat_card("FavoriteHeroCard", "常用英雄", fav_text, P.C_MENU_GOLD))


func _stat_card(node_name: String, label_text: String, value_text: String, value_color: Color) -> Panel:
	var card := Factory.menu_panel()
	card.name = node_name
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var vbox := VBoxContainer.new()
	vbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	vbox.offset_left = 16
	vbox.offset_top = 12
	vbox.offset_right = -16
	vbox.offset_bottom = -12
	vbox.add_theme_constant_override("separation", 6)
	card.add_child(vbox)
	vbox.add_child(Factory.cjk_label(label_text, P.CJK_12, P.C_MENU_SUBTLE))
	var value := Factory.cjk_label(value_text, P.CJK_24, value_color)
	value.name = "StatValue"
	vbox.add_child(value)
	return card


func _build_hero_stats_panel(hero_stats: Array) -> void:
	var panel := Factory.menu_panel()
	panel.name = "HeroStatsPanel"
	Factory.set_anchors(panel, 0.04, 0.30, 0.48, 0.94)
	add_child(panel)

	var heading := Factory.cjk_label("分英雄胜率", P.CJK_24, P.C_MENU_GOLD)
	heading.position = Vector2(20, 14)
	panel.add_child(heading)

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	Factory.set_anchors(scroll, 0.035, 0.13, 0.965, 0.96)
	panel.add_child(scroll)

	var list := VBoxContainer.new()
	list.name = "HeroStatsList"
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 10)
	scroll.add_child(list)

	if hero_stats.is_empty():
		list.add_child(Factory.cjk_label("暂无英雄对战数据", P.CJK_12, P.C_MENU_SUBTLE))
		return

	for stat in hero_stats:
		var row_panel := Factory.menu_panel()
		row_panel.custom_minimum_size = Vector2(0, 68)
		list.add_child(row_panel)

		var hbox := HBoxContainer.new()
		hbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		hbox.offset_left = 10
		hbox.offset_top = 8
		hbox.offset_right = -12
		hbox.offset_bottom = -8
		hbox.add_theme_constant_override("separation", 12)
		row_panel.add_child(hbox)

		var portrait := Factory.hero_portrait(str(stat.get("hero_id", "")), Vector2(46, 46))
		hbox.add_child(portrait)

		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.add_theme_constant_override("separation", 4)
		hbox.add_child(info)

		var top_line := HBoxContainer.new()
		info.add_child(top_line)
		var name_lbl := Factory.cjk_label(str(stat.get("hero_name", "")), P.CJK_12, P.C_BONE)
		name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		top_line.add_child(name_lbl)
		var rate := float(stat.get("win_rate", 0.0))
		var rate_lbl := Factory.cjk_label("%.1f%%" % rate, P.CJK_12, P.C_MENU_GOLD if rate >= 50.0 else P.C_MENU_DANGER)
		top_line.add_child(rate_lbl)

		var detail_text := "共 %d 场 · %d 胜 %d 负%s" % [
			int(stat.get("total", 0)),
			int(stat.get("wins", 0)),
			int(stat.get("losses", 0)),
			(" %d 平" % int(stat.get("draws", 0))) if int(stat.get("draws", 0)) > 0 else "",
		]
		info.add_child(Factory.cjk_label(detail_text, P.CJK_12, P.C_MENU_SUBTLE))

		var bar_bg := Factory.color_rect(Color(P.C_MENU_LINE, 0.45))
		bar_bg.custom_minimum_size = Vector2(0, 6)
		info.add_child(bar_bg)
		var bar_fill := Factory.color_rect(P.C_MENU_GOLD if rate >= 50.0 else P.C_BLOOD)
		Factory.set_anchors(bar_fill, 0.0, 0.0, clampf(rate / 100.0, 0.0, 1.0), 1.0)
		bar_bg.add_child(bar_fill)


func _build_records_panel(records: Array) -> void:
	var panel := Factory.menu_panel()
	panel.name = "MatchRecordsPanel"
	Factory.set_anchors(panel, 0.50, 0.30, 0.96, 0.94)
	add_child(panel)

	var heading := Factory.cjk_label("最近对局记录", P.CJK_24, P.C_MENU_GOLD)
	heading.position = Vector2(20, 14)
	panel.add_child(heading)

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	Factory.set_anchors(scroll, 0.035, 0.13, 0.965, 0.96)
	panel.add_child(scroll)

	var list := VBoxContainer.new()
	list.name = "MatchRecordsList"
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 8)
	scroll.add_child(list)

	if records.is_empty():
		list.add_child(Factory.cjk_label("暂无历史战绩，完成一局对战后将自动记录", P.CJK_12, P.C_MENU_SUBTLE))
		return

	for rec in records:
		if not rec is Dictionary:
			continue
		var row_panel := Factory.menu_panel()
		row_panel.custom_minimum_size = Vector2(0, 56)
		list.add_child(row_panel)

		var hbox := HBoxContainer.new()
		hbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		hbox.offset_left = 12
		hbox.offset_right = -12
		hbox.add_theme_constant_override("separation", 12)
		hbox.alignment = BoxContainer.ALIGNMENT_CENTER
		row_panel.add_child(hbox)

		var res := str(rec.get("result", "draw"))
		var res_text := "胜" if res == "win" else ("负" if res == "loss" else "平")
		var res_color := P.C_ATTACK_READY if res == "win" else (P.C_MENU_DANGER if res == "loss" else P.C_MENU_GOLD)
		var badge := Factory.cjk_label("[%s]" % res_text, P.CJK_24, res_color)
		badge.custom_minimum_size = Vector2(46, 0)
		hbox.add_child(badge)

		var mid := VBoxContainer.new()
		mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mid.add_theme_constant_override("separation", 2)
		hbox.add_child(mid)

		var matchup := "%s  vs  %s" % [str(rec.get("player_hero_name", "")), str(rec.get("opponent_hero_name", ""))]
		mid.add_child(Factory.cjk_label(matchup, P.CJK_12, P.C_BONE))
		var mode_name := str(MODE_LABELS.get(str(rec.get("mode", "local")), "对战"))
		var meta := "%s · %d 回合 · %s" % [mode_name, int(rec.get("turns", 0)), str(rec.get("timestamp", ""))]
		mid.add_child(Factory.cjk_label(meta, P.CJK_12, P.C_MENU_SUBTLE))
