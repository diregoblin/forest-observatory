extends SceneTree

## Render menu art in the actual default style and leave the candidate frames
## in artifacts. Never open a save or write the shipped art directory here.
const OUTPUT := "res://artifacts/river/postcards"


func _initialize() -> void:
	create_timer(180).timeout.connect(func(): quit(1))
	_run.call_deferred()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(OUTPUT)
	root.size = Vector2i(1440, 900)
	for scenario in ["valley", "wasteland", "floodplain"]:
		if (
			not OS.get_environment("FOREST_MAP").is_empty()
			and OS.get_environment("FOREST_MAP") != scenario
		):
			continue
		set_meta(&"forest_scenario", scenario)
		var scene = load("res://scripts/forest.gd").new()
		root.add_child(scene)
		scene.capture_dir = ""
		scene.set_process(false)
		scene.camera.set_process(false)
		scene.hud.visible = false
		scene.game_ui.visible = false
		Engine.max_fps = 15
		scene.water.step(6)
		scene.water_view.refresh(true)
		scene.vegetation.advance_weather(.3)
		scene.vegetation.wind.apply(scene.water_view.material_override)
		scene.water_view.material_override.set_shader_parameter("ripple_time_s", 1.8)
		var cam: ForestObserverCamera = scene.camera
		cam.set_walking(false)
		for view in 3:
			if scenario == "floodplain":
				var z: float = [74, 89, 100][view]
				var x: float = scene.land.channel_x(z)
				var p := Vector3(x, 0, z)
				p.y = scene.water_view.display_stage_at(p).x
				var eye := p + Vector3(3.3 if view != 1 else -3.3, 1.6, 0)
				eye.y = maxf(eye.y, cam.ground_at(eye) + 1.65)
				cam.position = eye
				cam.look_at(Vector3(scene.land.channel_x(z - 10) - 2.25, p.y + .5, z - 10))
			elif view == 2:
				cam.view_spring()
				cam.rotate_y(.29)
			else:
				var z := 338.0 if view == 0 else 242.0
				var x: float = scene.land.channel_x(z)
				var pos := Vector3(x - (9 if view == 0 else 27), 0, z)
				pos.y = cam.ground_at(pos) + (2.4 if view == 0 else 13)
				cam.position = pos
				var aim := Vector3(scene.land.channel_x(z - 38) - 12, 0, z - 38)
				aim.y = cam.ground_at(aim) + 2.0
				cam.look_at(aim)
			for hour in [6, 12, 19]:
				var light := ForestClimate.sample(0, 135, 60, hour)
				light.cloud_cover = .27
				light.weather_time_s = 13.25
				scene.atmosphere.set_season(light)
				scene.painterly_style._process(0)
				for frame in 6:
					await RenderingServer.frame_post_draw
				var path := OUTPUT.path_join("%s-%d-%d.png" % [scenario, view, hour])
				var result := root.get_texture().get_image().save_png(path)
				assert(result == OK)
				print("LANDSCAPE ", path)
		scene.free()
		await process_frame
	quit()
