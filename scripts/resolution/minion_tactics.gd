extends RefCounted
## Rule resolution for the revised collectible minions. Actions reuse the standard
## damage, death, discovery and resource services, including authoritative RNG.

var _executor: WeakRef
var e:
	get:
		return _executor.get_ref()
var state: YXGameState:
	get:
		return e.state


func _init(executor) -> void:
	_executor = weakref(executor)


func _act(kind: String, fields: Dictionary, context: Dictionary) -> Dictionary:
	var action := fields.duplicate()
	action["type"] = kind
	return e.registry.execute(action, context)


func _targets(context: Dictionary, targets: Array) -> Dictionary:
	var local := context.duplicate()
	local["chosen"] = targets
	return local


func _damage(value: int, targets: Array, context: Dictionary) -> Dictionary:
	if targets.is_empty():
		return {}
	return _act("damage", {"value": value, "target": "chosen"}, _targets(context, targets))


func _heal(value: int, targets: Array, context: Dictionary) -> Dictionary:
	return _act("heal", {"value": value, "target": "chosen"}, _targets(context, targets))


func _buff(targets: Array, atk: int, hp: int, context: Dictionary) -> void:
	_act("buff", {"attack": atk, "health": hp, "target": "chosen"}, _targets(context, targets))


func _keyword(target: YXMinionState, keyword: String, context: Dictionary) -> void:
	if is_instance_valid(target) and not target.is_dead() and not target.removed:
		_act("gain_keyword", {"keyword": keyword, "target": "chosen"}, _targets(context, [target]))


func _temporary(source: YXMinionState, atk: int, keyword: String, context: Dictionary) -> void:
	if not source.is_dead():
		_buff([source], atk, 0, context)
		source.temporary_attack += atk
		if not keyword.is_empty() and not source.has_keyword(keyword):
			_keyword(source, keyword, context)
			source.temporary_keywords.append(keyword)


func _armor(value: int, context: Dictionary) -> void:
	_act("gain_armor", {"value": value}, context)


func _draw(context: Dictionary) -> Dictionary:
	return _act("draw", {"value": 1}, context)


func _summon(token: String, count: int, context: Dictionary) -> Array:
	var result := _act("summon", {"token": token, "times": count}, context)
	var ids: Array = result.get("summoned", [])
	return state.players[int(context["owner_index"])].battlefield.filter(
		func(m): return m is YXMinionState and ids.has(m.instance_id))


func _living(owner: int, other: YXMinionState = null, tribe: String = "") -> Array:
	var result := state.players[owner].battlefield.filter(func(m):
		return m is YXMinionState and m != other and not m.is_dead() and not m.removed and (tribe.is_empty() or m.card_def.tribe == tribe))
	result.sort_custom(func(a, b): return a.entry_order < b.entry_order)
	return result


func _pick(pool: Array) -> Variant:
	return null if pool.is_empty() else pool[state.rng.next_int(0, pool.size() - 1)]


func _one(pool: Array) -> Array:
	var picked: Variant = _pick(pool)
	return [] if picked == null else [picked]


func _once(card: YXMinionState, key: String = "effect") -> bool:
	if int(card.revision_turns.get(key, -1)) == state.turn_number:
		return false
	card.revision_turns[key] = state.turn_number
	return true


func _seat_once(player: YXPlayerState, key: String) -> bool:
	if int(player.revision_turns.get(key, -1)) == state.turn_number:
		return false
	player.revision_turns[key] = state.turn_number
	return true


func _mirror(player: YXPlayerState, def: YXCardDef, strip_deathrattle: bool = false, delta: int = 0) -> void:
	var copy: YXCardDef = e._copy_def_with_cost(def, maxi(0, def.cost + delta))
	if strip_deathrattle:
		copy.effects = copy.effects.filter(func(effect): return effect.trigger != "deathrattle")
		copy.keywords.erase("deathrattle")
		copy.raw["text"] = "镜像。"
	player.add_drawn_card(state.make_card(copy, player.player_index, "hand"))


func _cost(def: YXCardDef) -> int:
	return int(def.raw.get("cost", def.cost))


func _discover(player: YXPlayerState, pool: Array, delta: int = 0) -> void:
	if e.discover == null or pool.is_empty():
		return
	e.pending_interaction = {
		"kind": "discover", "owner": player.player_index, "send": "hand",
		"candidates": e.discover.build_candidates(pool, state.rng), "cost_delta": delta,
	}


func _draw_matching(player: YXPlayerState, predicate: Callable, cheapest: bool, context: Dictionary) -> Dictionary:
	var indices: Array[int] = []
	var best := 100
	for i in player.deck.size():
		var card := player.deck[i]
		if not predicate.call(card.card_def):
			continue
		if cheapest and card.card_def.cost < best:
			best = card.card_def.cost
			indices.clear()
		if not cheapest or card.card_def.cost == best:
			indices.append(i)
	if indices.is_empty():
		return {"ok": true}
	# draw_top takes the last card. Move only the selected card, preserving other order.
	player.deck.append(player.deck.pop_at(int(_pick(indices))))
	return _draw(context)


func _freeze(targets: Array, context: Dictionary) -> void:
	_act("freeze", {"target": "chosen"}, _targets(context, targets))


func _select_tied(targets: Array, value: Callable, lowest: bool = true) -> Array:
	if targets.is_empty():
		return []
	var values := targets.map(value)
	var desired: Variant = values.min() if lowest else values.max()
	return _one(targets.filter(func(target): return value.call(target) == desired))


func _pool(tribe: String) -> Array:
	return e.db.get_collectible_cards().filter(func(card):
		return card.card_type == "minion" and card.tribe == tribe)


func apply(action: Dictionary, context: Dictionary) -> Dictionary:
	var source := context.get("source") as YXMinionState
	if source == null:
		return {"ok": true}
	var owner := source.owner_index
	var player := state.players[owner]
	var opponent := state.players[state.opponent_index(owner)]
	var target: Variant = context.get("chosen")
	var friends := _living(owner, source)
	var foes := _living(opponent.player_index)
	var fired := player.spell_schools_this_turn.has("fire")
	var wounded := player.hero_hit_this_turn
	var combo := player.cards_played_this_turn > 0
	match source.card_def.id:
		"min_kuangrexintu":
			var beasts := player.hand.filter(func(card): return card.card_def.tribe == "beast")
			for card in _select_tied(beasts, func(c): return c.card_def.cost):
				var def: YXCardDef = e._copy_def_with_cost(card.card_def, card.card_def.cost)
				def.attack += 1
				def.health += 1
				card.card_def = def
		"min_shizhezhe":
			if player.hero_power_used_this_turn:
				return _draw(context)
		"min_huolingxuetu", "min_yanxinshicong":
			if fired and (source.card_def.id == "min_huolingxuetu" or _seat_once(player, "焰心侍从")):
				_act("spell_damage_next_skill", {"value": 1}, context)
		"min_huangyeyoulang":
			var card := source.card_instance
			if card != null and not card.revision_used:
				card.revision_used = true
				_buff([source], 1, 1, context)
				return _draw(context)
		"min_shenyuanxiaogui":
			var allied_demon := not _living(owner, source, "demon").is_empty()
			_damage(1, [player], context)
			if allied_demon:
				_armor(1, context)
		"min_youlang":
			_buff(_one(_living(owner, source, "beast")), 0, 1, context)
		"min_xuejisi":
			if target != null and _healed_full_amount(target, 2, context):
				if target is YXPlayerState:
					_armor(1, context)
				else:
					_buff([target], 0, 1, context)
		"min_wangyuxinshi", "min_lueduozhe":
			var enemy := source.card_def.id == "min_wangyuxinshi"
			var pile := opponent.discard if enemy else player.discard
			var cap := 4 if enemy else 3
			var candidate: Variant = _pick(pile.filter(func(card):
				return card.card_def.cost <= cap and (enemy or card.get_id() != source.card_def.id)))
			if candidate != null:
				_mirror(player, candidate.card_def)
			elif enemy:
				return _draw(context)
		"min_shuangmianyouxia":
			_temporary(source, 2, "rush", context)
		"min_xuenukuangbaozhe":
			if wounded:
				_keyword(source, "rush", context)
			if player.health <= 15:
				_buff([source], 1, 1, context)
		"min_lieyanfashi":
			if _damage(2, [target] if target != null else [], context).get("kills", 0) > 0:
				return _draw(context)
		"min_fengyinlong":
			_buff([source] if target == null else [target], 0 if target == null else 1, 1, context)
		"min_xingqishicong":
			_act("skill_cost_next", {"value": -1}, context)
			if not player.hero_power_used_this_turn:
				_armor(1, context)
		"min_baoyanshushi":
			return _damage(1, foes if fired else friends + foes, context)
		"min_linghunlueduozhe":
			if not bool(action.get("confirmed", false)):
				_offer_sacrifice(source, friends, context)
			elif target is YXMinionState:
				_act("destroy", {"target": "chosen"}, context)
				_buff([source], 2, 2, context)
				return _draw(context)
		"min_huoyanwuzhe":
			var spell := context.get("event_card") as YXCardInstance
			if spell != null and spell.card_def.school == "fire" and _once(source):
				_buff([source], 1, 1, context)
		"min_baoyanlong":
			return _damage(1 if _living(owner, source, "dragon").is_empty() else 3, [target] if target != null else [], context)
		"min_shengzheyanlong":
			if not _living(owner, source, "dragon").is_empty():
				_heal(2, [player], context)
		"min_linghunshengzhai":
			if target is YXMinionState:
				_act("destroy", {"target": "chosen"}, context)
				if e.db.tokens.has(target.card_def.id):
					_armor(2, context)
		"min_zhaohunshushi":
			var count := friends.filter(func(m): return m.card_def.id == "tok_hunzhong").size()
			_summon("tok_hunzhong", 1, context)
			_heal(4 if count >= 2 else 2, [player], context)
		"min_shangjinfabuyuan":
			var marked: Array = state.rng.shuffle(foes).slice(0, 2)
			for minion in marked:
				player.beast_bounties[minion.instance_id] = int(player.beast_bounties.get(minion.instance_id, 0)) + 1
		"min_huangyejisi":
			_repeat_choice(player, context)
		"min_shenyuanzhaohuanzhe":
			_summon("tok_rework_demon_2" if wounded else "tok_xiaogui", 2, context)
		"min_juxiong":
			if player.minion_cards_played_this_turn > 0:
				_heal(3, [player], context)
		"min_yanbaoshizhe":
			var splash := foes.filter(func(m): return m != target)
			if target != null:
				_damage(3, [target], context)
			if player.fire_quest_stages > 0:
				_damage(2, _one(splash.filter(func(m): return not m.is_dead() and not m.removed)), context)
		"min_yesha":
			if not _living(owner, source, "dragon").is_empty():
				_keyword(source, "stealth", context)
		"min_sandaihuolongwang", "min_guangzhidihuangzhanlong":
			var count := 2 if source.card_def.id == "min_sandaihuolongwang" else 3
			_buff(_living(owner, source, "dragon").slice(0, count), 1, 1, context)
		"min_dajisi":
			var pool := player.deck.filter(func(c): return c.card_def.card_type == "minion" and c.card_def.cost <= 3).map(func(c): return c.card_def)
			_discover(player, pool, 1)
		"min_huangquanyinlushou":
			for def in player.dead_undead:
				if def.id != source.card_def.id:
					_mirror(player, def, false, 1)
					break
		"min_hundengshouwangzhe":
			var count := friends.filter(func(m): return m.card_def.id == "tok_hunzhong").size()
			var seeds := _summon("tok_hunzhong", 1, context)
			if count >= 2 and not seeds.is_empty():
				_keyword(seeds[0], "taunt", context)
		"min_junhengzhusait":
			if not friends.is_empty() and friends.all(func(m): return state.minion_attack(m) == m.health):
				_act("equip", {"card": "equip_junhengzhijian"}, context)
			else:
				_heal(source.max_health - source.health, [source], context)
		"min_fentianzhe":
			player.next_skill_minion_damage_bonus += 2
		"min_baishouzhuwang":
			var n := mini(2, maxi(0, player.choose_cards_played_this_turn))
			_buff(_summon("tok_lang_2_2", 2, context), n, n, context)
		"min_baolongwang", "min_fengbao_yuansu", "min_v2_stormhoof", "min_v2_water_elemental", "min_v2_destroyer_demon":
			_after_attack(source, player, foes, context)
		"min_chaojilie_kongzuo":
			_damage(1, foes, context)
			if not _living(owner, source, "dragon").is_empty():
				_freeze(_one(foes.filter(func(m): return not m.is_dead() and not m.removed)), context)
		"min_juhundajisi":
			var seeds := _summon("tok_hunzhong", 1, context)
			if player.soul_seeds_died >= 3 and not seeds.is_empty():
				_keyword(seeds[0], "taunt", context)
				_heal(3, [player], context)
		"min_shouwang":
			var pool := _pool("beast").filter(func(def): return _cost(def) <= 3)
			for index in 2:
				if not player.has_empty_battlefield_slot() or pool.is_empty():
					break
				_summon(_pick(pool).id, 1, context)
		"min_zhandoubaolongshou":
			if _damage(4, [target] if target != null else [], context).get("kills", 0) > 0:
				_armor(3, context)
		"min_shengzhu":
			var n := mini(3, int(_damage(2, foes, context).get("kills", 0)))
			_buff([source], n, n, context)
		"min_shenhai_lieshou":
			if combo:
				_keyword(source, "rush", context)
		_:
			return _apply_catalog(source, player, opponent, friends, foes, target, action, context)
	return {"ok": true}


func _healed_full_amount(target: Variant, amount: int, context: Dictionary) -> bool:
	var before: int = target.health
	_heal(amount, [target], context)
	return target.health - before >= amount


func _offer_sacrifice(source: YXMinionState, friends: Array, context: Dictionary) -> void:
	if friends.is_empty():
		return
	var options: Array = [{"label": "不消灭随从", "available": true}]
	for friend in friends:
		options.append({
			"label": "消灭%s，获得+2/+2并抽牌" % friend.card_def.name, "available": true,
			"chosen": {"type": "minion", "instance_id": friend.instance_id},
			"actions": [{"type": "minion_tactic", "confirmed": true, "target": "chosen_friendly_minion"}],
		})
	e._queue_mandatory_choice({
		"owner": source.owner_index, "source": source, "source_id": context.get("source_id", source.card_def.id),
		"title": "灵魂掠夺者", "options": options,
	})


func _repeat_choice(player: YXPlayerState, context: Dictionary) -> void:
	if player.first_choice_turn != state.turn_number or player.first_choice_actions_this_turn.is_empty():
		return
	var prior := player.first_choice_actions_this_turn
	for action in prior:
		if YXActionSequence.requires_chosen(action):
			e._queue_mandatory_choice({
				"owner": player.player_index, "source": player.first_choice_source,
				"source_id": context.get("source_id", ""), "title": "荒野祭司 · 重新选择目标",
				"spell_context": player.first_choice_spell, "target_kind": action.target, "actions": prior,
			})
			return
	var local := context.duplicate()
	local["source"] = player.first_choice_source
	local["spell_context"] = player.first_choice_spell
	YXActionSequence.run(prior, e.registry, local)


func _after_attack(source: YXMinionState, player: YXPlayerState, foes: Array, context: Dictionary) -> void:
	var target := context.get("chosen") as YXMinionState
	if target == null or target.owner_index == source.owner_index:
		return
	if source.card_def.id == "min_v2_water_elemental":
		if not target.is_dead() and int(context.get("combat_damage", 0)) > 0:
			_freeze([target], context)
		return
	if not target.is_dead():
		return
	if source.card_def.id == "min_v2_destroyer_demon":
		_damage(2, [player], context)
	elif _once(source):
		match source.card_def.id:
			"min_baolongwang":
				if not source.is_dead():
					_heal(3, [source], context)
			"min_fengbao_yuansu":
				_damage(2, _one(foes), context)
			"min_v2_stormhoof":
				_armor(2, context)


func _apply_catalog(source: YXMinionState, player: YXPlayerState, opponent: YXPlayerState,
		friends: Array, foes: Array, target: Variant, _action: Dictionary, context: Dictionary) -> Dictionary:
	var owner := player.player_index
	var wounded := player.hero_hit_this_turn
	var combo := player.cards_played_this_turn > 0
	var cast := not player.spell_schools_this_turn.is_empty()
	match source.card_def.id:
		"min_v2_twilight_drake":
			if player.hand.any(func(c): return c.card_def.tribe == "dragon"):
				_buff([source], 0, 2, context)
		"min_v2_azure_drake":
			var result := _draw(context)
			var card := context.get("_last_drawn_card") as YXCardInstance
			if card != null and card.card_def.card_type == "spell" and card.zone == "hand":
				card.card_def = e._copy_def_with_cost(card.card_def, maxi(0, card.card_def.cost - 1))
			return result
		"min_v2_hungry_dragon":
			if source.card_instance != null and source.card_instance.corrupted:
				_buff([source], 2, 2, context)
				_heal(2, [player], context)
		"min_v2_defias_leader":
			var bandits := _summon("tok_defias_bandit", 1, context)
			if combo and not bandits.is_empty():
				_keyword(bandits[0], "rush", context)
		"min_v2_si7_agent":
			return _damage(3 if combo else 1, [target] if target != null else [], context)
		"min_v2_alleria":
			if not _living(owner, source, "beast").is_empty():
				_keyword(source, "rush", context)
		"min_v2_grave_crawler":
			if player.dead_undead_this_turn > 1:
				_mirror(player, source.card_def, true)
		"min_v2_shambling_ghoul":
			if _damage(1, friends + foes, context).get("killed_players", []).has(opponent.player_index):
				_armor(1, context)
		"min_v2_tomb_robber":
			var pool := player.discard.filter(func(c): return c.get_id() != source.card_def.id and c.card_def.cost <= 3)
			_discover(player, pool)
		"min_v2_dark_cultist":
			var corrupt := source.card_instance != null and source.card_instance.corrupted
			_buff(_one(friends), 2 if corrupt else 0, 2, context)
			if corrupt:
				_heal(2, [player], context)
		"min_v2_banshee":
			player.spell_discount_on_turn = player.turn_count + 1
			player.scheduled_spell_discount += 1
		"min_v2_voidcaller":
			var pool := player.hand.filter(func(c): return c.card_def.tribe == "demon" and _cost(c.card_def) <= 5)
			if player.has_empty_battlefield_slot():
				var card := _pick(pool) as YXCardInstance
				if card != null:
					player.hand.erase(card)
					e.summon_from_zone(card, context)
				else:
					_summon("tok_rework_demon_2", 1, context)
		"min_v2_bone_drake":
			if source.reborn_used:
				return _draw(context)
		"min_v2_sylvanas":
			var pool := foes.filter(func(m): return _cost(m.card_def) <= 6)
			if not player.has_empty_battlefield_slot() or pool.is_empty():
				return _draw(context)
			_act("control_minion", {"target": "chosen"}, _targets(context, _one(pool)))
		"min_v2_ambush_lizard":
			if foes.any(func(m): return m.card_def.tribe == "beast"):
				_buff([source], 1, 0, context)
		"min_v2_iron_tusk":
			if not _living(owner, source, "beast").is_empty():
				_keyword(source, "rush", context)
		"min_v2_shadow_panther":
			if combo:
				_keyword(source, "stealth", context)
		"min_v2_moon_owl":
			if not _living(owner, source, "beast").is_empty():
				return _draw(context)
		"min_v2_houndmaster":
			if target == null:
				_summon("tok_xiong_taunt", 1, context)
			else:
				_buff([target], 2, 2, context)
				_keyword(target, "taunt", context)
		"min_v2_thorn_bear":
			if player.dead_beasts_this_turn > 0:
				_heal(2, [player], context)
		"min_v2_ripple_elemental", "min_v2_unbound_elemental", "min_v2_sea_witch":
			if _once(source):
				match source.card_def.id:
					"min_v2_ripple_elemental":
						_temporary(source, 1, "", context)
					"min_v2_unbound_elemental":
						_buff([source], 1, 1, context)
					"min_v2_sea_witch":
						_damage(2, _one(foes), context)
		"min_v2_ash_elemental":
			if cast:
				_armor(2, context)
		"min_v2_glacier_elemental":
			if target is YXMinionState:
				if target.frozen:
					_damage(2, [target], context)
				else:
					_freeze([target], context)
		"min_v2_arcane_soul":
			return _draw_matching(player, func(def): return def.card_type == "spell", true, context)
		"min_v2_breeze_elemental":
			if cast:
				_discover(player, _pool("elemental").filter(func(def): return def.classes.has("neutral")))
		"min_v2_thunder_elemental":
			if cast:
				return _damage(1, state.rng.shuffle(foes).slice(0, 2), context)
		"min_v2_magma_rager":
			if cast:
				_keyword(source, "rush", context)
		"min_v2_baron_geddon":
			if _damage(1, friends + foes, context).get("killed_players", []).count(opponent.player_index) >= 2:
				_armor(3, context)
		"min_v2_glacier_colossus":
			_freeze(_select_tied(foes, func(m): return state.minion_attack(m), false), context)
		"min_v2_demon_seed":
			if wounded:
				var result := _draw(context)
				if result.has("resume_actions"):
					result.resume_actions.append({"type": "damage", "value": 1, "target": "own_hero"})
				else:
					_damage(1, [player], context)
				return result
		"min_v2_succubus":
			var discard := _pick(player.hand) as YXCardInstance
			if discard != null:
				player.hand.erase(discard)
				discard.zone = "discard"
				player.discard.append(discard)
				e.queue.emit("card_discarded", source.card_def.id, "discard_action",
					[owner], {"card_id": discard.get_id(), "instance_id": discard.instance_id})
				if discard.card_def.tribe == "demon":
					return _draw(context)
		"min_v2_voidwalker":
			if wounded:
				_buff([source], 0, 1, context)
		"min_v2_fel_imp":
			if not _living(owner, source, "demon").is_empty():
				_armor(1, context)
		"min_v2_shadow_imp":
			if player.cards_played_this_turn == 1:
				return _draw_matching(player, func(def): return def.cost <= 2, false, context)
		"min_v2_soul_golem":
			_buff(_select_tied(friends, func(m): return m.health), 0, 2, context)
		"min_v2_dread_infernal":
			var local := context.duplicate()
			var amounts := {}
			var targets := friends + foes + [player, opponent]
			for character in targets:
				amounts[character] = 2 if wounded and (character == opponent or character in foes) else 1
			local["_damage_amounts"] = amounts
			return _damage(1, targets, local)
		"min_v2_chaos_lord":
			if player.friendly_life_damage_taken >= 8:
				for token in _summon("tok_emo_3_3", 1, context):
					_keyword(token, "taunt", context)
		"min_v2_scout_naga":
			if source.affected_by_friendly_spell:
				return _draw_matching(player, func(def): return def.card_type == "spell", false, context)
			return _draw(context)
		"min_v2_coral_behemoth":
			if cast:
				_heal(2, [source], context)
		"min_v2_serpent_gorgon":
			var pick := _pick(foes) as YXMinionState
			if pick != null:
				if pick.frozen:
					_damage(2, [pick], context)
				else:
					_freeze([pick], context)
		"min_v2_sea_singer":
			if cast:
				var result := _draw(context)
				var card := context.get("_last_drawn_card") as YXCardInstance
				if card != null and card.card_def.card_type == "spell":
					_armor(1, context)
				return result
		"min_v2_darkscale_assassin":
			if combo and target != null:
				return _damage(2, [target], context)
		"min_v2_deep_diviner":
			var pool: Array = e.db.get_collectible_cards().filter(func(def):
				return def.card_type == "spell" and def.classes.has(player.hero_def.hero_class) 					and not (player.hero_def.hero_class == "priest" and def.school == ("holy" if player.shadow_priest else "shadow")))
			_discover(player, pool, -1 if cast else 0)
		"min_v2_illusion_spy":
			if combo:
				return _draw(context)
		"min_v2_naga_siren":
			friends.sort_custom(func(a, b):
				var a_atk := state.minion_attack(a)
				var b_atk := state.minion_attack(b)
				return a.entry_order < b.entry_order if a_atk == b_atk else a_atk < b_atk)
			_buff(friends.slice(0, 3), 1, 1, context)
		"min_v2_coil_warlord":
			var nagas := _living(owner, source, "naga")
			nagas.sort_custom(func(a, b): return a.entry_order < b.entry_order if a.health == b.health else a.health < b.health)
			_buff(nagas.slice(0, 2), 0, 2, context)
		"min_v2_tide_empress":
			if player.spell_schools_used.size() >= 3:
				_heal(3, friends, context)
				_armor(5, context)
		_:
			push_error("Unregistered minion tactic: " + source.card_def.id)
			return {"ok": false}
	return {"ok": true}
