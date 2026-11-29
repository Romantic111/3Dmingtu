extends SceneTree

const Registry = preload("res://scripts/ui/asset_registry.gd")
const CatalogCard = preload("res://scripts/ui/components/catalog_card.gd")
const CardView = preload("res://scripts/ui/components/card_view.gd")
const Database = preload("res://scripts/data/card_database.gd")
const Library := "res://data/card_library_v0.1.2.json"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var library: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Library))
	var database := Database.load_from_path(Library)
	var fingerprints := {}
	var refreshed_art := 0
	var errors: Array[String] = []
	library["system_cards"] = [{"id": "sys_haqi"}]
	for group in ["minions", "spells", "equipment", "tokens", "system_cards"]:
		for entry in library[group]:
			var card_id := str(entry["id"])
			var art := Registry.card_illustration(card_id) as AtlasTexture
			if art == null or art.atlas == null or art.atlas.get_width() < 400 or art.atlas.get_height() < 400:
				errors.append("缺失有效插画：" + card_id)
				continue
			var key := art.atlas.resource_path + str(art.region)
			if fingerprints.has(key):
				errors.append("插画格重复：" + card_id)
			fingerprints[key] = true
			if art.atlas.resource_path.get_file() in ["cards-23.png", "cards-24.png", "cards-25.png", "min_haizhigenamei.png"]:
				refreshed_art += 1
			if entry.get("tribe") == "dragon" and not card_id.begins_with("min_v2_") and not art.atlas.resource_path.ends_with("cards-09.png") and not (card_id == "min_sandaihuolongwang" and art.atlas.resource_path.ends_with("cards-14.png")):
				errors.append("龙族未使用新插画：" + card_id)
	if refreshed_art != 35:
		errors.append("本批次应有 35 张卡使用新版插画，实际 %d 张" % refreshed_art)
	var hero := Registry.hero_portrait("hero_aoruilian")
	if hero == null or not hero.resource_path.ends_with("/hero_aoruilian.png"):
		errors.append("奥瑞利安·索尔未使用新立绘")
	if Registry.hero_portrait("hero_feitong_shadow") == null:
		errors.append("暗牧绯瞳缺失立绘")
	var display := HBoxContainer.new()
	display.position = Vector2(24, 40)
	display.add_theme_constant_override("separation", 22)
	root.add_child(display)
	for card_id in ["min_v2_sylvanas", "min_v2_twilight_drake", "spl_shenyuan_zhaohuan", "equip_junhengzhijian", "min_haizhigenamei", "spl_v2_mana_disruption", "min_minion_missing", "min_xuedingledemaomao", "min_yanlongshou", "spl_hanbing_jian", "sys_haqi"]:
		var definition := database.get_card(card_id)
		if definition == null:
			if card_id == "min_minion_missing" and Registry.card_illustration(card_id) != null:
				errors.append("未知卡牌不应取到插画")
			continue
		var data := {
			"card_id": definition.id,
			"name": definition.name,
			"card_type": definition.card_type,
			"cost": definition.cost,
			"attack": definition.attack,
			"health": definition.health,
			"rarity": definition.rarity,
		}
		var card = CardView.new()
		card.setup(data, false, Vector2(176, 238))
		display.add_child(card)
		var picture := card.get_node("CardIllustration") as TextureRect
		if not picture.texture is AtlasTexture:
			errors.append("手牌未显示卡牌插画：" + card_id)
		var legendary := definition.rarity == "legendary"
		var frame_name := "legendary-%s-frame" % definition.card_type
		var frame := card.get_node_or_null("QualityFrame") as TextureRect
		var special_frame := frame != null and frame.texture.resource_path.ends_with("/" + frame_name + ".png")
		if special_frame != legendary:
			errors.append("专属传说卡框适用范围错误：" + card_id)
		if card_id in ["min_v2_sylvanas", "min_v2_twilight_drake"]:
			var catalog := CatalogCard.new()
			catalog.setup(definition, Vector2(176, 238))
			display.add_child(catalog)
			_check_catalog_window(catalog, frame_name if legendary else "catalog-frame", errors)
		if definition.card_type == "minion":
			var tile = CardView.new()
			tile.custom_minimum_size = Vector2(90, 86)
			tile.setup_battlefield(data, false, false, {})
			display.add_child(tile)
			var hex_art := tile.get_node("HexIllustration") as Polygon2D
			var hand_art := picture.texture as AtlasTexture
			if hand_art == null or hex_art.texture != hand_art.atlas or not hand_art.region.has_point(hex_art.uv[0]):
				errors.append("场上与手牌插画不一致：" + card_id)
	var capture := "--capture-card-art" in OS.get_cmdline_user_args()
	var types := HBoxContainer.new()
	types.position = Vector2(24, 302)
	types.add_theme_constant_override("separation", 22)
	root.add_child(types)
	for id in ["min_v2_sylvanas", "spl_shenyuan_zhaohuan", "equip_junhengzhijian", "min_haizhigenamei"]:
		var definition := database.get_card(id)
		var expanded := CatalogCard.new()
		types.add_child(expanded)
		expanded.setup(definition, Vector2(232, 344), true)
		var expected := "legendary-%s-frame" % definition.card_type if definition.rarity == "legendary" else "catalog-frame"
		_check_catalog_window(expanded, expected, errors)
	if capture:
		await process_frame
		await RenderingServer.frame_post_draw
		if root.get_texture().get_image().save_png("res://.godot/card-illustration-preview.png") != OK:
			errors.append("预览截图保存失败")
	for item in errors:
		push_error(item)
	print("卡牌插画覆盖：%d 张；失败：%d" % [fingerprints.size(), errors.size()])
	quit(0 if errors.is_empty() else 1)


func _check_catalog_window(catalog: Control, frame_name: String, errors: Array[String]) -> void:
	var frame := catalog.get_node("CatalogFrame") as TextureRect
	var material := frame.material as ShaderMaterial
	var mask := material.get_shader_parameter("artwork_mask") as Texture2D
	var expected := frame_name + "-art-mask.png"
	if not frame.texture.resource_path.ends_with("/" + frame_name + ".png"):
		errors.append("图鉴卡框素材与卡牌类型不符：" + frame_name)
	if frame_name == "legendary-minion-frame":
		var trim := material.get_shader_parameter("frame_trim_mask") as Texture2D
		if trim == null or not bool(material.get_shader_parameter("trim_frame")):
			errors.append("传说随从卡框缺少外缘裁切")
		else:
			var trim_pixels := trim.get_image()
			if trim_pixels.get_pixel(0, 0).r > 0.05 or trim_pixels.get_pixelv(trim_pixels.get_size() / 2).r < 0.95:
				errors.append("传说随从卡框裁切误伤内容或留下出血")
	if mask == null or not mask.resource_path.ends_with("/" + expected):
		errors.append("目录卡框缺少匹配的插画遮罩")
		return
	var pixels := mask.get_image()
	var mask_size := Vector2(pixels.get_size())
	if pixels.get_pixelv(Vector2i(mask_size * Vector2(0.5, 0.28))).r < 0.95:
		errors.append("插画遮罩覆盖了中央开窗")
	for protected in [Vector2(0.097, 0.081), Vector2(0.5, 0.055), Vector2(0.5, 0.55), Vector2(0.95, 0.28)]:
		if pixels.get_pixelv(Vector2i(mask_size * protected)).r > 0.05:
			errors.append("插画遮罩溢出至费用、铭牌或卡框边缘")
