extends SceneTree

const RiverField := preload("res://scripts/river_field.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var config: ForestSettings = load("res://data/forest.tres").duplicate(true)
	config.extent = 80
	config.terrain_resolution = 64
	config.water_resolution = 20
	var land := ForestLandscape.new(config)
	var water := ForestWatershed.new(land)
	water.depth.fill(.2)
	water.bed.fill(0)
	water.flux_x.fill(0)
	water.flux_z.fill(0)
	var view := ForestWaterView.new()
	root.add_child(view)
	view.configure(water)
	var ear := Vector3(38, 1.7, 42)
	var k := 10 * 20 + 9
	var listen := func(point: Vector3) -> Vector3:
		return view.river.listen(point, view.bed_image, view.current_image)
	assert(listen.call(ear) == Vector3.ZERO)
	water.speaker_face = Vector2i(0, k)
	water.flux_x[k] = .1
	view.refresh(true)
	assert(listen.call(ear) == Vector3.ZERO, "Flow without head loss is quiet")
	water.depth[k] += .1
	assert(listen.call(ear) == Vector3.ZERO, "Live model must not leak before publication")
	view.refresh(true)
	var signal_at_bank: Vector3 = listen.call(ear)
	# One face at (40,42), Q=.4 m3/s, drop=.1 m. The decoy never adds foam.
	assert(is_equal_approx(signal_at_bank.y, .04 / (1 + (4 + 1.4 * 1.4) / 16)))
	assert(signal_at_bank.x == 2 and signal_at_bank.z == 0)
	assert(listen.call(ear + Vector3.UP * 35) == Vector3.ZERO)
	assert(listen.call(ear + Vector3.RIGHT * 34) == Vector3.ZERO)
	assert(view.river.pixels[4 * k] > 0)
	water.flux_x[k] *= -1
	view.refresh(true)
	assert(view.river.pixels[4 * k] < 0 and listen.call(ear) == Vector3.ZERO)
	water.depth[k] = .1
	view.refresh(true)
	assert(listen.call(ear).y > 0)
	water.flux_x[k] = 0
	water.flux_x[19] = 3
	water.depth[19] = 1
	assert(RiverField.new(water).pixels[19 * 4 + 2] == 0)
	water.flux_x[19] = 0
	water.flux_z[k] = -.13
	view.refresh(true)
	var along_z: Vector3 = listen.call(ear)
	assert(along_z.z == 2 and along_z.x == 0 and along_z.y > 0)

	var cam := ForestObserverCamera.new()
	root.add_child(cam)
	cam.configure(land, land.channel_barrier())
	cam.position = ear
	cam.surface_height = func(_point): return 0.0
	cam.water_surface = view.display_stage_at
	var field := ForestWindField.new()
	field.configure(config)
	var marker := Label3D.new()
	root.add_child(marker)
	marker.position = ear + Vector3.LEFT * 2
	var mix := preload("res://scripts/soundscape.gd").new()
	root.add_child(mix)
	mix.configure(cam, view, field, true)
	var mask := Image.create(2, 2, false, Image.FORMAT_RF)
	mask.fill(Color.BLACK)
	mix.update(.4, false, mask, 0, marker)
	assert(mix.rain_amount == 0 and mix.brook.volume_db > -40)
	assert(mix.speaker.volume_db > -30 and mix.speaker.position == marker.position)
	for voice in [mix.speaker, mix.brook, mix.leaves, mix.rain, mix.rush]:
		assert(voice.stream.loop and voice.stream.get_length() >= 10)
	marker.hide()
	mask.fill(Color.WHITE)
	mix.update(3, false, mask, 0, marker)
	assert(mix.rain_amount == 1 and mix.rain.volume_db > -20 and mix.speaker.volume_db < -70)
	cam.move_input(Vector3.RIGHT, false, .1)
	assert(mix.step_count == 0)
	var walking := cam.set_walking(true)
	assert(walking)
	for i in 4:
		cam.move_input(Vector3.RIGHT, false, .1)
	assert(mix.step_count == 1 and mix.last_medium == "wade")
	assert(view.wakes[-1].x == cam.position.x and view.wakes[-1].y == cam.position.z)
	await physics_frame
	await process_frame
	mix.update(.1, true, mask, 0, marker)
	for i in 4:
		cam.move_input(Vector3.RIGHT, false, .1)
	assert(mix.step_count == 1)
	assert(mix.brook.stream_paused)
	assert(mix.steps[0].stream_paused)
	water.depth.fill(0)
	water.flux_z.fill(0)
	view.refresh(true)
	for snow in [0.0, .01]:
		mix.update(.5, false, mask, snow, marker)
		for i in 4:
			cam.move_input(Vector3.RIGHT, false, .1)
		assert(mix.last_medium == ("snow" if snow > 0 else "litter"))
	mix.reset()
	assert(mix.step_count == 3 and view.wakes[-1].z < 0 and mix.rush.volume_db == -80)
	view.track_swimmers({0: ear}, ear)
	view.track_swimmers({0: ear + Vector3.UP}, ear)
	view.track_swimmers({0: ear + Vector3.RIGHT * 5}, ear)
	assert(view.wakes[-1].z < 0, "Bob and teleport are not swimming")
	view.track_swimmers({0: ear + Vector3.RIGHT * 5.3}, ear)
	assert(view.wakes[-1].z == 0 and view.wakes[-2].z < 0)
	view.track_swimmers({}, ear)
	assert(view.last_swim.is_empty())
	print("SOUNDSCAPE passed")
	for voice in mix.get_children():
		voice.stop()
	await create_timer(.45).timeout
	for node in [mix, marker, cam, view]:
		node.free()
	await create_timer(.2).timeout
	quit()
