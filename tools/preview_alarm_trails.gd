extends "res://tools/preview_weather_life.gd"

var drawn_frames := 0


func _on_frame_drawn() -> void:
	drawn_frames += 1


func rendered_frame() -> void:
	var before := drawn_frames
	RenderingServer.force_draw()
	await process_frame
	assert(drawn_frames > before)


func photo(label: String) -> Image:
	for i in 8:
		await rendered_frame()
	var image := root.get_texture().get_image()
	assert(image.save_png(output.path_join(label + ".png")) == OK)
	return image


func _initialize() -> void:
	RenderingServer.frame_post_draw.connect(_on_frame_drawn)
	output = "res://artifacts/alarm-trails-visual"
	create_timer(90).timeout.connect(func(): quit(1))
	_run.call_deferred()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(output)
	scene = load("res://scripts/forest.gd").new()
	scene.paused = true
	scene.use_model_worker = false
	root.add_child(scene)
	scene.set_process(false)
	scene.camera.set_process(false)
	scene.capture_dir = ""
	scene.hud.visible = false
	Engine.max_fps = 30
	var bird := -1
	var predator := -1
	for id in scene.animals.species.size():
		var d = scene.animals.definitions[scene.animals.species[id]]
		if d.alarm_call_radius_m > 0:
			bird = id
		if d.trophic_role == &"predator":
			predator = id
	assert(bird >= 0 and predator >= 0)
	var source := Vector3(280, 0, 320)
	for id in [bird, predator]:
		var p: Vector3 = source + (Vector3.RIGHT * 10 if id == predator else Vector3.ZERO)
		p.y = scene.land.height_at(p.x, p.z)
		scene.animals.positions[id] = p
		scene.animals.previous_positions[id] = p
		scene.animals.path_history[id] = {
			"points": PackedVector3Array([p]), "times": PackedFloat64Array([0])
		}
		scene.animals.actions[id] = "rest"
	scene._reset_presentation()
	scene.camera.position = scene.animals.positions[bird] + Vector3(-5, 3, 7)
	scene.camera.look_at(scene.animals.positions[bird] + Vector3.UP)
	scene.use_model_worker = true
	scene.paused = false
	scene._process(scene.settings.ecology_step_s)
	assert(scene.model_work_active)
	print("VISUAL_WORKER_STARTED")
	var busy_frames := 0
	for i in 5:
		scene._process(.001)
		busy_frames += int(scene.model_work_active)
		await rendered_frame()
	print("VISUAL_BUSY_FRAMES ", busy_frames)
	scene._finish_model_work(true)
	scene.paused = true
	assert(scene.animals.alarm_serial > 0)
	scene.presentation_s = scene.presentation_frames[-1].end_s
	scene._draw_presentation()
	var calls_before: int = scene.habitat_view.alarm_play_count
	print("VISUAL_ALARM_READY")
	var saved: Dictionary = scene._world_snapshot()
	assert(scene._restore_world(saved))
	assert(scene.habitat_view.alarm_audio_serial == saved.scene.alarm_audio_serial)
	# Both save validation layers reject a fabricated future serial atomically.
	var bad := saved.duplicate(true)
	bad.scene.presentation.frames[-1].alarms[0].serial = scene.animals.alarm_serial + 1
	assert(not scene._restore_world(bad) and scene._world_snapshot() == saved)
	# Make events due in displayed time, then save the consumed cursor.
	scene.paused = false
	scene._draw_presentation()
	assert(scene.habitat_view.alarm_play_count > calls_before)
	scene.paused = true
	saved = scene._world_snapshot()
	var played: int = scene.habitat_view.alarm_play_count
	assert(scene._restore_world(saved))
	scene.paused = false
	scene._draw_presentation()
	assert(scene.habitat_view.alarm_play_count == played)
	scene.paused = true
	var frozen := models()
	await photo("01-alarm-flight")
	# Deliberately seeded worn strip isolates the existing terrain/grass mask.
	var base := Vector3(280, 0, 320)
	for z in range(306, 339, 2):
		scene.habitat.traffic[scene.water.index_at(280, z)] = 1
	scene.terrain.refresh_traffic(scene.habitat)
	scene.camera.position = Vector3(273, scene.land.height_at(273, 321) + 2.8, 321)
	scene.camera.look_at(Vector3(281, scene.land.height_at(281, 320) + .2, 320))
	frozen = models()
	await photo("02-worn-trail")
	assert(models() == frozen)
	report = {
		"passed": true,
		"busy_frames": busy_frames,
		"alarm_serial": scene.animals.alarm_serial,
		"audio_save_cursor_no_replay": true,
		"forward_plus": RenderingServer.get_current_rendering_method(),
		"boundary":
		(
			"Controlled source placement and seeded worn strip; rendering/persistence checks, "
			+ "no natural trail-emergence claim."
		)
	}
	FileAccess.open(output.path_join("report.json"), FileAccess.WRITE).store_string(
		JSON.stringify(report, "  ")
	)
	print("ALARM_TRAILS_VISUAL ", JSON.stringify(report))
	quit()
