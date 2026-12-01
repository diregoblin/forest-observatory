extends SceneTree

# Same model owners and production tick as a player starting a new valley or floodplain.
# No planting near the den, teleport, construction commands, preset flood or user saves.
var world
var completed := 0


func _initialize() -> void:
	set_meta(
		&"forest_scenario",
		"floodplain" if OS.get_cmdline_user_args().has("--floodplain") else "valley"
	)
	set_meta(&"forest_fixture", true)
	_run.call_deferred()


func _tick() -> void:
	world.ecology_clock.request(world.settings.ecology_step_s)
	assert(world.ecology_clock.step())
	world._coupled_tick(world.ecology_clock.sample())
	completed += 1


func _check(ok: bool, message: String) -> bool:
	if not ok:
		push_error(message)
		quit(1)
	return ok


func _run() -> void:
	world = load("res://main.tscn").instantiate()
	world.paused = true
	root.add_child(world)
	world.set_process(false)
	world.camera.set_process(false)
	if not _check(
		world.restoration != null and not world.use_model_worker, "need synchronous valley"
	):
		return
	var a: ForestAnimals = world.animals
	var trees: ForestTrees = world.trees
	var w: ForestWatershed = world.water
	var initial := world._ecosystem_budget() as PackedFloat64Array
	var initial_bed := w.bed.duplicate()
	# Enough time for multiple real return trips. Progress in model ticks, not wall time.
	while completed < 600:
		_tick()
		if completed % 50 == 0:
			print("BEAVER_WORLD progress ", completed, " ", a.lodge_status())
		if (
			a.lodge_bundles >= a.LODGE_REQUIRED
			and a.dam_bundles > 0
			and not a.carried_wood.is_empty()
		):
			break
	print("BEAVER_WORLD checkpoint ", completed, " ", a.lodge_status())
	if not _check(
		a.lodge_bundles == a.LODGE_REQUIRED and a.dam_bundles > 0 and trees.cut_stems.size() > 0,
		"No autonomous lodge/dam/tree-cut in the full valley"
	):
		return
	if not _check(
		(
			a.trees_felled == trees.cut_stems.size()
			and a.dam_bundles == w.beaver_sticks().size()
			and not a.carried_wood.is_empty()
		),
		"Need paid dam/cargo real positive controls"
	):
		return
	if not _check(
		w.bed != initial_bed and world.weather.elapsed_s > 0 and world.restoration.moved_kg > 0,
		"Need moving bed/weather, not an isolated hydraulic run"
	):
		return
	var budget_error := world._ecosystem_budget() as PackedFloat64Array
	for k in 3:
		budget_error[k] -= initial[k]
		if not _check(
			absf(budget_error[k]) < 1e-4,
			"Unbalanced C/N/P in coupled construction: %s" % str(budget_error)
		):
			return
	var saved: Dictionary = world._world_snapshot()
	var first: Dictionary = a.lodge_status()
	var at_checkpoint := completed
	# Advance the *uninterrupted* branch before loading the checkpoint.
	for i in 4:
		_tick()
	var continued: Dictionary = world._world_snapshot()
	if not _check(world._restore_world(saved), "Valid paid construction/cargo save rejected"):
		return
	for i in 4:
		_tick()
	var resumed: Dictionary = world._world_snapshot()
	var different: Array = []
	for participant in continued.models:
		if continued.models[participant] != resumed.models[participant]:
			different.append(participant)
	if not _check(
		different.is_empty() and continued.scene.beaver_sticks == resumed.scene.beaver_sticks,
		"Divergent uninterrupted/resumed owners: %s" % str(different)
	):
		return
	var bad := resumed.duplicate(true)
	# Plausible plant state by itself (remaining ordinary deadwood is still there),
	# impossible together with the independently saved fauna felling ledger.
	bad.models.plants.cut_stems.erase(bad.models.plants.cut_stems.keys()[0])
	if not _check(
		not world._restore_world(bad) and world._world_snapshot() == resumed,
		"Orphan cut/felling ledger should reject atomically"
	):
		return
	var report := {
		"passed": true,
		"scenario": world.settings.scenario_id,
		"seed": world.settings.seed,
		"headwater_m3_s": world.settings.headwater_m3_s,
		"checkpoint_tick": at_checkpoint,
		"biological_days": saved.models.plants.elapsed_s / ForestClimate.DAY_S,
		"hydrological_seconds": saved.models.water.time_s,
		"lodge": first,
		"whole_world_CNP_error_kg": Array(budget_error),
		"erosion_moved_kg": world.restoration.moved_kg,
		"four_ticks_exact_across_all_participants": true,
		"atomic_bad_cut_rejection": true,
		"water_balance_m3": w.balance_error()
	}
	if not _check(absf(w.balance_error()) < 1e-5, "unbalanced water"):
		return
	(
		FileAccess
		. open(
			"res://artifacts/beaver-world-%s-check.json" % world.settings.scenario_id,
			FileAccess.WRITE
		)
		. store_string(JSON.stringify(report, "  "))
	)
	print("BEAVER_WORLD_CHECK PASS ", JSON.stringify(report))
	world.queue_free()
	await process_frame
	quit()
