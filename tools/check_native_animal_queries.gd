extends SceneTree

var weather_cases := 0
var spatial_cases := 0
var target_cases := 0
var movement_cases := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var helper = load("res://tools/check_weather_habitat.gd").new()
	var w: Dictionary = helper.fixture(true)
	_check_weather(w)
	_check_movement(w)
	_check_spatial(w)
	_check_targets()
	w.trees.habitat = null
	w.animals.habitat = null
	w.habitat.plants = null
	w.habitat.animals = null
	helper.free()
	var report := {"passed": true, "weather_cases": weather_cases,
		"ordered_spatial_cases": spatial_cases, "live_target_cases": target_cases, "movement_cases": movement_cases}
	FileAccess.open("res://artifacts/native-animal-queries-check.json", FileAccess.WRITE).store_string(JSON.stringify(report, "  "))
	print("NATIVE_ANIMAL_QUERIES ", JSON.stringify(report))
	quit()


func _check_weather(w: Dictionary) -> void:
	var weather := ForestWeather.new(w.settings)
	for t in [.25, 80.0, 180.0, 600.0, 1200.0]:
		for forced in [-1, 0, 1]:
			weather.forced = forced
			weather.forced_until_s = 2000
			var source := weather.sample(ForestClimate.sample(t, 150), t)
			w.habitat.weather = source
			for z in 9:
				for x in 9:
					var point := Vector3(x * w.settings.extent / 8, 0, z * w.settings.extent / 8)
					var expected: Dictionary = w.habitat.climate_at(point)
					var actual: PackedFloat64Array = w.habitat.weather_clouds.native.behavior_at(source, point, w.settings.extent)
					assert(actual.size() == 2)
					assert(actual[0] == expected.wind_m_s, "Exact vector/scalar weather wind")
					assert(actual[1] == expected.rain_fraction, "Exact cloud-gated rain")
					w.animals.positions[0] = point
					var d: ForestAnimalDefinition = w.animals.definitions[0]
					for epsilon in [-1e-8, 0.0, 1e-8]:
						d.shelter_wind_m_s = expected.wind_m_s + epsilon
						d.shelter_rain_fraction = expected.rain_fraction + epsilon
						assert(w.animals.needs_weather_shelter(0) == (expected.wind_m_s > d.shelter_wind_m_s or expected.rain_fraction > d.shelter_rain_fraction))
					weather_cases += 1
	# Nonfrontal public queries retain their uniform forcing behavior.
	w.habitat.weather = {"wind_m_s": 3.0, "rain_fraction": .4}
	w.animals.definitions[0].shelter_wind_m_s = 2.0
	assert(w.animals.needs_weather_shelter(0))
	assert(w.habitat.weather_clouds.native.behavior_at({}, Vector3.ZERO, 512).is_empty())


func _check_spatial(w: Dictionary) -> void:
	var a = w.animals
	a.use_native_queries = false
	var points := PackedVector3Array()
	var alive := PackedByteArray()
	for i in 100:
		points.append(Vector3((i * 173 % 511) + .25, i % 7, (i * 79 % 511) + .25))
		alive.append(0 if i % 5 == 0 else 1)
	w.trees.positions = points
	w.trees.alive = alive
	a._rebuild_bins()
	var kernel = ClassDB.instantiate(&"ForestAnimalQueriesNative")
	assert(kernel.rebuild(points, alive, 512, a.BIN_M))
	for point in [Vector3.ZERO, Vector3(511, 0, 511), points[16], Vector3(256, 0, 256)]:
		for radius in [0.0, 1.0, 8.0, 25.0, 512.0, 1e6]:
			assert(kernel.nearby(point, radius, points) == a._nearby(point, radius))
			spatial_cases += 1
	var frozen: Array = kernel.nearby(Vector3.ZERO, 512, points)
	var bad := points.duplicate()
	bad[0] = Vector3(INF, 0, 0)
	assert(not kernel.rebuild(bad, alive, 512, a.BIN_M))
	assert(kernel.nearby(Vector3.ZERO, 512, points) == frozen)
	# Membership lasts until rebuild, while the distance filter reads live points.
	points[16] += Vector3(20, 0, 20)
	w.trees.positions = points
	assert(kernel.nearby(points[16], 40, points) == a._nearby(points[16], 40))
	spatial_cases += 1
	points.append(Vector3(256, 0, 256))
	alive.append(1)
	w.trees.positions = points
	w.trees.alive = alive
	a._rebuild_bins()
	assert(kernel.rebuild(points, alive, 512, a.BIN_M))
	assert(kernel.nearby(points[100], 1, points) == a._nearby(points[100], 1))
	spatial_cases += 1


func _check_targets() -> void:
	var kernel = ClassDB.instantiate(&"ForestAnimalQueriesNative")
	var points := PackedVector3Array([Vector3(.5, 0, .5), Vector3(2.5, 0, .5)])
	var state := {"species": PackedInt32Array([0, 0]), "alive": PackedByteArray([1, 1]),
		"size": PackedFloat64Array([1, 1]), "biomass_c": PackedFloat64Array([1, 1]), "fruit_c": PackedFloat64Array([.5, .5])}
	var traits := {"edible": PackedFloat64Array([.5]), "height": PackedFloat64Array([2])}
	var query := {"point": Vector3(1.5, 0, .5), "home": Vector3(1.5, 0, .5), "danger": Vector3.ZERO,
		"sense": 4.0, "home_range": 20.0, "flood": .1, "minimum_food": .1, "cover": 1.0,
		"time": 1.0, "hungry": true, "fruit_diet": false, "vegetation_fallback": true,
		"danger_active": false, "food_memory": -1, "memories": []}
	var depth := PackedFloat64Array()
	depth.resize(16)
	assert(kernel.rebuild(points, state.alive, 4, 2))
	var check := func(expected: int):
		var actual: Dictionary = kernel.select_target(points, state, traits, query, depth, 4, 1)
		assert(not actual.is_empty() and actual.target == expected)
		assert(actual.checks == 2)
		target_cases += 1
	check.call(0) # Equal distances retain ordered candidate tie-breaking.
	state.biomass_c[0] = 0
	check.call(1) # Food depletion is visible without rebuilding the index.
	state.biomass_c[0] = 1
	state.alive[0] = 0
	check.call(1)
	state.alive[0] = 1
	query.memories = [{"kind": "plant", "source": 0, "empty_until_s": 10.0}]
	check.call(1)
	query.time = 10.0
	check.call(0)
	query.memories = []
	query.food_memory = 1
	check.call(1)
	query.food_memory = -1
	depth[0] = 1
	check.call(1)
	depth.fill(1)
	check.call(-1)
	depth.fill(0)
	query.fruit_diet = true
	query.vegetation_fallback = false
	state.fruit_c[0] = 0
	check.call(1)
	state.fruit_c[1] = 0
	check.call(-1)
	query.vegetation_fallback = true
	check.call(0)
	query.hungry = false
	query.cover = 3.0
	check.call(-1)
	query.cover = 1.0
	check.call(0)
	assert(kernel.select_target(points, {}, traits, query, depth, 4, 1).is_empty())


func _check_movement(w: Dictionary) -> void:
	var a = w.animals
	a.use_native_queries = false
	var kernel = ClassDB.instantiate(&"ForestAnimalQueriesNative")
	var d: ForestAnimalDefinition = a.definitions[0]
	for scenario in ["offtrail", "worn", "escape", "blocked_water", "swimming", "flying", "slope", "home_boundary", "edge", "no_habitat"]:
		var point := Vector3(360, w.land.height_at(360, 240), 240)
		var direction := Vector3.RIGHT
		var danger := Vector3(INF, INF, INF)
		d.can_swim = false
		d.flight_height_m = 0
		d.offtrail_drag = .8
		d.trail_preference = .8
		d.max_slope = 10
		d.swim_speed_fraction = .35
		a.habitat = w.habitat
		w.water.depth.fill(0)
		w.habitat.traffic.fill(0)
		if scenario == "worn":
			w.habitat.traffic.fill(1)
		if scenario == "escape":
			danger = point - Vector3(2, 0, 1)
		if scenario in ["blocked_water", "swimming", "flying"]:
			w.water.depth.fill(5)
		if scenario == "swimming":
			d.can_swim = true
		if scenario == "flying":
			d.flight_height_m = 3
		if scenario == "slope":
			d.max_slope = 0
		if scenario == "edge":
			point = Vector3(.1, w.land.height_at(.1, 240), 240)
			direction = Vector3.LEFT
		a.positions[0] = point
		a.home_positions[0] = point
		if scenario == "home_boundary":
			a.home_positions[0] -= Vector3(d.home_range_m - .1, 0, 0)
		if scenario == "no_habitat":
			a.habitat = null
		var query := {"point": point, "home": a.home_positions[0], "direction": direction, "danger": danger,
			"extent": w.settings.extent, "distance": .75, "flight": d.flight_height_m,
			"trail_preference": d.trail_preference, "drag": d.offtrail_drag, "flood": d.flood_depth_m,
			"home_range": d.home_range_m, "swim_fraction": d.swim_speed_fraction, "slope": d.max_slope,
			"habitat": a.habitat != null, "can_swim": d.can_swim}
		var actual: Dictionary = kernel.movement(query, w.water.depth, w.habitat.traffic,
			w.water.resolution, w.water.cell_size, Callable(w.land, "height_at"))
		assert(not actual.is_empty())
		var moved: bool = a._move(0, direction, .75, danger)
		assert(actual.point == a.positions[0], "Exact movement geometry: " + scenario)
		assert(moved == (actual.point != point))
		if scenario == "blocked_water":
			assert(not moved)
		if scenario == "swimming":
			assert(actual.swimming)
		movement_cases += 1
	a.habitat = w.habitat
