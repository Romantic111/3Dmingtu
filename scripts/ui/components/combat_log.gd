extends VBoxContainer
## 只读战斗日志列表；原始日志保持不变，仅在显示层翻译。

const Factory = preload("res://scripts/ui/ui_factory.gd")
const P = preload("res://scripts/ui/px_theme.gd")
const LogLocalization = preload("res://scripts/ui/log_localization.gd")

var untranslated_count: int = 0


func render_entries(entries: Array, catalog: Dictionary = {}, hero_names: Array = [], notices: Array = []) -> void:
	Factory.clear_children(self)
	untranslated_count = 0
	var instances := LogLocalization.build_name_index(entries, catalog)
	var tail := entries.slice(max(0, entries.size() - 10))
	for entry in entries:
		if not entry is Dictionary:
			continue
		var localized := LogLocalization.localize_entry(entry, catalog, hero_names, instances)
		untranslated_count += localized["untranslated"].size()
		if not entry in tail:
			continue
		var label := Factory.cjk_label(str(localized["text"]), P.CJK_12, P.C_BONE_DIM)
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		add_child(label)
	for notice in notices:
		var notice_label := Factory.cjk_label(str(notice), P.CJK_12, P.C_GOLD)
		notice_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		notice_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		add_child(notice_label)
