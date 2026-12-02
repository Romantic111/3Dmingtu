extends SceneTree
## 用法：godot --headless --path . --script res://tests/run_tests.gd
## 按交付节点追加测试套件；任一套件失败即以非零退出码结束。

const DataLayerTests = preload("res://tests/test_data_layer.gd")
const GameStateTests = preload("res://tests/test_game_state.gd")
const TurnMachineTests = preload("res://tests/test_turn_machine.gd")
const EffectSkeletonTests = preload("res://tests/test_effect_interpreter_skeleton.gd")
const RulingServicesTests = preload("res://tests/test_ruling_services.gd")
const AttackFlowTests = preload("res://tests/test_attack_flow.gd")
const DeathPhaseTests = preload("res://tests/test_death_phase.gd")
const EffectExecutionTests = preload("res://tests/test_effect_execution.gd")
const FreezeTests = preload("res://tests/test_freeze.gd")
const Milestone3CheckpointTests = preload("res://tests/test_milestone3_checkpoint.gd")
const UIThemeTests = preload("res://tests/test_ui_theme.gd")
const MatchControllerTests = preload("res://tests/test_match_controller.gd")
const DeckConfigTests = preload("res://tests/test_deck_config.gd")
const HeroPowerInteractionTests = preload("res://tests/test_hero_power_interaction.gd")
const BattlecryCoverageTests = preload("res://tests/test_battlecry_coverage.gd")

const CardCompendiumTests = preload("res://tests/test_card_compendium.gd")

const V2DesignTests = preload("res://tests/test_v2_design.gd")
const AccountSystemTests = preload("res://tests/test_account_system.gd")
const MatchHistoryTests = preload("res://tests/test_match_history.gd")

func _initialize() -> void:
	print("《异学命途》无 UI 验证")
	var suites := [
		DataLayerTests.new(),
		GameStateTests.new(),
		TurnMachineTests.new(),
		EffectSkeletonTests.new(),
		RulingServicesTests.new(),
		AttackFlowTests.new(),
		DeathPhaseTests.new(),
		EffectExecutionTests.new(),
		FreezeTests.new(),
		Milestone3CheckpointTests.new(),
		UIThemeTests.new(),
		MatchControllerTests.new(),
		DeckConfigTests.new(),
		HeroPowerInteractionTests.new(),
		BattlecryCoverageTests.new(),
		CardCompendiumTests.new(),
		V2DesignTests.new(),
		AccountSystemTests.new(),
		MatchHistoryTests.new(),
	]
	var exit_code := 0
	for suite in suites:
		var result = suite.run()
		if result != 0:
			exit_code = result
	quit(exit_code)
