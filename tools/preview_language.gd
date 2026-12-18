extends "res://tools/preview_restoration_ui.gd"


# Changing language persists a preference. Keep the interactive check isolated.
func _run() -> void:
	var isolated := ProjectSettings.globalize_path("res://artifacts/banks/isolated").simplify_path()
	if OS.get_environment("XDG_DATA_HOME").simplify_path() != isolated:
		push_error('Set XDG_DATA_HOME="$PWD/artifacts/banks/isolated" before running this preview.')
		quit(1)
		return
	output = "res://artifacts/banks/ui"
	DirAccess.make_dir_recursive_absolute(output)
	root.size = Vector2i(1440, 900)
	var menu = load("res://start.tscn").instantiate()
	root.add_child(menu)
	current_scene = menu
	await capture("menu-ru")
	await choose(menu.choice, 2)
	await click(menu.language_button.get_global_rect().get_center())
	await capture("menu-en")
	assert(menu.choice.get_item_text(2) == "Forest Floodplain" and menu.choice.selected == 2)
	var cfg := ConfigFile.new()
	var error := cfg.load(menu.Language.FILE)
	assert(error == OK and cfg.get_value("ui", "language") == "en")
	root.size = Vector2i(960, 540)
	await capture("small-en")
	for button in [
		menu.language_button, menu.title, menu.description, menu.choice, menu.continue_button
	]:
		assert(root.get_visible_rect().encloses(button.get_global_rect()))
	await click(menu.language_button.get_global_rect().get_center())
	assert(menu.title.text.begins_with("Лесная"))
	await click(menu.language_button.get_global_rect().get_center())
	root.size = Vector2i(1440, 900)
	await process_frame
	await click(menu.start_button.get_global_rect().get_center())
	await scene_changed
	world = current_scene
	world.capture_dir = ""
	await capture("walk")
	world._finish_model_work(true)
	world.paused = true
	world._process(0)
	world.set_process(false)
	world.hud.set_paused(true)
	for i in world.animals.species.size():
		var card: Dictionary = world.animals.inspect(i)
		if card.species_id == &"castor_fiber":
			world.hud.observation_panel.show_record(card)
			break
	await capture("beaver")
	world.hud.set_options_open(true)
	for i in 4:
		world.hud.options_tabs.current_tab = i
		await capture("tab-%s" % i)
	world._return_to_menu()
	await scene_changed
	menu = current_scene
	assert(menu.scenario == "floodplain" and not menu.continue_button.disabled)
	assert(menu.continue_button.text == "Continue")
	await capture("resume")
	await click(menu.language_button.get_global_rect().get_center())
	assert(menu.continue_button.text == "Продолжить")
	await click(menu.continue_button.get_global_rect().get_center())
	await scene_changed
	world = current_scene
	world.capture_dir = ""
	await capture("resume-ru")
	assert(world.settings.scenario_id == "floodplain")
	assert(world.hud.options_tabs.get_tab_title(1) == "Мир")
	world._finish_model_work(true)
	world.set_process(false)
	world.free()
	await create_timer(.55).timeout
	print("LANGUAGE_UI passed ", report.captures)
	quit()
