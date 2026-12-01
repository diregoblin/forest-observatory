extends SceneTree

func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	set_meta(&"forest_scenario", "valley")
	var config := ForestScenarios.settings()
	var land := ForestLandscape.new(config)
	var water := ForestWatershed.new(land)
	var soil := ForestSoil.new(water)
	var trees := ForestTrees.new(land, soil)
	var a := ForestAnimals.new(land, trees, water, soil)
	# No retroactive imports into a saved ecosystem: founder/offspring IDs and
	# the exact old species fingerprint survive upgrading a five-species save.
	var old := ForestAnimals.new(land, trees, water, soil, ForestAnimals.default_catalog(false))
	var legacy := old.snapshot()
	var modern := a.snapshot()
	assert(a.restore(legacy) and a.snapshot() == legacy)
	var bad := modern.duplicate(true)
	bad.configuration.definitions[0].can_swim = not bad.configuration.definitions[0].can_swim
	assert(not a.restore(bad) and a.snapshot() == legacy)
	assert(a.restore(modern) and a.snapshot() == modern)
	var v9 := modern.duplicate(true)
	v9.version = 9
	for k in ["lodge_position", "lodge_bundles", "dam_bundles", "trees_felled", "lodge_wood", "dam_wood", "carried_wood"]:
		v9.erase(k)
	var values: Dictionary = v9.configuration.definitions[-1]
	values.description = a.OLD_BUILDER_DESCRIPTION
	for k in a.LEGACY_BUILDER_TRAITS:
		values[k] = a.LEGACY_BUILDER_TRAITS[k]
	assert(a.restore(v9) and a.snapshot() == modern)
	var ids: Array = a.species_members[-1]
	assert(ids.size() == 3)
	var founders: Array = []
	for id in ids:
		founders.append(a.positions[id])
		assert(a.definitions[a.species[id]].species_id == &"castor_fiber")
		assert(a._dry(a.positions[id], a.definitions[a.species[id]]))
		assert(a.positions[id].distance_to(a.positions[ids[0]]) < 3.0)
	var mother: int = ids[0] if a.sexes[ids[0]] == 0 else ids[1]
	var winter := (365.0 - config.start_day + 20.0) * ForestClimate.DAY_S
	a._reproduce(mother, 1, winter)
	assert(a.gestation_remaining[mother] == 0, "No litter without a finished lodge")
	var initial := _budget(a, trees, soil)
	var max_sticks := 0
	var first_tick := -1
	var last: int = 0
	var swam := false
	var carried := false
	var midhaul_checked := false
	var lodge_done := false
	var approached := false
	for tick in 120:
		water.step(config.ecology_step_s)
		a.step(config.ecology_step_s * config.year_speed_multiplier)
		for id in ids:
			swam = swam or a.is_swimming(id)
			approached = approached or a.actions[id] == "seek_flow"
		var count := water.beaver_sticks().size()
		assert(count >= last and count == a.dam_bundles)
		carried = carried or not a.carried_wood.is_empty()
		lodge_done = a.lodge_bundles == a.LODGE_REQUIRED
		if not a.carried_wood.is_empty() and not midhaul_checked:
			var prefix := a.snapshot()
			var carrier: int = a.carried_wood.keys()[0]
			assert(a.restore(prefix) and a.snapshot() == prefix)
			var corrupt := prefix.duplicate(true)
			corrupt.carried_wood[carrier].x = 3000.0
			assert(not a.restore(corrupt) and a.snapshot() == prefix)
			midhaul_checked = true
		if count > last:
			if first_tick < 0:
				first_tick = tick + 1
			assert(a.restore(a.snapshot()), "In-progress building snapshot rejected")
		max_sticks = maxi(max_sticks, count)
		last = count
		if count >= 8 and lodge_done and swam and approached:
			break
	assert(first_tick > 0 and approached and swam and carried and lodge_done and a.trees_felled > 0)
	assert(max_sticks >= 6, "Riparian founders must construct, not just approach or animate")
	var residual := _budget(a, trees, soil)
	for i in 3:
		residual[i] -= initial[i]
		assert(absf(residual[i]) < .0001, "Stock + respiration residual: %s" % residual)
	var after := a.snapshot()
	bad = after.duplicate(true)
	bad.dam_wood[0] -= a.WOOD_BUNDLE_C
	assert(not a.restore(bad) and a.snapshot() == after)
	var home := a.home_positions[mother]
	assert(Vector2(home.x, home.z) == a.lodge_position and a.home_quality(mother) == 1.0)
	# Isolate the functional shelter + reproductive gate after natural construction.
	for id in ids:
		a.positions[id] = home
	a._home_action(mother, 1.0, a.elapsed_s, a.definitions[-1])
	assert(a.actions[mother] == "shelter")
	var before_litter := a.element_totals()
	a._reproduce(mother, 1, winter)
	assert(a.gestation_c[mother] > 0)
	a._reproduce(mother, a.gestation_remaining[mother], winter + 105 * ForestClimate.DAY_S)
	assert(a.births == after.births + 2 and (a.element_totals() - before_litter).length() < .0001)
	assert(a.restore(after))
	assert(_check_builder_forage(a, trees, soil, water, mother))
	# Exhaust every source of transportable wood in the territory, leaving
	# the same audible stream. Deposited loads stay in the soil (not food).
	for id in a.carried_wood.keys():
		a._drop_wood(id)
	var depleted_logs := 0
	while true:
		var source := trees.wood_source_at(a.lodge_position, a.definitions[-1].home_range_m * .7, a.WOOD_BUNDLE_C)
		if source < 0:
			break
		if trees.alive[source]:
			trees._die(source)
		else:
			soil.deposit(trees.positions[source], trees.cut_wood(source, a.WOOD_BUNDLE_C, a.lodge_position), true)
		depleted_logs += 1
	assert(depleted_logs > 0)
	for i in 5:
		water.step(config.ecology_step_s)
		a.step(config.ecology_step_s * config.year_speed_multiplier)
	assert(a.dam_bundles == max_sticks and a.carried_wood.is_empty())
	var report := {
		"passed": true,
		"default_seed": config.seed,
		"founders": founders,
		"first_tick": first_tick,
		"placed": max_sticks,
		"lodge": a.lodge_status(),
		"swam": swam,
		"approached": approached,
		"legacy_continuation": true,
		"midhaul_and_corruption": midhaul_checked,
		"conservation_residual_kg": residual,
		"lodge_home_and_funded_kits": true,
		"storm_and_paid_twig_refuelling": true,
		"no_wood_no_build": true
	}
	FileAccess.open("res://artifacts/beaver-fauna-check.json", FileAccess.WRITE).store_string(
		JSON.stringify(report, "  ")
	)
	print("BEAVER_FAUNA_CHECK PASS ", JSON.stringify(report))
	quit()


func _budget(a: ForestAnimals, trees: ForestTrees, soil: ForestSoil) -> PackedFloat64Array:
	var total := trees._totals()
	var m := soil.metrics()
	var body_and_wood := a.element_totals()
	total[0] += body_and_wood.x + m.carbon_kg + a.respired_c_kg
	total[1] += body_and_wood.y + m.nitrogen_kg
	total[2] += body_and_wood.z + m.phosphorus_kg
	return total


func _check_builder_forage(a: ForestAnimals, trees: ForestTrees, soil: ForestSoil, w: ForestWatershed, id: int) -> bool:
	var habitat := ForestHabitat.new(trees, w, soil, a)
	a.habitat = habitat
	var source := -1
	for stem: int in trees.cut_stems:
		if trees.available_wood_c(stem) > .1:
			source = stem
			break
	assert(source >= 0)
	for i in trees.species.size():
		if trees.alive[i]:
			assert(trees.strip_cut_twigs(i, .01) == Vector3.ZERO)
			break
	a.positions[id] = trees.positions[source]
	var d: ForestAnimalDefinition = a.definitions[a.species[id]]
	habitat.weather = {"wind_m_s": 8.0, "rain_fraction": .70}
	assert(not a.needs_weather_shelter(id))
	habitat.weather = {"wind_m_s": 20.0, "rain_fraction": 0.0}
	assert(a.needs_weather_shelter(id))
	a.routines[id] = "forage"
	a.positions[id] = a.home_positions[id]
	a.biomass_c[id] = lerpf(a._minimum_carbon(id), a._maximum_carbon(id), .8)
	a._act(id, 1, a.elapsed_s)
	assert(a.actions[id] in ["seek_cover", "shelter"])
	a.positions[id] = trees.positions[source]
	a.biomass_c[id] = lerpf(a._minimum_carbon(id), a._maximum_carbon(id), d.hungry_fraction - .001)
	var pool := trees.available_wood_c(source)
	var wood := trees.dead_c[source]
	var previous := _budget(a, trees, soil)
	var food := a.consumed_totals[0]
	a._act(id, 900.0, a.elapsed_s)
	assert(a.actions[id] == "strip_bark" and a.routines[id] == "refuel")
	var bite := a.consumed_totals[0] - food
	assert(bite > 0 and bite <= d.intake_carbon_kg_day * 900.0 / ForestClimate.DAY_S + 1e-8)
	assert(absf((wood - trees.dead_c[source]) - bite) < 1e-7)
	assert(absf((pool - trees.available_wood_c(source)) - bite / .20) < 1e-6)
	var now := _budget(a, trees, soil)
	for k in 3:
		assert(absf(now[k] - previous[k]) < .0001)
	# The first bite crosses the hunger threshold, but doesn't send it back to shelter.
	assert(a.biomass_c[id] > lerpf(a._minimum_carbon(id), a._maximum_carbon(id), d.hungry_fraction))
	a._act(id, 900.0, a.elapsed_s + 900)
	assert(a.actions[id] == "strip_bark")
	a.habitat = null
	return true
