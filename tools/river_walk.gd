extends SceneTree
## Short in-engine Foley and river capture. No user saves, external soundtrack
## or simulated input events: same movement handler as WASD.

const FPS := 24
const SECONDS := 26
var scene


func _initialize() -> void:
	create_timer(90).timeout.connect(func(): quit(1))
	_run.call_deferred()


func _run() -> void:
	set_meta(&"forest_scenario", "floodplain")
	scene = load("res://scripts/forest.gd").new()
	root.add_child(scene)
	scene.camera.set_process(false)
	scene.capture_dir = ""
	scene.hud.visible = false
	scene.game_ui.visible = false
	Engine.max_fps = 24
	var cam: ForestObserverCamera = scene.camera
	var sound = scene.soundscape
	var busy := 0
	var steps := 0
	var start := Vector3(scene.land.channel_x(83) - 7.6, 0, 83)
	cam.set_walking(false)
	var wet_steps := 0
	var max_rain := 0.0
	var swimmers := 0
	var falls := 0
	var start_ticks: int = scene.ecology_clock.ticks
	for i in SECONDS * FPS:
		var t := float(i) / FPS
		if t < 5:
			cam.position = Vector3(56.65 - .15 * t, 8.73, 74.0 - .31 * t)
			cam.look_at(Vector3(58.6, 7.32, 64))
		elif t < 12:
			if i == 5 * FPS:
				cam.position = start
				var walking := cam.set_walking(true)
				assert(walking)
			var down := smoothstep(6.5, 9.3, t) * (1.0 - smoothstep(10.2, 12.2, t))
			cam.look_at(cam.position + Vector3(1, -.20 - 2.55 * down, -.38))
			if t > 5.4 and t < 9.3:
				cam.move_input(Vector3.FORWARD, false, 1.0 / FPS)
			if t > 9.65 and t < 10.9:
				cam.move_input(Vector3.BACK, false, 1.0 / FPS)
		elif t < 17.0:
			if i == 12 * FPS:
				cam.set_walking(false)
			cam.position = Vector3(55.2 + .19 * (t - 12), 9.12, 91.5)
			cam.look_at(Vector3(53.2, 6.64, 86.8))
		else:
			cam.position = Vector3(53.3 + .07 * (t - 17), 8.21, 84.4 - .23 * (t - 17))
			cam.look_at(Vector3(54.2, 6.85, 74))
		if i == 9 * FPS:
			scene._toggle_rain()
		await RenderingServer.frame_post_draw
		if scene.model_work_active:
			busy += 1
		var emitted: Array = scene.vegetation.treefall.emitted
		while falls < emitted.size():
			print("TREE ", snappedf(t, .01), " ", emitted[falls])
			falls += 1
		max_rain = maxf(max_rain, sound.rain_amount)
		if sound.step_count > steps and sound.last_medium == "wade":
			wet_steps += 1
		if not scene.animals_view.displayed_swimmers.is_empty():
			swimmers += 1
		if sound.step_count > steps or i % FPS == 0:
			steps = sound.step_count
			print(
				"WALK ",
				snappedf(t, .01),
				" ",
				cam.position,
				" ",
				steps,
				" ",
				sound.last_medium,
				" ",
				sound.current,
				" rain ",
				sound.rain_amount,
				" swimmers ",
				scene.animals_view.displayed_swimmers
			)
	scene.set_process(false)
	scene._finish_model_work(true)
	print(
		"WALK SUMMARY wet_steps=", wet_steps, " max_rain=", max_rain, " swimmer_frames=", swimmers
	)
	assert(max_rain > .4 and swimmers > 0)
	assert(steps > wet_steps and wet_steps > 0 and busy > 0)
	assert(scene.ecology_clock.ticks > start_ticks)
	print(
		"RIVER WALK busy=",
		busy,
		" ticks=",
		scene.ecology_clock.ticks - start_ticks,
		" steps=",
		steps,
		" wakes=",
		scene.water_view.wakes
	)
	scene.free()
	quit()
