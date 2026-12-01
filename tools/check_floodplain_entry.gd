extends SceneTree

## Never touch the user's save files. Take the same menu selection/new-game
## path as the player, then examine the committed camera and engine models.
func _initialize() -> void:
	set_meta(&"forest_menu_fixture", true)
	set_meta(&"forest_fixture", true)
	_run.call_deferred()


func _run() -> void:
	change_scene_to_file("res://start.tscn")
	await scene_changed
	var menu = current_scene
	var row := -1
	for i in menu.choice.item_count:
		if menu.choice.get_item_text(i) == "Лесная пойма":
			row = i
	assert(row >= 0)
	menu.choice.select(row)
	menu.choice.item_selected.emit(row)
	assert(menu.scenario == "floodplain" and menu.description.text.contains("берег"))
	menu.start_button.pressed.emit()
	await scene_changed
	var world = current_scene
	world.set_process(false)
	world.camera.set_process(false)
	assert(world.settings.scenario_id == "floodplain")
	assert(world._save_path() != ForestScenarios.save_path("valley"))
	var family: Vector2 = world.animals.lodge_position
	assert(world.camera.walking)
	assert(Vector2(world.camera.position.x, world.camera.position.z).distance_to(family) < 12)
	var popup: PopupMenu = world.hud.view_selector.get_popup()
	for i in popup.item_count:
		if popup.get_item_text(i) == "Бобровая хатка":
			popup.id_pressed.emit(popup.get_item_id(i))
			assert(not world.camera.walking)
			print("FLOODPLAIN_ENTRY passed ", family)
			quit(0)
			return
	push_error("Missing lodge viewpoint")
	quit(1)
