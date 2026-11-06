extends SceneTree

var comparisons := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var kernel = ClassDB.instantiate(&"ForestPlantPhysiologyNative")
	assert(kernel != null)
	# Independent uniform-field control plus exact nonuniform interpolation.
	var points := PackedVector3Array([Vector3(-4, 0, -4), Vector3.ZERO, Vector3(31, 0, 127), Vector3(512, 0, 512)])
	var uniform := PackedFloat64Array([2, 2, 2, 2])
	var result: Dictionary = kernel.forcing(points, uniform, uniform, 512)
	assert(result.evaporation == PackedFloat64Array([2, 2, 2, 2]))
	assert(result.growth == result.evaporation)
	for count in [1, 4, 256]:
		var values := PackedFloat64Array()
		for i in count:
			values.append((i * 17 % 101) / 101.0)
		result = kernel.forcing(points, values, values, 512)
		for i in points.size():
			var p := Vector2(points[i].x, points[i].z)
			assert(result.growth[i] == ForestWeatherFront.value(values, p, 512))
	assert(kernel.forcing(points, PackedFloat64Array([NAN]), PackedFloat64Array([1]), 512).is_empty())
	assert(kernel.forcing(points, uniform, uniform, 0).is_empty())
	var helper = load("res://tools/check_weather_habitat.gd").new()
	for scenario in ["wet", "zero_water_dt", "winter", "flood", "seeds", "fallen_seeds", "annual", "implicit_soil"]:
		var w: Dictionary = helper.fixture()
		if scenario == "winter":
			w.settings.start_day = 20
		if scenario == "annual":
			w.settings.start_day = 230
			w.settings.plants[0].life_cycle = &"annual"
			w.settings.plants[0].leaf_off_day = 220
		if scenario == "implicit_soil":
			w.trees.soil = null
		if scenario in ["seeds", "fallen_seeds"]:
			for i in w.trees.species.size():
				var d: ForestPlantDefinition = w.settings.plants[w.trees.species[i]]
				var c: float = d.seed_cost_kg_c * 5
				w.trees.biomass_c[i] -= c
				w.trees.biomass_n[i] -= c / d.cn_ratio
				w.trees.biomass_p[i] -= c / d.cp_ratio
				w.trees.seed_c[i] += c
				w.trees.seed_n[i] += c / d.cn_ratio
				w.trees.seed_p[i] += c / d.cp_ratio
				w.trees.leaf_carbon[i] = minf(w.trees.leaf_carbon[i], w.trees.biomass_c[i])
			if scenario == "fallen_seeds":
				w.trees._die(0)
				w.trees.fallen[0] = 1
				w.trees.yaw[0] = .71
		var models := {"water": w.water.native, "soil": w.soil, "plants": w.trees, "habitat": w.habitat}
		var initial := ForestWorldState.capture(models, {}, {})
		var expected := []
		for native_mode in [false, true]:
			assert(ForestWorldState.restore(models, {}, initial))
			w.water.sync_fields()
			w.trees.use_native_physiology = native_mode
			var before: PackedFloat64Array = helper.budget(w)
			before[1] -= w.trees.implicit_nutrient_n_kg
			before[2] -= w.trees.implicit_nutrient_p_kg
			for tick in 3:
				if scenario == "flood":
					w.water.depth.fill(3)
				var climate := ForestClimate.sample(tick * 864, w.settings.start_day)
				w.trees.step(864, w.water, 0 if scenario == "zero_water_dt" else .5, climate)
				var actual := ForestWorldState.capture(models, {}, {})
				if native_mode:
					assert(actual == expected[tick], "Exact physiology/CNP/RNG: " + scenario)
					comparisons += 1
				else:
					expected.append(actual)
				var after: PackedFloat64Array = helper.budget(w)
				after[1] -= w.trees.implicit_nutrient_n_kg
				after[2] -= w.trees.implicit_nutrient_p_kg
				helper.same_budget(before, after)
				if scenario == "annual":
					assert(w.trees.alive.count(1) == 0)
		if scenario == "wet":
			_check_rejected_inputs(kernel, w)
			_check_callbacks(kernel, w)
		w.trees.habitat = null
		w.animals.habitat = null
		w.habitat.plants = null
		w.habitat.animals = null
	helper.free()
	var report := {"passed": true, "trajectory_comparisons": comparisons,
		"exact_float64_and_rng": true, "ordered_callbacks": true, "invalid_inputs_atomic": true}
	FileAccess.open("res://artifacts/native-plant-physiology-check.json", FileAccess.WRITE).store_string(JSON.stringify(report, "  "))
	print("NATIVE_PLANT_PHYSIOLOGY ", JSON.stringify(report))
	quit()


func _check_rejected_inputs(kernel, w: Dictionary) -> void:
	var state: Dictionary = w.trees._physiology_state()
	var frozen := state.duplicate(true)
	var climate := ForestClimate.sample(0, 150)
	var traits: Array = w.trees._physiology_traits(climate)
	var demand := PackedFloat64Array()
	demand.resize(w.water.depth.size())
	assert(kernel.transpiration(state, traits, {"cells": 0, "water_dt": 1, "cell_area": 1}).is_empty())
	assert(kernel.growth(state, traits, {"dt": -1, "water_dt": 1}).is_empty())
	var bad := state.duplicate(true)
	bad.biomass_c[0] = NAN
	assert(kernel.assimilate(bad, traits, {}, Callable(), Callable(), Callable()).is_empty())
	assert(state == frozen)
	var soil_before: Dictionary = w.soil.snapshot()
	assert(not w.soil.native.deposit_elements_many(PackedVector3Array([Vector3.ZERO]), PackedFloat64Array([1]), PackedFloat64Array([NAN]), PackedFloat64Array([1]), true))
	assert(w.soil.snapshot() == soil_before)


func _check_callbacks(kernel, w: Dictionary) -> void:
	var state: Dictionary = w.trees._physiology_state()
	var frozen := state.duplicate(true)
	var traits: Array = w.trees._physiology_traits(ForestClimate.sample(0, 150))
	traits[0].ecto = true
	traits[0].fruit_bearing = true
	traits[0].insect_pollinated = true
	traits[0].flowering = .5
	state.age_years = PackedFloat64Array([100, 100])
	state.last_supply = PackedFloat64Array([1, 1])
	var ones := PackedFloat64Array([1, 1])
	var zero := PackedFloat64Array([0, 0])
	var context := {"growth_c": ones, "nutrient_n": ones, "nutrient_p": ones,
		"nitrogen": zero, "phosphorus": zero, "reproduction": PackedFloat64Array([.1]), "climate_growth": 1}
	var events := []
	var trade := func(point, _n, _p, _c):
		events.append(["trade", point])
		return PackedFloat64Array([.01, .01, .01])
	var refund := func(point, _c, _n, _p, organic):
		assert(not organic)
		events.append(["refund", point])
		return PackedFloat64Array([0, 0, 0])
	var pollination := func(point):
		events.append(["pollination", point])
		return .8
	var result: Dictionary = kernel.assimilate(state, traits, context, trade, refund, pollination)
	assert(not result.is_empty())
	assert(events.size() == 6)
	for i in 2:
		assert(events[i * 3] == ["trade", state.positions[i]])
		assert(events[i * 3 + 1] == ["refund", state.positions[i]])
		assert(events[i * 3 + 2] == ["pollination", state.positions[i]])
	# Pure plant-array inputs are detached; only explicit callbacks can change owners.
	assert(w.trees._physiology_state() == frozen)
