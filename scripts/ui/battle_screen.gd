extends Control
## 对战界面（阶段三）：暗黑像素风成品 UI，保留热座交互契约。

signal return_requested
signal match_finished(summary: Dictionary)
## 硬性契约：本界面绝不触碰 GameState；只读 MatchController.get_view() 快照渲染，
## 所有操作通过 issue_command 发出，刷新通过 subscribe 事件驱动。
## 功能：手牌区 / 战场 10 位 / 英雄区 / 牌库弃牌计数 / 发现抉择弹窗 / 目标高亮 /
##       日志面板 / 结束回合 / 投降 / 热座交接遮罩。

const Factory = preload("res://scripts/ui/ui_factory.gd")
const A = preload("res://scripts/ui/asset_registry.gd")
const P := preload("res://scripts/ui/px_theme.gd")
const HeroSkillButton = preload("res://scripts/ui/components/hero_skill_button.gd")
const HeroPanelView = preload("res://scripts/ui/components/hero_panel.gd")
const BoardSlotView = preload("res://scripts/ui/components/board_slot.gd")
const CardView = preload("res://scripts/ui/components/card_view.gd")
const PendingModalView = preload("res://scripts/ui/components/pending_modal.gd")
const HandoffOverlayView = preload("res://scripts/ui/components/handoff_overlay.gd")
const CombatLogView = preload("res://scripts/ui/components/combat_log.gd")
const HardCutFx = preload("res://scripts/ui/hard_cut_fx.gd")
const LogLocalization = preload("res://scripts/ui/log_localization.gd")
const DatabaseScript = preload("res://scripts/data/card_database.gd")
const HandAreaView = preload("res://scripts/ui/components/hand_area.gd")
const CardTooltipView = preload("res://scripts/ui/components/card_tooltip.gd")
const DetailOverlayView = preload("res://scripts/ui/components/detail_overlay.gd")
const AttackStatus = preload("res://scripts/ui/attack_status.gd")
const ScreenImpact = preload("res://scripts/ui/screen_impact.gd")
const EffectFormatter = preload("res://scripts/ui/effect_formatter.gd")
const AiStrategy = preload("res://scripts/ai/ai_strategy.gd")
const AiTuning = preload("res://scripts/ai/ai_tuning.gd")
const T = preload("res://scripts/ui/interaction_tuning.gd")

## 两排槽位共用同一组横坐标，确保对位效果与画面一致。
const SLOT_START_X := 0.044
const SLOT_STEP_X := 0.076
const SLOT_TOP_Y := [0.425, 0.211]
const SLOT_W_RATIO := 0.074
const SLOT_H_RATIO := 0.132
const SPELL_DROP_ZONE := Rect2(0.04, 0.20, 0.76, 0.37)

var _controller: YXMatchController = null
var _database: YXCardDatabase = null
var _local_seat: int = -1
var _match_recorded: bool = false
var _view: Dictionary = {}
var _selected_hand_instance: int = -1   # 选中的手牌（待召唤/施法）
var _selected_attacker_instance: int = -1  # 选中的攻击者
var _hover_attacker_instance: int = -1
var _legal_targets: Dictionary = {}     # "hero:<player>" / "minion:<instance_id>" -> 目标描述
var _pending_play_slot: int = -1
var _hero_power_selecting: bool = false
var _star_prayer_selecting: bool = false
var _drag_targeting_armed: bool = false
var _incoming_draw_ids: Array[int] = []
var _attacked_instances: Dictionary = {}
var _hero_power_uses: Dictionary = {}

# 区域节点引用
var _board_nodes: Dictionary = {}       # "p0_s0".."p1_s9" -> Panel
var _hand_box: Control = null
var _hand_panel: Panel = null
var _log_box: VBoxContainer = null
var _untranslated_label: Label = null
var _log_catalog: Dictionary = {}
var _status_label: Label = null
var _feedback_label: Label = null
var _skill_buttons: Array[Button] = []
var _end_button: Button
var _cancel_button: Button
var _overlay: Control = null
var _pending_box: VBoxContainer = null
var _fx: Node = null
var _pending_shade: ColorRect = null
var _detail_overlay: Control = null
var _hand_tooltip: PanelContainer = null
var _camera: Camera2D = null
var _impact: Node = null
var _mana_box: Control = null
var _count_boxes: Dictionary = {}       # side -> {"deck": Label, "discard": Label, "hand": Label}

# 人机对战：AI 座位、策略实例与演出节奏。
var _ai_slots: Array[int] = []
var _ai_strategies: Dictionary = {}
var _ai_running: bool = false
var _ai_delay_min: float = AiTuning.ACTION_DELAY_MIN
var _ai_delay_max: float = AiTuning.ACTION_DELAY_MAX
var _ai_notice_lines: Array[String] = []
var _ai_idle_streak: int = 0
var _ai_turn_action_count: int = 0


func setup(
	controller: YXMatchController,
	database: YXCardDatabase = null,
	ai_slots: Array = [],
	ai_delay: float = -1.0,
	local_seat: int = -1
) -> void:
	_controller = controller
	_local_seat = local_seat
	_match_recorded = false
	if database == null:
		database = DatabaseScript.load_from_path("res://data/card_library_v0.1.2.json")
	_database = database
	_ai_slots.clear()
	for raw_slot in ai_slots:
		var slot := int(raw_slot)
		if slot >= 0 and slot < 2 and not _ai_slots.has(slot):
			_ai_slots.append(slot)
	_ai_strategies.clear()
	for slot in _ai_slots:
		_ai_strategies[slot] = AiStrategy.new(slot, _database)
	if ai_delay >= 0.0:
		_ai_delay_min = ai_delay
		_ai_delay_max = ai_delay
	_log_catalog = LogLocalization.catalog_from_database(database)
	_controller.subscribe(_on_engine_event)
	_build_layout()
	_refresh(_controller.get_active_view())
	call_deferred("_maybe_run_ai")


func _exit_tree() -> void:
	if _controller != null:
		_controller.unsubscribe(_on_engine_event)


func _build_layout() -> void:
	Factory.clear_children(self)
	_skill_buttons.clear()
	_camera = Camera2D.new()
	_camera.name = "BattleCamera"
	_camera.position = get_viewport_rect().size * 0.5
	_camera.enabled = true
	add_child(_camera)
	_impact = ScreenImpact.new()
	_impact.camera = _camera
	add_child(_impact)
	var background := Factory.background("battle")
	var table_art := A.texture(A.DUEL_TABLE)
	if table_art != null:
		var image_size := table_art.get_size()
		var art_half := image_size.y * 0.5
		var upper := AtlasTexture.new()
		upper.atlas = table_art
		upper.region = Rect2(0, 0, image_size.x, art_half)
		background.texture = upper
		Factory.set_anchors(background, 0, 0, 1, 0.39)
		add_child(background)
		var lower := AtlasTexture.new()
		lower.atlas = table_art
		lower.region = Rect2(0, art_half, image_size.x, image_size.y - art_half)
		var lower_background := Factory.background("battle")
		lower_background.texture = lower
		Factory.set_anchors(lower_background, 0, 0.39, 1, 1)
		add_child(lower_background)
	else:
		Factory.set_anchors(background, 0, 0, 1, 1)
		add_child(background)
	var shade := Factory.color_rect(Color(0, 0, 0, 0.24))
	Factory.set_anchors(shade, 0, 0, 1, 1)
	add_child(shade)

	var status := Factory.menu_panel()
	add_child(status)
	Factory.set_anchors(status, 0.033, 0.035, 0.31, 0.095)
	_status_label = Factory.display_label("", P.CJK_12, P.C_MENU_GOLD)
	_status_label.position = Vector2(12, 12)
	status.add_child(_status_label)

	_enemy_hero()
	_board_row(1)
	_board_row(0)
	_player_hero()
	_build_counts(1, self, 0.565, 0.05, 0.61, 0.14)
	_build_counts(0, self, 0.565, 0.585, 0.61, 0.645)

	var hand_panel := Factory.menu_panel()
	Factory.set_anchors(hand_panel, 0.04, 0.745, 0.81, 0.988)
	add_child(hand_panel)
	_hand_panel = hand_panel
	_hand_box = HandAreaView.new()
	_hand_box.name = "HandArea"
	Factory.set_anchors(_hand_box, 0.01, 0.01, 0.99, 0.985)
	hand_panel.add_child(_hand_box)
	_hand_box.card_clicked.connect(_on_hand_click)
	_hand_box.card_drag_started.connect(_on_hand_drag_started)
	_hand_box.card_drag_moved.connect(_on_hand_drag_moved)
	_hand_box.card_drag_ended.connect(_on_hand_drag_ended)
	_hand_box.card_detail_requested.connect(_on_hand_detail_requested)
	_hand_box.card_detail_released.connect(_on_hand_detail_released)
	_hand_box.card_hover_started.connect(_on_hand_hover_started)
	_hand_box.card_hover_ended.connect(_on_hand_hover_ended)
	_hand_box.card_landed.connect(func(_iid: int): _impact.shake())
	_hand_box.played_card_landed.connect(_on_played_card_landed)
	var feedback := Factory.menu_panel()
	add_child(feedback)
	Factory.set_anchors(feedback, 0.044, 0.361, 0.799, 0.416)
	_feedback_label = Factory.cjk_label("", P.CJK_12, P.C_MENU_SUBTLE)
	_feedback_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_feedback_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	feedback.add_child(_feedback_label)
	Factory.set_anchors(_feedback_label, 0, 0, 1, 1)

	var side := Factory.menu_panel()
	Factory.set_anchors(side, 0.829, 0.035, 0.984, 0.985)
	add_child(side)
	_end_button = Factory.menu_button("结束回合", Vector2(0, 48))
	_end_button.name = "EndTurnButton"
	_end_button.add_theme_font_size_override("font_size", P.CJK_24)
	Factory.set_menu_selected(_end_button, true)
	_end_button.pressed.connect(_on_end_turn)
	side.add_child(_end_button)
	Factory.set_anchors(_end_button, 0.06, 0.018, 0.94, 0.092)
	_cancel_button = Factory.menu_button("取消选择 · Esc", Vector2(0, 34))
	_cancel_button.name = "CancelSelectionButton"
	_cancel_button.pressed.connect(_cancel_selection)
	side.add_child(_cancel_button)
	Factory.set_anchors(_cancel_button, 0.06, 0.107, 0.94, 0.165)
	var surrender_btn := Factory.menu_button("投降", Vector2(0, 34))
	surrender_btn.name = "SurrenderButton"
	surrender_btn.pressed.connect(_on_surrender)
	side.add_child(surrender_btn)
	Factory.set_anchors(surrender_btn, 0.06, 0.914, 0.94, 0.975)

	for side_index in 2:
		var skill_btn := HeroSkillButton.new()
		skill_btn.name = "SkillButton" if side_index == 0 else "OpponentSkillButton"
		add_child(skill_btn)
		var center_y := 0.65035 if side_index == 0 else 0.11135
		Factory.set_anchors(skill_btn, 0.512, center_y, 0.512, center_y)
		skill_btn.offset_left = -32
		skill_btn.offset_top = -32
		skill_btn.offset_right = 32
		skill_btn.offset_bottom = 32
		if side_index == 0:
			skill_btn.pressed.connect(_on_hero_power)
		_skill_buttons.append(skill_btn)
	_build_mana()

	var log_toggle := Factory.menu_button("战斗日志  ＋", Vector2(0, 34))
	log_toggle.name = "CombatLogToggle"
	side.add_child(log_toggle)
	Factory.set_anchors(log_toggle, 0.06, 0.198, 0.94, 0.251)
	_untranslated_label = Factory.cjk_label("", P.CJK_12, P.C_MENU_SUBTLE)
	_untranslated_label.name = "UntranslatedCount"
	_untranslated_label.hide()
	side.add_child(_untranslated_label)
	var log_scroll := ScrollContainer.new()
	log_scroll.name = "CombatLogScroll"
	log_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	log_scroll.hide()
	side.add_child(log_scroll)
	Factory.set_anchors(log_scroll, 0.07, 0.273, 0.93, 0.894)
	_log_box = CombatLogView.new()
	_log_box.name = "CombatLog"
	_log_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	log_scroll.add_child(_log_box)
	log_toggle.pressed.connect(func():
		log_scroll.visible = not log_scroll.visible
		log_toggle.text = "战斗日志  －" if log_scroll.visible else "战斗日志  ＋")

	_pending_shade = Factory.color_rect(Color(0, 0, 0, 0.50))
	Factory.set_anchors(_pending_shade, 0, 0, 1, 1)
	_pending_shade.z_index = 250
	_pending_shade.mouse_filter = Control.MOUSE_FILTER_STOP
	_pending_shade.visible = false
	add_child(_pending_shade)
	var pending_panel := PendingModalView.new()
	Factory.set_anchors(pending_panel, 0.18, 0.16, 0.82, 0.84)
	pending_panel.name = "PendingPanel"
	pending_panel.z_index = 300
	pending_panel.visible = false
	add_child(pending_panel)
	pending_panel.build()
	_pending_box = pending_panel.contents
	pending_panel.discover_selected.connect(_on_discover_pick)
	pending_panel.choice_selected.connect(_on_choice_pick)
	pending_panel.private_choice_ready.connect(_reveal_private_choice)
	pending_panel.star_selected.connect(_on_star_prayer_pick)
	pending_panel.opening_action.connect(func(command: Dictionary):
		command["player"] = int(_view.get("active_index", 0))
		var result := _controller.issue_command(command)
		if not bool(result.get("ok", false)):
			_set_feedback(str(result.get("reason", "操作失败")), true))

	_overlay = HandoffOverlayView.new()
	_overlay.name = "HandoffOverlay"
	_overlay.z_index = 400
	Factory.set_anchors(_overlay, 0, 0, 1, 1)
	_overlay.visible = false
	add_child(_overlay)
	_overlay.acknowledged.connect(_on_acknowledge_handoff)
	_overlay.return_requested.connect(func(): return_requested.emit())
	_fx = HardCutFx.new()
	add_child(_fx)
	_detail_overlay = DetailOverlayView.new()
	_detail_overlay.name = "DetailOverlay"
	Factory.set_anchors(_detail_overlay, 0, 0, 1, 1)
	add_child(_detail_overlay)
	_detail_overlay.closed.connect(func(): _hand_box.clear_detail_suspension())
	_hand_tooltip = CardTooltipView.new()
	add_child(_hand_tooltip)


func _enemy_hero() -> void:
	## 对手卡固定在上半场。
	var panel := HeroPanelView.new()
	Factory.set_anchors(panel, 0.371, 0.028, 0.4695, 0.1947)
	panel.name = "HeroPanel1"
	panel.gui_input.connect(func(event: InputEvent):
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			_on_hero_click(1))
	panel.detail_requested.connect(_on_hero_detail_requested)
	panel.detail_released.connect(func(): _detail_overlay.close())
	add_child(panel)


func _player_hero() -> void:
	## 当前座位的英雄卡固定在手牌上方。
	var panel := HeroPanelView.new()
	Factory.set_anchors(panel, 0.371, 0.567, 0.4695, 0.7337)
	panel.name = "HeroPanel0"
	panel.gui_input.connect(func(event: InputEvent):
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			_on_hero_click(0))
	panel.detail_requested.connect(_on_hero_detail_requested)
	panel.detail_released.connect(func(): _detail_overlay.close())
	add_child(panel)


func _board_row(side: int) -> void:
	## 战场 10 位贴背景石拱：side 0=当前玩家(下)，1=对手(上)，座位随交接轮换。
	var row := Control.new()
	row.name = "BoardRow%d" % side
	row.set_anchors_preset(Control.PRESET_FULL_RECT, false)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(row)
	var top: float = float(SLOT_TOP_Y[side])
	for slot in YXPlayerState.BATTLEFIELD_SLOTS:
		var cell := BoardSlotView.new()
		cell.setup_slot(slot)
		cell.name = "cell_%d" % slot
		var left := SLOT_START_X + float(slot) * SLOT_STEP_X
		Factory.set_anchors(cell, left, top, left + SLOT_W_RATIO, top + SLOT_H_RATIO)
		row.add_child(cell)
		_board_nodes["p%d_s%d" % [side, slot]] = cell
		# 下方点击位召唤或选择友方目标；上方点击位作为攻击/技能目标。
		cell.gui_input.connect(func(event: InputEvent):
			if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
				_on_board_click(side, slot))
		cell.detail_requested.connect(_on_minion_detail_requested)
		cell.detail_released.connect(func(): _detail_overlay.close())
		cell.attack_hover_requested.connect(_on_attack_hover)
		cell.attack_hover_ended.connect(_on_attack_hover_ended)


func _build_counts(side: int, parent: Control, a_left: float, a_top: float, a_right: float, a_bottom: float) -> void:
	## 牌库/弃牌/手牌计数：竖排小数字标签，不再占英雄面板。
	var column := VBoxContainer.new()
	column.name = "Counts%d" % side
	column.add_theme_constant_override("separation", 1)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	Factory.set_anchors(column, a_left, a_top, a_right, a_bottom)
	parent.add_child(column)
	var labels := {}
	for item in [["deck", "deck"], ["discard", "discard"], ["hand", "hand"]]:
		var chip := HBoxContainer.new()
		chip.add_theme_constant_override("separation", 2)
		chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		column.add_child(chip)
		var icon := Factory.icon(str(item[0]), Vector2(12, 12), P.C_BONE_DIM)
		icon.size = Vector2(12, 12)
		chip.add_child(icon)
		var value := Factory.cjk_label("0", P.CJK_12, P.C_BONE)
		value.custom_minimum_size = Vector2(20, 14)
		value.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		chip.add_child(value)
		labels[str(item[1])] = value
	_count_boxes[side] = labels


func _build_mana() -> void:
	## 杀币紧靠我方英雄技能。
	var mana := Control.new()
	mana.name = "ManaPanel"
	mana.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(mana)
	Factory.set_anchors(mana, 0.61, 0.645, 0.76, 0.72)
	var crystal := Factory.icon("mana", Vector2(26, 26), P.C_MANA)
	crystal.position = Vector2(0, 2)
	crystal.size = Vector2(26, 26)
	mana.add_child(crystal)
	var value := Factory.number_label("0/0", P.CJK_24, P.C_BONE)
	value.name = "ManaLabel"
	value.position = Vector2(34, 0)
	value.size = Vector2(160, 30)
	value.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	mana.add_child(value)
	var temp := Factory.number_label("", P.CJK_12, P.C_MENU_GOLD)
	temp.name = "ManaTempLabel"
	temp.position = Vector2(88, 6)
	temp.size = Vector2(160, 18)
	mana.add_child(temp)
	_mana_box = mana


# ---------------------------------------------------------------------------
# 事件驱动刷新
# ---------------------------------------------------------------------------

func _on_engine_event(event: String, payload: Dictionary) -> void:
	if event == "state_changed":
		var previous := _view.duplicate(true)
		_track_event_payload(payload)
		var view: Dictionary = payload.get("view", {})
		_refresh(view)
		_play_event_effects(payload.get("logs", []), previous)
	elif event == "game_over":
		_detail_overlay.close()
		var view: Dictionary = payload.get("view", {})
		_refresh(view)
	elif event == "handoff":
		_detail_overlay.close()
		_refresh(_controller.get_view(int(payload.get("next_player", 0))))
	elif event == "discover_offered" or event == "choice_offered":
		_refresh(_controller.get_active_view())
	elif event == "command_rejected":
		_set_feedback(str(payload.get("reason", "操作被服务器拒绝")), true)
	# 交接确认事件由主控制器切换视图，这里也刷新一次。
	elif event == "handoff_acknowledged":
		_refresh(_controller.get_active_view())


func _bottom_seat(active: int) -> int:
	return _local_seat if _local_seat >= 0 else active


func _refresh(view: Dictionary, clear_selection: bool = true) -> void:
	_view = view
	if clear_selection:
		_clear_interaction()
		_set_feedback("")
	_rebuild_attacked_instances()

	var active := int(view.get("active_index", 0))
	var bottom := _bottom_seat(active)
	var players: Array = view.get("players", [])
	var handoff := bool(view.get("handoff_pending", false))
	var over := bool(view.get("game_over", false))
	var remote_waiting := _local_seat >= 0 and active != _local_seat

	# 状态栏
	var phase := str(view.get("phase", ""))
	var turn_owner_text := ("你的回合" if active == _local_seat else "对手回合") if _local_seat >= 0 else ("当前玩家 %d" % (active + 1))
	_status_label.text = "回合 %d · %s · %s%s" % [
		int(view.get("turn_number", 0)), LogLocalization.phase_name(phase), turn_owner_text, "（对局结束）" if over else ""]

	# 联机模式下方固定为己方座位；本地模式下方为当前行动玩家。
	_render_hero(0, bottom, players, active)
	_render_hero(1, 1 - bottom, players, active)

	for side in 2:
		var player_index := bottom if side == 0 else 1 - bottom
		for slot in YXPlayerState.BATTLEFIELD_SLOTS:
			var cell: Panel = _board_nodes.get("p%d_s%d" % [side, slot])
			if cell == null:
				continue
			var board: Array = players[player_index].get("battlefield", [])
			var minion: Variant = board[slot] if slot < board.size() else null
			var legal := false
			var attacker := false
			if minion is Dictionary:
				minion = minion.duplicate()
				var definition := _database.get_card(str(minion.get("card_id", "")))
				if definition != null:
					minion["cost"] = definition.cost
					minion["tribe"] = definition.tribe
				legal = _legal_targets.has("minion:%d" % int(minion.get("instance_id", -1)))
				attacker = int(minion.get("instance_id", -1)) == _selected_attacker_instance
			var summon := minion == null and _selected_hand_instance >= 0 and side == 0 \
				and str(_find_hand_card(_selected_hand_instance).get("card_type", "")) == "minion"
			cell.render_slot(
				minion, attacker, legal, summon,
				AttackStatus.minion_state(minion, _attacked_instances.has(int(minion.get("instance_id", -1)))) if minion is Dictionary else {},
				side == 0 and minion is Dictionary and not remote_waiting,
				summon and slot == _pending_play_slot
			)

	_render_hand(players, bottom, handoff, over)
	for cell in _board_nodes.values():
		var card := cell.get_child(0) as Control if cell.get_child_count() > 0 else null
		if card != null and _hand_box.is_flying(int(card.get_meta("instance_id", -1))):
			card.hide()
	_render_counts(players, bottom)
	_render_mana(players, bottom)
	_render_log()
	_render_pending(view, bottom, handoff)
	_render_overlay(view, handoff, over)
	if over and not _match_recorded and players.size() >= 2:
		_match_recorded = true
		var my_seat := _local_seat if _local_seat >= 0 else 0
		var opp_seat := 1 - my_seat
		var res := "draw" if bool(view.get("is_draw", false)) else ("win" if int(view.get("winner_index", -1)) == my_seat else "loss")
		match_finished.emit({
			"player_hero_id": str(players[my_seat].get("hero_id", "")),
			"player_hero_name": str(players[my_seat].get("hero_name", "")),
			"opponent_hero_id": str(players[opp_seat].get("hero_id", "")),
			"opponent_hero_name": str(players[opp_seat].get("hero_name", "")),
			"result": res,
			"turns": int(view.get("turn_number", 0)),
		})
	var waiting := handoff or over or remote_waiting or _ai_slots.has(active) or bool(view.get("pending_interaction", {}).get("active", false))
	if _hand_tooltip != null and (waiting or (_hand_tooltip.visible_instance_id() >= 0 and _find_hand_card(_hand_tooltip.visible_instance_id()).is_empty())):
		_hand_tooltip.hide_tooltip()
	for side in 2:
		var player: Dictionary = players[bottom if side == 0 else 1 - bottom]
		var skill: Dictionary = player.get("hero_skill", {})
		var cost: Variant = player.get("hero_power_cost", 0)
		var required_coins := 1 if str(cost) == "X" else int(cost)
		var targeting: Dictionary = player.get("hero_targeting", {})
		var targets: Array = targeting.get("targets", [])
		var has_target := not bool(targeting.get("required", false)) or not targets.is_empty()
		var usable := side == 0 and not waiting and not bool(player.get("hero_power_used", false)) \
			and int(player.get("available_coins", 0)) >= required_coins and has_target
		_skill_buttons[side].display(player, skill, usable)
	_end_button.disabled = waiting or _star_prayer_selecting
	_cancel_button.disabled = waiting or not _has_selection()
	if _feedback_label.text.is_empty():
		_set_feedback("对手行动中" if (_ai_slots.has(active) or remote_waiting) else "点击或拖动手牌出牌 · 右键查看详情")
	call_deferred("_maybe_run_ai")


func _render_hero(panel_index: int, player_index: int, players: Array, active: int) -> void:
	var panel: Panel = get_node_or_null("HeroPanel%d" % panel_index) as Panel
	if panel == null:
		return
	panel.setup(
		players[player_index], player_index == active, _legal_targets.has("hero:%d" % player_index),
		AttackStatus.hero_state(players[player_index], player_index == active)
	)


func _render_hand(players: Array, active: int, handoff: bool, over: bool) -> void:
	# 人机模式：AI 的手牌对玩家不可见，底部手牌区留空，仅保留公开的手牌数。
	var hand: Array = []
	if not _ai_slots.has(active):
		hand = players[active].get("hand_cards", [])
	_hand_box.render_cards(hand, _selected_hand_instance, handoff, over, _incoming_draw_ids)
	if not handoff and not over:
		_incoming_draw_ids.clear()


func _render_counts(players: Array, active: int) -> void:
	for side in 2:
		var labels: Dictionary = _count_boxes.get(side, {})
		if labels.is_empty():
			continue
		var player_index := active if side == 0 else 1 - active
		var player: Dictionary = players[player_index]
		(labels["deck"] as Label).text = str(int(player.get("deck_count", 0)))
		(labels["discard"] as Label).text = str(int(player.get("discard_count", 0)))
		(labels["hand"] as Label).text = str(int(player.get("hand_count", 0)))


func _render_mana(players: Array, active: int) -> void:
	if _mana_box == null:
		return
	var player: Dictionary = players[active]
	var value := _find_child_by_name(_mana_box, "ManaLabel") as Label
	if value != null:
		value.text = "%d/%d" % [int(player.get("available_coins", 0)), int(player.get("coin_cap", 0))]
	var temp := int(player.get("temp_coins", 0))
	var temp_label := _find_child_by_name(_mana_box, "ManaTempLabel") as Label
	if temp_label != null:
		temp_label.text = ("+%d" % temp) if temp > 0 else ""


func _render_log() -> void:
	var hero_names: Array = []
	for player in _view.get("players", []):
		hero_names.append(str(player.get("hero_name", "")))
	_log_box.render_entries(_controller.get_log_entries(), _log_catalog, hero_names, _ai_notice_lines)
	_untranslated_label.text = "未翻译 %d" % _log_box.untranslated_count


func _render_pending(view: Dictionary, active: int, handoff: bool) -> void:
	var panel: Panel = get_node_or_null("PendingPanel") as Panel
	if panel == null:
		return
	var interaction: Dictionary = view.get("pending_interaction", {})
	var show := (_star_prayer_selecting or (bool(interaction.get("active", false))
		and not bool(interaction.get("hidden", false)))) and not handoff and not _ai_slots.has(int(interaction.get("owner", active)))
	panel.visible = show
	_pending_shade.visible = show
	_hand_box.visible = not (show and bool(interaction.get("private_choice", false)))
	if not show:
		return
	if interaction.get("kind") == "choice":
		Factory.set_anchors(panel, 0.28, 0.28, 0.72, 0.72)
	else:
		Factory.set_anchors(panel, 0.18, 0.16, 0.82, 0.84)
	panel.render_interaction(interaction, _star_prayer_selecting, int(view["players"][active].get("available_coins", 0)))


func _render_overlay(view: Dictionary, handoff: bool, over: bool) -> void:
	var ai_turn := _ai_running and not over and not _ai_slots.is_empty()
	var ai_name := ""
	if ai_turn:
		var active := int(view.get("active_index", 0))
		var players: Array = view.get("players", [])
		if active >= 0 and active < players.size():
			ai_name = str(players[active].get("hero_name", ""))
	_overlay.render_overlay(view, handoff, over, ai_turn, ai_name, _ai_slots)


# ---------------------------------------------------------------------------
# 人机对战：AI 回合驱动与演出
# ---------------------------------------------------------------------------

func _maybe_run_ai() -> void:
	if _ai_running or _controller == null or _ai_slots.is_empty():
		return
	if not is_inside_tree():
		return
	var view: Dictionary = _controller.get_active_view()
	if bool(view.get("game_over", false)):
		return
	if bool(view.get("handoff_pending", false)):
		var handoff_player := int(view.get("handoff_player", -1))
		if _ai_slots.has(handoff_player):
			_ai_running = true
			await _run_ai_turn(handoff_player)
		else:
			# 人机模式不需要把设备交给人类自己，自动确认交接。
			_controller.issue_command({"type": "acknowledge_handoff"})
			_refresh(_controller.get_active_view())
		return
	var active := int(view.get("active_index", 0))
	var interaction: Dictionary = view.get("pending_interaction", {})
	if bool(interaction.get("public", false)) and int(interaction.get("owner", active)) != active:
		var choice_owner := int(interaction["owner"])
		if _ai_slots.has(choice_owner):
			_controller.issue_command({"type": "choice_pick", "player": choice_owner, "index": 0})
		return
	if not _ai_slots.has(active):
		return
	_ai_running = true
	await _run_ai_turn(active)


func _run_ai_turn(ai_slot: int) -> void:
	_clear_interaction()
	_detail_overlay.close()
	if _hand_tooltip != null:
		_hand_tooltip.hide_tooltip()
	_ai_turn_action_count = 0
	_refresh(_controller.get_view(ai_slot))
	await _ai_wait()

	var guard := 0
	while guard < AiTuning.MAX_ACTIONS_PER_TURN:
		guard += 1
		var view: Dictionary = _controller.get_view(ai_slot)
		if bool(view.get("game_over", false)):
			break
		if bool(view.get("handoff_pending", false)):
			if int(view.get("handoff_player", -1)) != ai_slot:
				break
			var ack: Dictionary = _controller.issue_command({"type": "acknowledge_handoff"})
			if not bool(ack.get("ok", false)):
				break
			_refresh(_controller.get_view(ai_slot))
			await _ai_wait()
			continue
		if int(view.get("active_index", -1)) != ai_slot:
			break
		var strategy = _ai_strategies.get(ai_slot, null)
		if strategy == null:
			break
		var command: Dictionary = {}
		var pending: Dictionary = view.get("pending_interaction", {})
		if bool(pending.get("public", false)) and int(pending.get("owner", ai_slot)) != ai_slot:
			var choice_owner := int(pending["owner"])
			if not _ai_slots.has(choice_owner):
				break
			command = {"type": "choice_pick", "player": choice_owner, "index": 0}
		else:
			command = strategy.next_command(view)
		if command.is_empty():
			command = {"type": "end_turn", "player": ai_slot}
		if str(command.get("type", "")) != "end_turn":
			_ai_turn_action_count += 1
		await _ai_wait()
		var result: Dictionary = _controller.issue_command(command)
		if not bool(result.get("ok", false)):
			_ai_notice_lines.append("AI 指令失败：%s" % str(result.get("reason", "")))
			var end_result: Dictionary = _controller.issue_command({"type": "end_turn", "player": ai_slot})
			if not bool(end_result.get("ok", false)):
				_controller.issue_command({"type": "surrender", "player": ai_slot})
			break
		_refresh(_controller.get_view(ai_slot))
		if str(command.get("type", "")) == "end_turn":
			break

	if guard >= AiTuning.MAX_ACTIONS_PER_TURN:
		var stuck_view: Dictionary = _controller.get_view(ai_slot)
		if not bool(stuck_view.get("game_over", false)) \
			and int(stuck_view.get("active_index", -1)) == ai_slot:
			var forced_end: Dictionary = _controller.issue_command({"type": "end_turn", "player": ai_slot})
			if not bool(forced_end.get("ok", false)):
				_controller.issue_command({"type": "surrender", "player": ai_slot})

	if not bool(_controller.get_active_view().get("game_over", false)):
		if _ai_turn_action_count == 0:
			_ai_idle_streak += 1
			if _ai_idle_streak >= AiTuning.MAX_IDLE_TURNS:
				_ai_notice_lines.append(
					"AI 连续 %d 回合无动作，判负" % _ai_idle_streak
				)
				_controller.issue_command({"type": "surrender", "player": ai_slot})
		else:
			_ai_idle_streak = 0

	# AI 结束回合后自动替人类确认交接，避免玩家再点一次“我已就位”。
	var next_view: Dictionary = _controller.get_active_view()
	if not bool(next_view.get("game_over", false)) and bool(next_view.get("handoff_pending", false)):
		var next_player := int(next_view.get("handoff_player", -1))
		if not _ai_slots.has(next_player):
			_controller.issue_command({"type": "acknowledge_handoff"})
	_ai_running = false
	_refresh(_controller.get_active_view())
	if not bool(_controller.get_active_view().get("game_over", false)):
		call_deferred("_maybe_run_ai")


func _ai_wait() -> void:
	var delay := 0.0
	if _ai_delay_max > 0.0:
		delay = randf_range(_ai_delay_min, _ai_delay_max)
	if delay <= 0.0:
		await get_tree().process_frame
		return
	await get_tree().create_timer(delay).timeout


# ---------------------------------------------------------------------------
# 交互
# ---------------------------------------------------------------------------

func _track_event_payload(payload: Dictionary) -> void:
	var logs: Array = payload.get("logs", [])
	for entry in logs:
		if str(entry.get("event", "")) == "draw_card" and str(entry.get("data", {}).get("zone", "hand")) == "hand":
			var iid := int(entry.get("data", {}).get("instance_id", -1))
			if iid >= 0 and not _incoming_draw_ids.has(iid):
				_incoming_draw_ids.append(iid)
	if str(payload.get("command", "")) != "hero_power":
		return
	var actor := int(payload.get("actor", -1))
	var players: Array = _view.get("players", [])
	if actor < 0 or actor >= players.size():
		return
	var hero_id := str(players[actor].get("hero_id", ""))
	var hero := _database.get_hero(hero_id)
	if hero == null or str(hero.skill.get("limit", {}).get("per", "")) != "game":
		return
	var key := "%d:%s" % [actor, hero_id]
	_hero_power_uses[key] = int(_hero_power_uses.get(key, 0)) + 1


func _rebuild_attacked_instances() -> void:
	_attacked_instances.clear()
	for entry in _controller.get_log_entries():
		var event := str(entry.get("event", ""))
		if event == "phase_enter" and str(entry.get("data", {}).get("phase", "")) == "ready":
			_attacked_instances.clear()
		elif event == "attack_declared":
			_attacked_instances[int(entry.get("data", {}).get("attacker_instance", -1))] = true


func _on_attack_hover(iid: int) -> void:
	if _selected_attacker_instance != -1 or _selected_hand_instance >= 0 or _hero_power_selecting:
		return
	_hover_attacker_instance = iid
	_populate_attack_targets(iid)
	_refresh(_view, false)


func _on_attack_hover_ended(iid: int) -> void:
	if _hover_attacker_instance != iid or _selected_attacker_instance != -1:
		return
	_hover_attacker_instance = -1
	_legal_targets.clear()
	_refresh(_view, false)


func _populate_attack_targets(iid: int) -> void:
	_legal_targets.clear()
	var active := int(_view.get("active_index", 0))
	var players: Array = _view.get("players", [])
	for target in _controller.get_legal_targets(iid):
		if str(target.get("type", "")) == "hero":
			var opponent := 1 - active
			_legal_targets["hero:%d" % opponent] = {"type": "hero", "player": opponent}
		else:
			var target_slot := int(target.get("index", -1))
			var opponent_board: Array = players[1 - active].get("battlefield", [])
			if target_slot >= 0 and target_slot < opponent_board.size() and opponent_board[target_slot] is Dictionary:
				var target_minion: Dictionary = opponent_board[target_slot]
				var target_id := int(target_minion.get("instance_id", -1))
				_legal_targets["minion:%d" % target_id] = {
					"type": "minion", "instance_id": target_id, "index": target_slot,
				}


func _clear_interaction() -> void:
	_selected_hand_instance = -1
	_selected_attacker_instance = -1
	_hover_attacker_instance = -1
	_pending_play_slot = -1
	_hero_power_selecting = false
	_star_prayer_selecting = false
	_drag_targeting_armed = false
	_legal_targets.clear()


func _set_feedback(text: String, is_error: bool = false) -> void:
	_feedback_label.text = text
	_feedback_label.add_theme_color_override("font_color", P.C_MENU_DANGER if is_error else P.C_BONE)


func _set_legal_targets(targets: Array) -> void:
	_legal_targets.clear()
	for target in targets:
		if not target is Dictionary:
			continue
		if str(target.get("type", "")) == "hero":
			_legal_targets["hero:%d" % int(target.get("player", -1))] = target.duplicate(true)
		elif str(target.get("type", "")) == "minion":
			_legal_targets["minion:%d" % int(target.get("instance_id", -1))] = target.duplicate(true)


func _has_selection() -> bool:
	return _selected_hand_instance >= 0 or _selected_attacker_instance != -1 or _hero_power_selecting or _star_prayer_selecting


func _cancel_selection() -> void:
	_hand_box.cancel_drag()
	_clear_interaction()
	_set_feedback("")
	_refresh(_view, false)


func _on_hand_click(iid: int) -> void:
	var was_selected := _selected_hand_instance == iid
	_clear_interaction()
	if was_selected:
		_set_feedback("")
		_refresh(_view, false)
		return
	_selected_hand_instance = iid
	var card := _find_hand_card(iid)
	var card_type := str(card.get("card_type", ""))
	if card_type == "minion":
		if _has_empty_own_slot():
			_set_feedback("请选择己方空位召唤")
		else:
			_set_feedback("我方战场已满", true)
	elif card_type == "spell":
		var targeting := _controller.get_card_targeting(iid)
		if bool(targeting.get("required", false)):
			_set_legal_targets(targeting.get("targets", []))
			_set_feedback("请选择法术目标" if not _legal_targets.is_empty() else "没有合法法术目标", _legal_targets.is_empty())
		else:
			_issue_play_card()
	else:
		_set_feedback("该卡牌类型暂未开放", true)
	_refresh(_view, false)


func _on_hand_drag_started(iid: int) -> void:
	if _hand_tooltip != null:
		_hand_tooltip.hide_tooltip()
	_clear_interaction()
	_selected_hand_instance = iid
	_set_feedback("拖到战场或合法目标，松手打出")
	_refresh(_view, false)


func _on_hand_drag_moved(iid: int, pointer_position: Vector2, aiming: bool) -> void:
	var card := _find_hand_card(iid)
	if card.is_empty():
		return
	var legal := bool(card.get("playable", false))
	if str(card.get("card_type", "")) == "minion":
		legal = legal and _has_empty_own_slot()
	if aiming and not _drag_targeting_armed:
		_drag_targeting_armed = true
		var targeting := _controller.get_card_targeting(iid)
		_set_legal_targets(targeting.get("targets", []))
		_refresh(_view, false)
	elif not aiming and _drag_targeting_armed:
		_drag_targeting_armed = false
		_legal_targets.clear()
		_refresh(_view, false)
	if aiming:
		var targeting := _controller.get_card_targeting(iid)
		match str(card.get("card_type", "")):
			"minion":
				legal = legal and _own_slot_at(pointer_position) >= 0
				if bool(targeting.get("required", false)):
					legal = legal and not _legal_targets.is_empty()
			"spell":
				legal = legal and (
					not _legal_target_at(pointer_position).is_empty() if bool(targeting.get("required", false))
					else _is_spell_drop_zone(pointer_position))
			_:
				legal = false
	_hand_box.set_aim_legality(legal)


func _is_spell_drop_zone(point: Vector2) -> bool:
	var area := get_global_rect()
	var drop := Rect2(area.position + area.size * SPELL_DROP_ZONE.position, area.size * SPELL_DROP_ZONE.size)
	return drop.has_point(point)

func _on_hand_drag_ended(iid: int, pointer_position: Vector2, aiming: bool) -> void:
	var card := _find_hand_card(iid)
	var handled := false
	if aiming and not card.is_empty() and bool(card.get("playable", false)):
		var card_type := str(card.get("card_type", ""))
		if card_type == "minion":
			var slot := _own_slot_at(pointer_position)
			if slot >= 0:
				handled = true
				_pending_play_slot = slot
				var targeting := _controller.get_card_targeting(iid)
				if bool(targeting.get("required", false)):
					_set_legal_targets(targeting.get("targets", []))
					_set_feedback("请选择战吼目标" if not _legal_targets.is_empty() else "没有合法战吼目标", _legal_targets.is_empty())
					_refresh(_view, false)
				else:
					_issue_play_card()
		elif card_type == "spell":
			var targeting := _controller.get_card_targeting(iid)
			if bool(targeting.get("required", false)):
				_set_legal_targets(targeting.get("targets", []))
				var chosen := _legal_target_at(pointer_position)
				if not chosen.is_empty():
					handled = true
					_issue_play_card(chosen)
			elif _is_spell_drop_zone(pointer_position):
				handled = true
				_issue_play_card()
	if not handled:
		_clear_interaction()
		_set_feedback("未在合法区域松手，卡牌已弹回", true)
		_refresh(_view, false)
	if _hand_box.get_card(iid) != null:
		_hand_box.animate_return(iid)


func _has_empty_own_slot() -> bool:
	for slot in YXPlayerState.BATTLEFIELD_SLOTS:
		var cell: Control = _board_nodes.get("p0_s%d" % slot)
		if cell != null and cell.get_meta("attack_state", "") == "" and _slot_minion(0, slot).is_empty():
			return true
	return false


func _own_slot_at(point: Vector2) -> int:
	for slot in YXPlayerState.BATTLEFIELD_SLOTS:
		var cell: Control = _board_nodes.get("p0_s%d" % slot)
		if cell != null and cell.get_global_rect().has_point(point) and _slot_minion(0, slot).is_empty():
			return slot
	return -1


func _slot_minion(side: int, slot: int) -> Dictionary:
	var bottom := _bottom_seat(int(_view.get("active_index", 0)))
	var player_index := bottom if side == 0 else 1 - bottom
	var board: Array = _view.get("players", [])[player_index].get("battlefield", [])
	var minion: Variant = board[slot] if slot < board.size() else null
	return minion.duplicate(true) if minion is Dictionary else {}


func _legal_target_at(point: Vector2) -> Dictionary:
	for side in 2:
		var hero_panel := get_node_or_null("HeroPanel%d" % side) as Control
		if hero_panel == null or not hero_panel.get_global_rect().has_point(point):
			continue
		var active := int(_view.get("active_index", 0))
		var player_index := active if side == 0 else 1 - active
		var key := "hero:%d" % player_index
		if _legal_targets.has(key):
			return _legal_targets[key].duplicate(true)
	for side in 2:
		for slot in YXPlayerState.BATTLEFIELD_SLOTS:
			var cell: Control = _board_nodes.get("p%d_s%d" % [side, slot])
			if cell == null or not cell.get_global_rect().has_point(point):
				continue
			var minion := _slot_minion(side, slot)
			if minion.is_empty():
				continue
			var key := "minion:%d" % int(minion.get("instance_id", -1))
			if _legal_targets.has(key):
				return _legal_targets[key].duplicate(true)
	return {}


func _find_hand_card(iid: int) -> Dictionary:
	var seat := _bottom_seat(int(_view.get("active_index", 0)))
	for card in _view["players"][seat].get("hand_cards", []):
		if card is Dictionary and int(card.get("instance_id", -1)) == iid:
			return card
	return {}


func _on_hand_hover_started(iid: int, card_rect: Rect2) -> void:
	if _hand_tooltip == null or _detail_overlay.visible:
		return
	var active := int(_view.get("active_index", 0))
	if bool(_view.get("handoff_pending", false)) or bool(_view.get("game_over", false)) \
	or _ai_slots.has(active) or bool(_view.get("pending_interaction", {}).get("active", false)):
		_hand_tooltip.hide_tooltip()
		return
	var card := _find_hand_card(iid)
	if card.is_empty():
		_hand_tooltip.hide_tooltip()
		return
	var def := _database.get_card(str(card.get("card_id", "")))
	_hand_tooltip.show_card(card, def, card_rect, get_viewport_rect().size)


func _on_hand_hover_ended(iid: int) -> void:
	if _hand_tooltip != null and (_hand_tooltip.visible_instance_id() == iid or iid < 0):
		_hand_tooltip.hide_tooltip()


func _on_hand_detail_requested(iid: int, _pointer_position: Vector2, persistent: bool) -> void:
	if _hand_tooltip != null:
		_hand_tooltip.hide_tooltip()
	var card := _find_hand_card(iid)
	if card.is_empty():
		return
	var source := "hand:%d" % iid
	if _toggle_detail(source, persistent):
		return
	_hand_box.set_detail_suspended(iid)
	_detail_overlay.show_card(card, _card_full_text(card), source)


func _on_hand_detail_released(iid: int) -> void:
	if _detail_overlay.visible and _detail_overlay.source_key == "hand:%d" % iid:
		_detail_overlay.close()


func _on_minion_detail_requested(minion: Dictionary, reason: String, source: String, persistent: bool) -> void:
	if _toggle_detail(source, persistent):
		return
	_hand_box.clear_detail_suspension()
	var text := _card_full_text(minion)
	text += "\n当前属性：攻击 %d / 生命 %d/%d" % [
		int(minion.get("attack", 0)), int(minion.get("health", 0)), int(minion.get("max_health", minion.get("health", 0)))]
	_detail_overlay.show_card(minion, text, source, reason)


func _on_hero_detail_requested(player: Dictionary, source: String, persistent: bool) -> void:
	if _toggle_detail(source, persistent):
		return
	_hand_box.clear_detail_suspension()
	var hero := _database.get_hero(str(player.get("hero_id", "")))
	if hero == null:
		return
	var display_player := player.duplicate(true)
	display_player["hero_class"] = LogLocalization.hero_class_name(str(player.get("hero_class", "")))
	var skill: Dictionary = player.get("hero_skill", hero.skill)
	var skill_text := EffectFormatter.skill_text(skill, hero.id)
	var remaining := -1
	var limit: Dictionary = skill.get("limit", {})
	if str(limit.get("per", "")) == "game":
		var key := "%d:%s" % [int(player.get("index", -1)), str(player.get("hero_id", ""))]
		remaining = maxi(0, int(limit.get("count", 0)) - int(_hero_power_uses.get(key, 0)))
	var equipment: Variant = player.get("equipment", null)
	var equipment_attack := int(equipment.get("attack", 0)) if equipment is Dictionary else 0
	var attack_source := "装备%d+临时%d" % [equipment_attack, int(player.get("temporary_attack", 0))]
	_detail_overlay.show_hero(display_player, skill, skill_text, remaining, source, attack_source)


func _toggle_detail(source: String, persistent: bool) -> bool:
	if persistent and _detail_overlay.visible and _detail_overlay.source_key == source:
		_detail_overlay.close()
		return true
	return false


func _card_full_text(card: Dictionary) -> String:
	var def := _database.get_card(str(card.get("card_id", "")))
	if def == null:
		return "效果：无"
	return EffectFormatter.card_details(def)


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event.is_action_pressed("ui_cancel") and not event.is_echo():
		if _detail_overlay != null and _detail_overlay.visible:
			_detail_overlay.close()
			get_viewport().set_input_as_handled()
			return
		if _has_selection():
			_cancel_selection()
			get_viewport().set_input_as_handled()
			return
	if _detail_overlay == null or not _detail_overlay.visible:
		return
	var pressed: bool = (event is InputEventMouseButton and event.pressed) \
		or (event is InputEventScreenTouch and event.pressed)
	if not pressed:
		return
	var point := _pointer_event_position(event)
	if _detail_overlay.contains_global_point(point):
		return
	var old_source: String = _detail_overlay.source_key
	call_deferred("_close_detail_after_outside_click", point, old_source)


func _close_detail_after_outside_click(point: Vector2, old_source: String) -> void:
	if _detail_overlay != null and _detail_overlay.visible \
	and _detail_overlay.source_key == old_source and not _detail_overlay.contains_global_point(point):
		_detail_overlay.close()


func _pointer_event_position(event: InputEvent) -> Vector2:
	if event is InputEventMouseButton or event is InputEventMouseMotion:
		return event.global_position
	return event.position


func _on_board_click(side: int, slot: int) -> void:
	var active := int(_view.get("active_index", 0))
	var player_index := active if side == 0 else 1 - active
	var players: Array = _view.get("players", [])
	var board: Array = players[player_index].get("battlefield", [])
	var minion: Variant = board[slot] if slot < board.size() else null

	if _selected_hand_instance >= 0:
		if minion is Dictionary:
			var key := "minion:%d" % int(minion.get("instance_id", -1))
			if _legal_targets.has(key):
				_issue_play_card(_legal_targets[key])
			return
		if side == 0 and str(_find_hand_card(_selected_hand_instance).get("card_type", "")) == "minion":
			_pending_play_slot = slot
			var targeting := _controller.get_card_targeting(_selected_hand_instance)
			if bool(targeting.get("required", false)):
				_set_legal_targets(targeting.get("targets", []))
				_set_feedback("请选择战吼目标" if not _legal_targets.is_empty() else "没有合法战吼目标", _legal_targets.is_empty())
				_refresh(_view, false)
			else:
				_issue_play_card()
		return

	if _hero_power_selecting:
		if minion is Dictionary:
			var key := "minion:%d" % int(minion.get("instance_id", -1))
			if _legal_targets.has(key):
				_issue_hero_power(_legal_targets[key])
		return

	if _selected_attacker_instance != -1 and side == 1 and minion is Dictionary:
		var key := "minion:%d" % int(minion.get("instance_id", -1))
		if _legal_targets.has(key):
			var result := _controller.issue_command({
				"type": "attack", "player": active,
				"attacker_instance": _selected_attacker_instance,
				"target_type": "minion", "target_index": slot,
			})
			if not bool(result.get("ok", false)):
				_set_feedback(str(result.get("reason", "攻击失败")), true)
		return

	if side == 0 and minion is Dictionary:
		var iid := int(minion.get("instance_id", -1))
		if iid == _selected_attacker_instance:
			_cancel_selection()
			return
		var attack_status := AttackStatus.minion_state(minion, _attacked_instances.has(iid))
		if not bool(attack_status.get("can_attack", false)):
			return
		_clear_interaction()
		_select_attacker(iid)


func _select_attacker(iid: int) -> void:
	var active := int(_view.get("active_index", 0))
	var players: Array = _view.get("players", [])
	_selected_attacker_instance = iid
	var targets := _controller.get_legal_targets(iid)
	_legal_targets.clear()
	for target in targets:
		if str(target.get("type", "")) == "hero":
			var opponent := 1 - active
			_legal_targets["hero:%d" % opponent] = {"type": "hero", "player": opponent}
		else:
			var target_slot := int(target.get("index", -1))
			var opponent_board: Array = players[1 - active].get("battlefield", [])
			if target_slot >= 0 and target_slot < opponent_board.size() and opponent_board[target_slot] is Dictionary:
				var target_minion: Dictionary = opponent_board[target_slot]
				var target_id := int(target_minion.get("instance_id", -1))
				_legal_targets["minion:%d" % target_id] = {
					"type": "minion", "instance_id": target_id, "index": target_slot,
				}
	_set_feedback("请选择攻击目标" if not _legal_targets.is_empty() else "当前没有合法攻击目标", _legal_targets.is_empty())
	_refresh(_view, false)


func _on_hero_click(side: int) -> void:
	var active := int(_view.get("active_index", 0))
	var player_index := active if side == 0 else 1 - active
	var key := "hero:%d" % player_index
	if _selected_hand_instance >= 0 and _legal_targets.has(key):
		_issue_play_card(_legal_targets[key])
	elif _hero_power_selecting and _legal_targets.has(key):
		_issue_hero_power(_legal_targets[key])
	elif _selected_attacker_instance != -1 and side == 1 and _legal_targets.has(key):
		var result := _controller.issue_command({
			"type": "attack", "player": active,
			"attacker_instance": _selected_attacker_instance,
			"target_type": "hero", "target_index": -1,
		})
		if not bool(result.get("ok", false)):
			_set_feedback(str(result.get("reason", "攻击失败")), true)
	elif side == 0 and _selected_hand_instance < 0 and not _hero_power_selecting:
		if _selected_attacker_instance == -2:
			_cancel_selection()
		elif not _controller.get_legal_targets(-2).is_empty():
			_clear_interaction()
			_select_attacker(-2)


func _issue_play_card(chosen: Dictionary = {}) -> void:
	var active := int(_view.get("active_index", 0))
	var command := {
		"type": "play_card", "player": active,
		"instance_id": _selected_hand_instance, "slot": _pending_play_slot,
	}
	if not chosen.is_empty():
		command["chosen"] = chosen
	var iid := _selected_hand_instance
	_hand_box.prepare_play(iid, _play_destination(chosen))
	var result := _controller.issue_command(command)
	_hand_box.clear_prepared_play(iid)
	if bool(result.get("ok", false)):
		_clear_interaction()
		_set_feedback("")
	else:
		_set_feedback(str(result.get("reason", "出牌失败")), true)
	_refresh(_view, false)


func _play_destination(chosen: Dictionary) -> Vector2:
	if _pending_play_slot >= 0:
		var slot: Control = _board_nodes["p0_s%d" % _pending_play_slot]
		return slot.get_global_rect().get_center()
	if str(chosen.get("type", "")) == "minion":
		var minion := _find_board_card(int(chosen.get("instance_id", -1)))
		if minion != null:
			return minion.get_global_rect().get_center()
	if str(chosen.get("type", "")) == "hero":
		var side := 0 if int(chosen.get("player", _view["active_index"])) == int(_view["active_index"]) else 1
		return get_node("HeroPanel%d" % side).get_global_rect().get_center()
	return get_global_rect().position + get_global_rect().size * Vector2(0.42, 0.39)


func _on_played_card_landed(iid: int) -> void:
	var summoned := _find_board_card(iid)
	if summoned != null:
		summoned.show()
		_summon_impact(summoned, iid)
	else:
		_impact.shake()


func _summon_impact(card: Control, iid: int) -> void:
	card.set_meta("landing_freeze_seconds", T.LANDING_FREEZE_SECONDS)
	_impact.shake()
	if str(_find_minion_view(iid).get("rarity", "")) == "legendary":
		_fx.legendary(card)


func _on_hero_power() -> void:
	_clear_interaction()
	var active := int(_view.get("active_index", 0))
	var cost: Variant = _view["players"][active].get("hero_power_cost", 0)
	if str(cost) == "X":
		_star_prayer_selecting = true
		_set_feedback("请选择星祈的 X 值")
		_refresh(_view, false)
		return
	var targeting := _controller.get_hero_power_targeting(active)
	if bool(targeting.get("required", false)):
		_hero_power_selecting = true
		_set_legal_targets(targeting.get("targets", []))
		_set_feedback("请选择技能目标" if not _legal_targets.is_empty() else "没有合法技能目标", _legal_targets.is_empty())
		_refresh(_view, false)
	else:
		_issue_hero_power()


func _issue_hero_power(chosen: Dictionary = {}, x: int = 0) -> void:
	var active := int(_view.get("active_index", 0))
	var command := {"type": "hero_power", "player": active}
	if not chosen.is_empty():
		command["chosen"] = chosen
	if x > 0:
		command["x"] = x
	var result := _controller.issue_command(command)
	if bool(result.get("ok", false)):
		_clear_interaction()
		_set_feedback("")
	else:
		_set_feedback(str(result.get("reason", "技能使用失败")), true)
	_refresh(_view, false)


func _on_star_prayer_pick(x: int) -> void:
	_issue_hero_power({}, x)


func _on_end_turn() -> void:
	var active := int(_view.get("active_index", 0))
	var result := _controller.issue_command({"type": "end_turn", "player": active})
	if not bool(result.get("ok", false)):
		_set_feedback(str(result.get("reason", "无法结束回合")), true)


func _on_surrender() -> void:
	var seat := _bottom_seat(int(_view.get("active_index", 0)))
	_controller.issue_command({"type": "surrender", "player": seat})


func _on_acknowledge_handoff() -> void:
	_controller.issue_command({"type": "acknowledge_handoff"})


func _on_discover_pick(index: int) -> void:
	var active := int(_view.get("active_index", 0))
	var result := _controller.issue_command({"type": "discover_pick", "player": active, "index": index})
	if not bool(result.get("ok", false)):
		_set_feedback(str(result.get("reason", "发现失败")), true)


func _on_choice_pick(index: int) -> void:
	var active := int(_view.get("pending_interaction", {}).get("owner", _view.get("active_index", 0)))
	var result := _controller.issue_command({"type": "choice_pick", "player": active, "index": index})
	if not bool(result.get("ok", false)):
		_set_feedback(str(result.get("reason", "抉择失败")), true)


func _play_event_effects(logs: Array, previous: Dictionary) -> void:
	if _fx == null:
		return
	for entry in logs:
		var event := str(entry.get("event", ""))
		var data: Dictionary = entry.get("data", {})
		match event:
			"draw_card":
				pass # 抽牌飞入由 HandArea 按新实例执行，避免与硬切动画叠加。
			"attack_declared":
				var attacker := _find_board_card(int(data.get("attacker_instance", -1)))
				if attacker != null:
					_fx.attack(attacker)
			"hero_damaged":
				var targets: Array = entry.get("targets", [])
				if not targets.is_empty():
					var panel_index := 0 if int(targets[0]) == int(_view.get("active_index", 0)) else 1
					_fx.hit(get_node("HeroPanel%d" % panel_index))
			"minion_damaged":
				var minion := _find_board_card(int(data.get("instance_id", -1)))
				if minion != null:
					_fx.hit(minion)
			"minion_summoned":
				var iid := int(data.get("instance_id", -1))
				var summoned := _find_board_card(iid)
				if summoned != null and not _hand_box.is_flying(iid):
					_summon_impact(summoned, iid)
	_play_removed_minion_effects(previous)


func _play_removed_minion_effects(previous: Dictionary) -> void:
	if previous.is_empty():
		return
	var old_players: Array = previous.get("players", [])
	var new_players: Array = _view.get("players", [])
	for player_index in mini(old_players.size(), new_players.size()):
		var old_board: Array = old_players[player_index].get("battlefield", [])
		var new_board: Array = new_players[player_index].get("battlefield", [])
		for slot in mini(old_board.size(), new_board.size()):
			if old_board[slot] is Dictionary and new_board[slot] == null:
				var side := 0 if player_index == int(_view.get("active_index", 0)) else 1
				var cell := get_node_or_null("BoardRow%d/cell_%d" % [side, slot])
				if cell != null:
					_fx.death(cell, "demon" if str(old_board[slot].get("name", "")).contains("小鬼") else "undead")


func _find_hand_button(instance_id: int) -> Button:
	for child in _hand_box.get_children():
		if child is Button and int(child.get_meta("instance_id", -1)) == instance_id:
			return child
	return null


func _find_board_card(instance_id: int) -> Control:
	for side in 2:
		for slot in YXPlayerState.BATTLEFIELD_SLOTS:
			var cell := get_node_or_null("BoardRow%d/cell_%d" % [side, slot])
			if cell == null:
				continue
			for child in cell.get_children():
				if child is Control and int(child.get_meta("instance_id", -1)) == instance_id:
					return child
	return null


func _find_minion_view(instance_id: int) -> Dictionary:
	for player in _view.get("players", []):
		for minion in player.get("battlefield", []):
			if minion is Dictionary and int(minion.get("instance_id", -1)) == instance_id:
				return minion
	return {}


func _find_child_by_name(node: Node, child_name: String) -> Node:
	for child in node.get_children():
		if child.name == child_name:
			return child
		var found := _find_child_by_name(child, child_name)
		if found != null:
			return found
	return null


func _reveal_private_choice() -> void:
	var interaction: Dictionary = _view.get("pending_interaction", {}).duplicate(true)
	var owner := int(interaction.get("owner", -1))
	interaction["options"] = _controller.get_private_choice_options(owner)
	var panel = get_node("PendingPanel")
	panel.render_interaction(interaction, false, 0)
