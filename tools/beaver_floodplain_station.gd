extends SceneTree

## Matched playable topography, no dispatched builders or placed wood. In the
## negative arm the five other species remain; only the three founders differ.
## Transect is fixed *before* either run: both banks, 6..16 m from thalweg,
## excluding 12 m at head/tail. The wooded subset counts initially live trees
## on that same dry land (not shrubs, not stems discovered after the result).
const HORIZON_S := 900
const WAIST_M := .85
const DRY_M := .01
const READ_S := 30


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	set_meta(&"forest_scenario", "floodplain")
	set_meta(&"forest_fixture", true)
	var live = _world(true)
	var control = _world(false)
	var config: ForestSettings = live.settings
	var land: ForestLandscape = live.land
	var with: ForestWatershed = live.water
	var without: ForestWatershed = control.water
	var tw: ForestTrees = live.trees
	var to: ForestTrees = control.trees
	var a: ForestAnimals = live.animals
	var transect := PackedInt32Array()
	var initial_tree_ids := {}
	var trees_on_bank := {}
	var bank_ids := {}
	for k in with.depth.size():
		var p := (
			Vector2(k % with.resolution + .5, floori(float(k) / with.resolution) + .5)
			* with.cell_size
		)
		var offset := absf(p.x - land.channel_x(p.y))
		if (
			p.y >= 12
			and p.y < config.extent - 12
			and offset >= 6
			and offset <= 16
			and with.depth[k] <= DRY_M
		):
			transect.append(k)
	for id in tw.positions.size():
		if not tw.alive[id] or config.plants[tw.species[id]].growth_form != &"tree":
			continue
		var p := tw.positions[id]
		var cell := with.index_at(p.x, p.z)
		initial_tree_ids[id] = cell
		if transect.has(cell):
			trees_on_bank[cell] = int(trees_on_bank.get(cell, 0)) + 1
			bank_ids[id] = cell
	assert(not trees_on_bank.is_empty())
	assert(with.depth == without.depth and tw.positions == to.positions)
	var rows := []
	var best := {}
	var peak_m := -1.0
	var durations := PackedInt32Array()
	durations.resize(with.depth.size())
	var longest_cell := -1
	var gauges := PackedInt32Array()
	# The two interior relic-channel centres, not the wettest post-hoc pixels.
	for z: float in [49.0, 87.0]:
		gauges.append(with.index_at(land.channel_x(z) - 12.5, z))
	var longest := 0.0
	var err := 0.0
	var dt := config.ecology_step_s

	print(
		"STATION_START ",
		a.positions[-1],
		" trees ",
		tw.positions.size(),
		" bank tree cells ",
		trees_on_bank.size()
	)
	var independent := Thread.new()
	for tick in roundi(HORIZON_S / dt):
		# As in the production worker path, exactly one writer per world;
		# the twin advances on this thread and comparisons start after join.
		var err_thread := independent.start(_tick.bind(control, dt))
		assert(err_thread == OK)
		_tick(live, dt)
		independent.wait_to_finish()
		for k in transect:
			if with.depth[k] >= WAIST_M and without.depth[k] <= DRY_M:
				durations[k] += 1
				if durations[k] * dt > longest:
					longest = durations[k] * dt
					longest_cell = k
			else:
				durations[k] = 0
		if (tick + 1) % roundi(READ_S / dt) != 0:
			continue
		var row := _sample(with, without, transect, trees_on_bank)
		row.colony = a.lodge_status()
		row.standing_wet = 0
		row.standing_dead_wet = 0
		row.control_living_snags = 0
		for id: int in bank_ids:
			var cell: int = bank_ids[id]
			if with.depth[cell] <= .1 or without.depth[cell] > DRY_M or tw.fallen[id]:
				continue
			row.standing_wet += 1
			if not tw.alive[id]:
				row.standing_dead_wet += 1
				if to.alive[id]:
					row.control_living_snags += 1
		row.gauges = []
		for k in gauges:
			row.gauges.append({"k": k, "family_m": with.depth[k], "open_m": without.depth[k]})
		row.family = []
		for id: int in a.species_members.back():
			row.family.append({"id": id, "alive": a.alive[id], "action": a.actions[id]})
		rows.append(row)
		err = maxf(err, maxf(absf(with.balance_error()), absf(without.balance_error())))
		print("FLOOD_STATION ", JSON.stringify(row))
		if row.max_depth_m > peak_m:
			peak_m = row.max_depth_m
			best = row
	var report := {
		"seed": config.seed,
		"horizon_s": HORIZON_S,
		"transect_cells": transect.size(),
		"initial_tree_cells": trees_on_bank.size(),
		"peak": best,
		"max_balance_m3": err,
		"waist_threshold_m": WAIST_M,
		"longest_fixed_cell_waist_s": longest,
		"longest_cell": longest_cell,
		"samples": rows
	}
	var family_mm := PackedInt32Array()
	var open_mm := PackedInt32Array()
	var initial := PackedInt32Array()
	var standing := PackedInt32Array()
	var snags := PackedInt32Array()
	initial.resize(with.depth.size())
	standing.resize(with.depth.size())
	snags.resize(with.depth.size())
	for k in with.depth.size():
		family_mm.append(roundi(with.depth[k] * 1000.0))
		open_mm.append(roundi(without.depth[k] * 1000.0))
	for id: int in initial_tree_ids:
		var k: int = initial_tree_ids[id]
		initial[k] += 1
		if not tw.fallen[id]:
			standing[k] += 1
			if not tw.alive[id]:
				snags[k] += 1
	var sticks := []
	for f in with.beaver_sticks():
		sticks.append([f.x, f.y])
	var map := {
		"n": with.resolution,
		"dx_m": with.cell_size,
		"t_s": with.clock,
		"family_mm": family_mm,
		"open_mm": open_mm,
		"initial_trees": initial,
		"standing": standing,
		"standing_dead": snags,
		"sticks": sticks,
		"gauges": gauges,
		"transect": transect,
		"lodge_xz_m": [a.lodge_position.x, a.lodge_position.y]
	}
	FileAccess.open("res://artifacts/beaver-floodplain-map.json", FileAccess.WRITE).store_string(
		JSON.stringify(map)
	)
	report.passed = (
		longest >= 60
		and err < 1e-5
		and a.dam_bundles == with.beaver_sticks().size()
		and a.dam_bundles > 0
		and without.beaver_sticks().is_empty()
	)
	FileAccess.open("res://artifacts/beaver-floodplain.json", FileAccess.WRITE).store_string(
		JSON.stringify(report, "  ")
	)
	print("FLOOD_STATION_RESULT ", report.passed, " peak_m ", peak_m, " sustained ", longest)
	quit(0 if report.passed else 1)


func _tick(world, dt: float) -> void:
	world.ecology_clock.request(dt)
	assert(world.ecology_clock.step())
	world._coupled_tick(world.ecology_clock.sample())


func _world(builders: bool):
	var world = load("res://main.tscn").instantiate()
	if not builders:
		world.animals = ForestAnimals.new(
			world.land, world.trees, world.water, world.soil, ForestAnimals.default_catalog(false)
		)
		world.habitat = ForestHabitat.new(world.trees, world.water, world.soil, world.animals)
	world.paused = true
	root.add_child(world)
	world.set_process(false)
	world.camera.set_process(false)
	return world


func _sample(
	w: ForestWatershed, o: ForestWatershed, cells: PackedInt32Array, trees: Dictionary
) -> Dictionary:
	var best := -1
	var max_depth := 0.0
	var wet := 0
	var waist := 0
	var stems := 0
	var tree_depth := 0.0
	for k in cells:
		# Paired test: do not credit land that the open channel also wets.
		if o.depth[k] > DRY_M:
			continue
		if w.depth[k] > max_depth:
			max_depth = w.depth[k]
			best = k
		if w.depth[k] > .1:
			wet += 1
			stems += int(trees.get(k, 0))
		if trees.has(k):
			tree_depth = maxf(tree_depth, w.depth[k])
		if w.depth[k] >= WAIST_M:
			waist += 1
	return {
		"t_s": w.clock,
		"courses": w.beaver_sticks().size(),
		"max_depth_m": max_depth,
		"open_depth_at_max_m": o.depth[best] if best >= 0 else 0.0,
		"best_cell": best,
		"wet_area_m2": wet * w.cell_area,
		"waist_area_m2": waist * w.cell_area,
		"initial_tree_stems_wet": stems,
		"max_initial_tree_depth_m": tree_depth
	}
