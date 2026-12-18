extends "res://tools/preview_ground_turf.gd"


func _initialize() -> void:
	output = "res://artifacts/river/" + OS.get_environment("RIVER_LABEL")
	create_timer(120).timeout.connect(func(): quit(1))
	_run.call_deferred()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(output)
	set_meta(&"forest_scenario", "floodplain")
	scene = load("res://scripts/forest.gd").new()
	root.add_child(scene)
	scene.capture_dir = ""
	scene.set_process(false)
	scene.camera.set_process(false)
	scene.hud.visible = false
	scene.game_ui.visible = false
	Engine.max_fps = 18
	scene.water.step(6.0)
	scene.water_view.refresh(true)
	var w: ForestWatershed = scene.water
	print("RIVER ", w.cell_size, " ", Array(w.flux_z).max(), " ", scene.camera.position)
	var frozen := model_bytes()
	var climate := ForestClimate.sample(0, 155, 60, 12)
	climate.cloud_cover = .18
	climate.weather_time_s = 13.25
	scene.atmosphere.set_season(climate)
	scene.vegetation.advance_weather(.3)
	scene.vegetation.wind.apply(scene.water_view.material_override)
	scene.water_view.material_override.set_shader_parameter("ripple_time_s", 1.8)
	for z in [18, 35, 55, 74, 89, 100, 117]:
		var x: float = scene.land.channel_x(z)
		var point := Vector3(x, 0, z)
		var stage: Vector2 = scene.water_view.display_stage_at(point)
		var bank := 1 if z % 2 == 0 else -1
		point.y = stage.x
		var target := Vector3(scene.land.channel_x(z - 10), point.y + .5, z - 10)
		var eye := point + Vector3(3.3 * bank, 1.6, 0)
		eye.y = maxf(eye.y, scene.camera.ground_at(eye) + 1.65)
		print("BANK ", z, " ", eye, " ", target, " ", w.beaver_target(Vector2(x, z)))
		print(
			"POWER ",
			scene.water_view.river.listen(
				eye, scene.water_view.bed_image, scene.water_view.current_image
			)
		)
		scene.camera.position = eye
		scene.camera.look_at(target)
		await photo("river-%d" % z, true)
	assert(frozen == model_bytes())
	print("RIVER PASS ", phases)
	scene.free()
	quit()
