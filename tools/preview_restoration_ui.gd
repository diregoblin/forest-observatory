extends SceneTree

var world
var output := "res://artifacts/restoration-ui"
var report := {"passed": false, "captures": []}


func _initialize() -> void:
	set_meta(&"forest_fixture", true)
	set_meta(&"forest_menu_fixture", true)
	create_timer(240).timeout.connect(func(): quit(1))
	_run.call_deferred()


func native_key(name: String, down: bool) -> void:
	var code := """
import ctypes as c, sys
x=c.CDLL('libX11.so.6'); t=c.CDLL('libXtst.so.6')
x.XOpenDisplay.restype=c.c_void_p
x.XStringToKeysym.argtypes=[c.c_char_p]; x.XStringToKeysym.restype=c.c_ulong
x.XKeysymToKeycode.argtypes=[c.c_void_p,c.c_ulong]; x.XKeysymToKeycode.restype=c.c_uint
x.XFlush.argtypes=[c.c_void_p]; x.XCloseDisplay.argtypes=[c.c_void_p]
t.XTestFakeKeyEvent.argtypes=[c.c_void_p,c.c_uint,c.c_int,c.c_ulong]
d=x.XOpenDisplay(None); assert d
k=x.XKeysymToKeycode(d,x.XStringToKeysym(sys.argv[1].encode())); assert k
t.XTestFakeKeyEvent(d,k,int(sys.argv[2]),0); x.XFlush(d); x.XCloseDisplay(d)
"""
	assert(OS.execute("python3", PackedStringArray(["-c", code, name, str(int(down))])) == 0)
	for frame in 3:
		await process_frame


func key(name: String) -> void:
	await native_key(name, true)
	await native_key(name, false)


func click(point: Vector2) -> void:
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = root.get_final_transform() * point
		event.pressed = pressed
		Input.parse_input_event(event)
		await process_frame


func choose(option: OptionButton, index: int) -> void:
	await click(option.get_global_rect().get_center())
	await key("Down")
	var popup := option.get_popup()
	for attempt in 20:
		if popup.get_focused_item() == index:
			break
		await key("Up" if popup.get_focused_item() > index else "Down")
	assert(popup.get_focused_item() == index)
	await key("Return")
	assert(option.selected == index)


func capture(label: String) -> void:
	for frame in 8:
		await RenderingServer.frame_post_draw
	assert(root.get_texture().get_image().save_png(output.path_join(label + ".png")) == OK)
	report.captures.append(label)


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(output)
	root.size = Vector2i(1440, 900)
	var menu = load("res://start.tscn").instantiate()
	root.add_child(menu)
	current_scene = menu
	await capture("01-main-menu")
	assert(menu.scenario == "wasteland" and menu.continue_button.disabled)
	await click(menu.start_button.get_global_rect().get_center())
	await process_frame
	await process_frame
	world = current_scene
	assert(world.get_script().resource_path == "res://scripts/forest.gd")
	world.capture_dir = ""
	world._finish_model_work(true)
	world.paused = true
	world._process(0)
	world.set_process(false)
	world.hud.set_paused(true)
	Engine.max_fps = 30
	assert(
		RenderingServer.get_video_adapter_name().contains("3070"), "retain hardware GPU under Xvfb"
	)
	report["adapter"] = RenderingServer.get_video_adapter_name()
	await capture("02-wasteland-fieldwork")
	await choose(world.game_ui.tools, 1)
	assert(world.game_ui.tool == "plant" and world.game_ui.species_selector.visible)
	var target := Vector3.ZERO
	var screen := Vector2.ZERO
	var found := false
	for i in 12:
		var direction: Vector3 = -world.camera.global_basis.z
		direction.y = 0
		direction = direction.normalized().rotated(Vector3.UP, (i - 6) * .09)
		target = world.camera.position + direction * 3.0
		target.y = world.camera.ground_at(target)
		var empty := true
		for p in world.trees.positions:
			if Vector2(p.x - target.x, p.z - target.z).length() < 1:
				empty = false
		if not empty:
			continue
		screen = world.painterly_style.pixel_renderer.screen_position(target)
		var hit: Variant = world._ground_hit(screen)
		if hit != null and Vector2(hit.x - target.x, hit.z - target.z).length() < .3:
			found = true
			break
	assert(found, "real screen ray reaches nearby ground")
	var count: int = world.trees.species.size()
	await click(screen)
	assert(world.trees.species.size() == count + 1, "real click planted a seedling")
	await capture("03-planted-seedling")
	await choose(world.game_ui.tools, 2)
	var carbon: float = world.restoration.organic.x
	await click(screen)
	assert(world.restoration.organic.x < carbon, "real click mulched soil")
	await choose(world.game_ui.tools, 4)
	await click(screen)
	assert(world.restoration.barriers.size() == 1)
	await capture("04-field-barrier")
	await choose(world.game_ui.tools, 0)
	# Native held navigation stops behind the menu, even with polling enabled.
	await click(world.hud.options_button.get_global_rect().get_center())
	var before: Vector3 = world.camera.position
	await native_key("w", true)
	await create_timer(.2).timeout
	await native_key("w", false)
	assert(world.camera.position == before and world.paused)
	await key("Escape")
	assert(not world.hud.options_overlay.visible)
	var initial_tick: int = world.ecology_clock.ticks
	await click(world.game_ui.season_button.get_global_rect().get_center())
	assert(world.timelapse_active)
	world.set_process(true)
	await capture("05-season-timelapse")
	while world.timelapse_active:
		await process_frame
	world._finish_model_work(true)
	world.set_process(false)
	assert(world.ecology_clock.ticks > initial_tick and world.camera.walking)
	await capture("06-next-season")
	world._save_world()
	var planted: int = world.trees.planted
	# Actual save-and-menu path, then continuation from that menu.
	await click(world.hud.options_button.get_global_rect().get_center())
	var tabs: TabBar = world.hud.options_tabs.get_tab_bar()
	await click(tabs.get_global_position() + tabs.get_tab_rect(1).get_center())
	var page: VBoxContainer = world.hud.options_tabs.get_child(1).get_child(0)
	var back_button: Button = page.get_child(page.get_child_count() - 1)
	await click(back_button.get_global_rect().get_center())
	await process_frame
	menu = current_scene
	assert(menu.get_script().resource_path == "res://scripts/start_menu.gd")
	assert(not menu.continue_button.disabled)
	await click(menu.continue_button.get_global_rect().get_center())
	await process_frame
	await process_frame
	world = current_scene
	world.capture_dir = ""
	world._finish_model_work(true)
	world.set_process(false)
	assert(world.trees.planted == planted and world.restoration.barriers.size() == 1)
	report["menu_continue_roundtrip"] = true
	root.size = Vector2i(1024, 640)
	await capture("07-small-window")
	assert(world.game_ui.season_button.get_global_rect().end.x <= root.get_visible_rect().size.x)
	assert(world.game_ui.tools.get_global_rect().position.x >= 0)
	# The other starting map must launch through the same real menu path.
	await click(world.hud.options_button.get_global_rect().get_center())
	tabs = world.hud.options_tabs.get_tab_bar()
	await click(tabs.get_global_position() + tabs.get_tab_rect(1).get_center())
	page = world.hud.options_tabs.get_child(1).get_child(0)
	back_button = page.get_child(page.get_child_count() - 1)
	await click(back_button.get_global_rect().get_center())
	await process_frame
	menu = current_scene
	await choose(menu.choice, 0)
	assert(menu.scenario == "valley")
	await click(menu.start_button.get_global_rect().get_center())
	await process_frame
	await process_frame
	world = current_scene
	world.capture_dir = ""
	world._finish_model_work(true)
	world.paused = true
	world._process(0)
	world.set_process(false)
	assert(world.settings.scenario_id == "valley" and world.trees.species.size() > 10000)
	await capture("08-valley-wetland")
	report["both_scenarios_via_menu"] = true
	report["real_plant_mulch_barrier_clicks"] = true
	report["modal_blocks_navigation"] = true
	report["threaded_season"] = true
	report["passed"] = true
	FileAccess.open(output.path_join("report.json"), FileAccess.WRITE).store_string(
		JSON.stringify(report, "  ")
	)
	print("RESTORATION_UI ", JSON.stringify(report))
	quit()
