extends SceneTree

const Language := preload("res://scripts/forest_language.gd")
var russian := RegEx.new()


func _initialize() -> void:
	russian.compile("[А-Яа-яЁё]")
	set_meta(&"forest_menu_fixture", true)
	set_meta(&"forest_fixture", true)
	create_timer(45).timeout.connect(func(): quit(1))
	_run.call_deferred()


func _check_ui(node: Node) -> void:
	if node is Label or node is Button or node is Label3D:
		assert(russian.search(node.text) == null, str(node.get_path()) + " " + node.text)
	if node is Control:
		assert(russian.search(node.tooltip_text) == null, node.tooltip_text)
	if node is MenuButton or node is OptionButton:
		var popup: PopupMenu = node.get_popup()
		for i in popup.item_count:
			assert(russian.search(popup.get_item_text(i)) == null, popup.get_item_text(i))
	for child in node.get_children():
		_check_ui(child)


func _run() -> void:
	Language.select("ru")
	change_scene_to_file("res://start.tscn")
	await scene_changed
	var menu = current_scene
	menu.choice.select(2)
	menu.choice.item_selected.emit(2)
	assert(menu.choice.get_item_text(2) == "Лесная пойма")
	for lang in ["en", "ru", "en"]:
		Language.select(lang)
		menu._refresh_labels()
		assert(menu.choice.selected == 2 and menu.scenario == "floodplain")
		assert(menu.start_button.text == ("New game" if lang == "en" else "Новая игра"))
	assert(menu.choice.get_item_text(2) == "Forest Floodplain")
	assert(menu.description.text.contains("beavers"))
	menu.start_button.pressed.emit()
	await scene_changed
	var world = current_scene
	world.set_process(false)
	world.camera.set_process(false)
	world._finish_model_work(true)
	assert(world.settings.scenario_id == "floodplain")
	var path: String = world._save_path()
	var saved := var_to_bytes(world._world_snapshot())
	var hud = world.hud
	var panel = hud.observation_panel
	assert(hud.options_tabs.get_tab_title(1) == "World")
	hud.soil_layers.refresh(world.soil, world.water)
	hud.fungi_map.refresh()
	assert(hud._weather("Шторм · Ливень") == "Storm · Downpour")
	var beaver := -1
	for i in world.animals.species.size():
		var card: Dictionary = world.animals.inspect(i)
		if card.species_id == &"castor_fiber":
			beaver = i
		panel.show_record(card)
		_check_ui(panel)
	assert(beaver >= 0)
	var species := {}
	for i in world.trees.species.size():
		var s: int = world.trees.species[i]
		if not species.has(s):
			panel.show_record(world.trees.inspect(i))
			_check_ui(panel)
			species[s] = true
	assert(species.size() > 5)
	panel.show_record(world.fungi.inspect(0))
	_check_ui(hud)
	_check_ui(world.game_ui)
	assert(world.animals.inspect(beaver).title.begins_with("Eurasian beaver"))
	Language.select("ru")
	assert(world.animals.inspect(beaver).title.begins_with("Речной бобр"))
	assert(world._save_path() == path and var_to_bytes(world._world_snapshot()) == saved)
	print("LANGUAGE passed ", species.size(), " species · bilingual floodplain")
	quit()
