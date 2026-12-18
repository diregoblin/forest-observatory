extends "res://tools/preview_restoration_ui.gd"


func _run() -> void:
	output = "res://artifacts/river/menu"
	DirAccess.make_dir_recursive_absolute(output)
	var menu = load("res://start.tscn").instantiate()
	root.add_child(menu)
	current_scene = menu
	for size in [Vector2i(1440, 900), Vector2i(960, 540)]:
		root.size = size
		for frame in 3:
			await process_frame
		for row in [1, 0, 2]:
			await choose(menu.choice, row)
			await capture("%s-%d" % [menu.scenario, size.x])
			assert(menu.background.texture.resource_path.ends_with(menu.scenario + ".png"))
			for node in [menu.choice, menu.description, menu.start_button, menu.continue_button]:
				assert(root.get_visible_rect().encloses(node.get_global_rect()))
	await click(menu.start_button.get_global_rect().get_center())
	await scene_changed
	world = current_scene
	world.capture_dir = ""
	assert(world.settings.scenario_id == "floodplain" and world.camera.walking)
	for i in 25:
		await RenderingServer.frame_post_draw
	world.set_process(false)
	world._finish_model_work(true)
	print("LANDSCAPE_UI PASS ", world.ecology_clock.ticks, " ", world.soundscape.current)
	quit()
