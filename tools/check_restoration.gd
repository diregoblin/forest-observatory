extends SceneTree

var world
var report := {"passed": false}


func _initialize() -> void:
	set_meta(
		&"forest_scenario", "valley" if OS.get_cmdline_user_args().has("--valley") else "wasteland"
	)
	set_meta(&"forest_fixture", true)
	create_timer(180).timeout.connect(func(): quit(1))
	_run.call_deferred()


func advance(ticks: int) -> void:
	for i in ticks:
		world.ecology_clock.request(world.settings.ecology_step_s)
		assert(world.ecology_clock.step())
		world._coupled_tick(world.ecology_clock.sample())


func _run() -> void:
	world = load("res://main.tscn").instantiate()
	world.paused = true
	root.add_child(world)
	world.set_process(false)
	world.camera.set_process(false)
	assert(world.restoration != null and world.camera.walking)
	if OS.get_cmdline_user_args().has("--beaver-bed"):
		assert(world.settings.scenario_id == "valley")
		_check_beaver_bed()
		quit()
		return
	assert(
		world.trees.species.size() < (1500 if world.settings.scenario_id == "wasteland" else 24000)
	)
	var wetland: Vector2 = world.land.wetland_center()
	assert(world.water.depth[world.water.index_at(wetland.x, wetland.y)] > .1)
	var wetland_species := 0
	for which in world.trees.species:
		if world.settings.plants[which].wetland_only:
			wetland_species += 1
	assert(wetland_species > 0)
	report["wasteland_plants"] = world.trees.species.size()
	report["wetland_plants"] = wetland_species
	var budget: PackedFloat64Array = world._ecosystem_budget()
	# Same native growth path, identical supplied water and no evaporative demand.
	# Only habitat saturation changes; wetland stress must respond independently.
	var context := {"dt": ForestClimate.DAY_S * 10, "water_dt": 0.0}
	var cells: int = world.water.resolution * world.water.resolution
	var zeros := PackedFloat64Array()
	zeros.resize(cells)
	var wet := zeros.duplicate()
	wet.fill(.9)
	var dry := zeros.duplicate()
	dry.fill(.05)
	context.demand = zeros
	context.supplied = zeros
	context.depth = zeros
	context.saturation = wet
	context.local_evaporation = PackedFloat64Array()
	context.local_evaporation.resize(world.trees.species.size())
	context.local_growth = context.local_evaporation
	context.leaves = PackedFloat64Array()
	context.leaves.resize(world.settings.plants.size())
	context.leaves.fill(1)
	context.seasonal_death = PackedByteArray()
	context.seasonal_death.resize(world.settings.plants.size())
	var state: Dictionary = world.trees._physiology_state()
	state.stress = state.stress.duplicate()
	state.stress.fill(0)
	var traits: Array = world.trees._physiology_traits(world.ecology_clock.sample())
	var moist: Dictionary = world.trees._physiology_kernel.growth(state, traits, context)
	context.saturation = dry
	var arid: Dictionary = world.trees._physiology_kernel.growth(state, traits, context)
	var checked := 0
	for i in world.trees.species.size():
		if world.settings.plants[world.trees.species[i]].wetland_only:
			assert(arid.stress[i] > moist.stress[i] + .2)
			checked += 1
	assert(checked > 0)
	report["wetland_dry_control"] = checked
	var point := Vector3(world.camera.position.x + 3, 0, world.camera.position.z)
	for candidate in 100:
		var empty := true
		for p in world.trees.positions:
			if Vector2(p.x - point.x, p.z - point.z).length() < 1:
				empty = false
		if empty:
			break
		point.x += 1
	point.y = world.land.height_at(point.x, point.z)
	var old_count: int = world.trees.species.size()
	print("PLANT ", world.restoration.command("plant", point, "birch"))
	assert(world.trees.species.size() == old_count + 1)
	assert(world.trees.planted == 1 and world.trees.metrics().carbon_error_kg < 1e-6)
	var count: int = world.trees.species.size()
	world.restoration.command("plant", point, "birch")
	assert(world.trees.species.size() == count, "occupied location rejects duplicate")
	world.restoration.command("mulch", point)
	world.restoration.command("collect", point)
	assert(world.restoration.organic.x > 11.5, "litter really collected after mulching")
	var p: Vector3 = Vector3(world.land.channel_x(wetland.y), 0, wetland.y)
	world.restoration.command("barrier", p)
	assert(world.water.barriers.size() == 1)
	for e in 3:
		assert(
			absf(world._ecosystem_budget()[e] - budget[e]) < 1e-5,
			"interventions conserve CNP including supplies"
		)
	advance(12)
	var snapshot: Dictionary = world._world_snapshot()
	assert(world._restore_world(snapshot), "restore after planting/erosion")
	advance(2)
	var continued: Dictionary = world._world_snapshot().models
	assert(world._restore_world(snapshot))
	advance(2)
	assert(world._world_snapshot().models == continued, "bitwise continuation")
	var unchanged: Dictionary = world._world_snapshot()
	var corrupt := unchanged.duplicate(true)
	corrupt.models.restoration.supplies.birch = -1
	assert(not world._restore_world(corrupt) and world._world_snapshot() == unchanged)
	corrupt = unchanged.duplicate(true)
	corrupt.models.water.bed[0] += .1
	assert(not world._restore_world(corrupt) and world._world_snapshot() == unchanged)
	corrupt = unchanged.duplicate(true)
	corrupt.models.restoration.barriers[0].crest += 1.0
	assert(not world._restore_world(corrupt) and world._world_snapshot() == unchanged)
	corrupt = unchanged.duplicate(true)
	corrupt.models.animals.version = -1
	assert(not world._restore_world(corrupt) and world._world_snapshot() == unchanged)
	world.restoration.command("remove_barrier", p)
	assert(world.water.barriers.size() == world.water.beaver_sticks().size())
	world._begin_timelapse()
	assert(world.timelapse_active and world.timelapse_target_tick > world.ecology_clock.ticks)
	while world.timelapse_active:
		world._process_timelapse(.1)
		await process_frame
	assert(world.ecology_clock.ticks == world.timelapse_target_tick)
	assert(world.camera.walking)
	assert(absf(world.water.balance_error()) < 1e-6)
	for e in 3:
		assert(absf(world._ecosystem_budget()[e] - budget[e]) < 1e-4)
	world._begin_timelapse()
	world._advance_season_batch()
	world._cancel_timelapse()
	assert(not world.timelapse_active and world.ecology_clock.ticks < world.timelapse_target_tick)
	report["passed"] = true
	report["finite_supplies_cnp"] = true
	report["deterministic_save"] = true
	report["atomic_rejection"] = true
	report["real_season_ticks"] = true
	report["cancel_timelapse"] = true
	report["soil_moved_kg"] = world.restoration.moved_kg
	(
		FileAccess
		. open(
			"res://artifacts/restoration-%s-check.json" % world.settings.scenario_id,
			FileAccess.WRITE
		)
		. store_string(JSON.stringify(report, "  "))
	)
	print("RESTORATION_CHECK ", JSON.stringify(report))
	world.queue_free()
	await process_frame
	quit()


func _check_beaver_bed() -> void:
	# Observe where the actual native sediment solver is moving the bed, then
	# use that face to detect a stuck-in-world-space wooden layer.
	var w: ForestWatershed = world.water
	var base := w.bed.duplicate()
	advance(2)
	var best := Vector2i(-1, -1)
	var biggest := 0.0
	for k in w.bed.size():
		for axis in 2:
			if not w._internal_face(axis, k):
				continue
			var j := k + (1 if axis == 0 else w.resolution)
			var change := absf(maxf(w.bed[k], w.bed[j]) - maxf(base[k], base[j]))
			if change > biggest:
				biggest = change
				best = Vector2i(axis, k)
	assert(biggest > 0, "fixture must exercise a moving substrate")
	var xy := w.beaver_face_position(best.x, best.y)
	var p := Vector3(xy.x, world.land.height_at(xy.x, xy.y), xy.y)
	world.restoration.command("barrier", p)
	var player: Dictionary = world.restoration.barriers[-1].duplicate()
	assert(w.place_beaver_branch({"axis": best.x, "cell": best.y}))
	w.speaker_face = best
	var placed_id: StringName = w.barriers[-1].barrier_id
	var old_crest := w.barriers[-1].crest
	advance(4)
	var wood: ForestBarrier
	var post: ForestBarrier
	for b in w.barriers:
		if b.barrier_id == placed_id:
			wood = b
		if b.barrier_id == player.id:
			post = b
	var j := best.y + (1 if best.x == 0 else w.resolution)
	var moved_crest := maxf(w.bed[best.y], w.bed[j]) + w.BEAVER_STICK_RISE_M
	assert(absf(moved_crest - old_crest) > 1e-12, "known moving bed positive control")
	assert(wood.crest == moved_crest and post.crest == player.crest)
	var committed: Dictionary = world._world_snapshot()
	assert(world._restore_world(committed))
	advance(1)
	var next: Dictionary = world._world_snapshot()
	assert(world._restore_world(committed))
	advance(1)
	var resumed: Dictionary = world._world_snapshot()
	assert(
		next.models == resumed.models and next.scene.beaver_sticks == resumed.scene.beaver_sticks
	)
	assert(w.speaker_face == best and absf(w.balance_error()) < 1e-6)
	var result := {
		"passed": true,
		"settling_delta_m": moved_crest - old_crest,
		"manual_fixed": true,
		"valley_exact": true,
		"balance_m3": w.balance_error()
	}
	FileAccess.open("res://artifacts/beaver-valley-bed-check.json", FileAccess.WRITE).store_string(
		JSON.stringify(result, "  ")
	)
	print("BEAVER_VALLEY_BED ", JSON.stringify(result))
