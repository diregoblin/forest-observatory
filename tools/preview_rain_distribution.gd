extends "res://tools/preview_ground_turf.gd"

const Distribution = preload("res://tools/check_rain_distribution.gd")


func _initialize() -> void:
	output = "res://artifacts/rain-distribution"
	create_timer(90).timeout.connect(func(): quit(1))
	_run.call_deferred()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(output)
	root.size = Vector2i(960, 600)
	Engine.max_fps = 20
	scene = load("res://scripts/forest.gd").new()
	scene.paused = true
	root.add_child(scene)
	scene.capture_dir = ""
	scene._finish_model_work(true)
	scene.set_process(false)
	scene.camera.set_process(false)
	scene.hud.visible = false
	scene.camera.view(1)
	var frozen := model_bytes()
	var particles: GPUParticles3D = scene.atmosphere.rain_particles
	particles.speed_scale = 1
	particles.use_fixed_seed = true
	particles.seed = 2913
	var material: ShaderMaterial = particles.process_material
	# Uniform rainfall isolates drop placement from advected wet/dry patches.
	material.set_shader_parameter("spatial_rain", false)
	material.set_shader_parameter("spatial_wind_enabled", false)
	material.set_shader_parameter("fall_direction", Vector3(0, -1, 0))
	var source := FileAccess.get_file_as_string("res://shaders/precipitation.gdshader")
	var initializer := Distribution.initializer_from(source)
	var production_shader: Shader = material.shader
	for legacy in [true, false]:
		var shader := Shader.new()
		shader.code = (
			source.replace(initializer, Distribution.LEGACY_INITIALIZER) if legacy else source
		)
		# Same counter and seed in both real particle renderers.
		shader.code = shader.code.replace("NUMBER", "(NUMBER + 100000u)")
		material.shader = shader
		particles.restart()
		particles.emitting = true
		for frame in 40:
			await RenderingServer.frame_post_draw
		var label := "legacy" if legacy else "fixed"
		for frame in 24:
			await RenderingServer.frame_post_draw
			var image := root.get_texture().get_image()
			assert(image.save_png(output.path_join("%s-%03d.png" % [label, frame])) == OK)
	material.shader = production_shader
	# Exercise the actual shader with spatial rain and wind reenabled.
	material.set_shader_parameter("spatial_rain", true)
	material.set_shader_parameter("spatial_wind_enabled", true)
	for frame in 8:
		await RenderingServer.frame_post_draw
	particles.speed_scale = 0
	for frame in 3:
		await RenderingServer.frame_post_draw
	var paused := root.get_texture().get_image()
	for frame in 4:
		await RenderingServer.frame_post_draw
	assert(difference(paused, root.get_texture().get_image()) < .00001, "Paused rain stays still")
	assert(model_bytes() == frozen, "Rain preview cannot mutate model state")
	var report := {
		"passed": true,
		"renderer": RenderingServer.get_current_rendering_method(),
		"gpu": RenderingServer.get_video_adapter_name(),
		"frames_per_version": 24,
		"counter_offset": 100000,
		"seed": 2913,
		"model_unchanged": true,
		"pause_checked": true
	}
	FileAccess.open(output.path_join("preview.json"), FileAccess.WRITE).store_string(
		JSON.stringify(report, "\t")
	)
	print("RAIN_DISTRIBUTION_RENDER ", JSON.stringify(report))
	scene.free()
	quit()
