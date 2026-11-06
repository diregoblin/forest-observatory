extends "res://tools/check_weather_habitat.gd"


func _run() -> void:
	create_timer(55).timeout.connect(func(): quit(1))
	var w := fixture(true)
	var weather := ForestWeather.new(w.settings)
	var base := ForestClimate.sample(0, 180)
	var animals: ForestAnimals = w.animals
	var d: ForestAnimalDefinition = animals.definitions[0]
	d.sleep_duration_h = 0
	d.insect_diet = false
	var saved_animals := animals.snapshot()
	var contrasted := false
	var pair := []
	for step in 80:
		var forcing := weather.sample(base, step * 20.0)
		w.habitat.weather = forcing
		var calm := Vector3.INF
		var storm := Vector3.INF
		for z in range(48, 480, 48):
			for x in range(48, 480, 48):
				var point := Vector3(x, w.land.height_at(x, z), z)
				animals.positions[0] = point
				if animals.needs_weather_shelter(0):
					storm = point
				else:
					calm = point
		if storm.is_finite() and calm.is_finite():
			pair = [storm, calm]
			contrasted = true
			break
	assert(contrasted, "One regional decision cannot pass the spatial control")
	animals.positions[0] = pair[0]
	assert(animals.needs_weather_shelter(0))
	animals.positions[0] = pair[1]
	assert(not animals.needs_weather_shelter(0))
	animals.positions[0] = pair[0]
	animals.home_positions[0] = pair[0]
	animals._act(0, 1, 1)
	assert(animals.actions[0] == "shelter", "Local storm changes actual behavior")
	animals.positions[0] = pair[1]
	animals.home_positions[0] = pair[1]
	animals._act(0, 1, 1)
	assert(
		animals.actions[0] not in ["shelter", "seek_cover"],
		"Dry sector does not take the storm action"
	)
	var saved_weather: Dictionary = w.habitat.snapshot()
	var a: Dictionary = w.habitat.climate_at(pair[0])
	w.habitat.weather = {}
	assert(w.habitat.restore(saved_weather))
	assert(animals.restore(saved_animals))
	assert(w.habitat.climate_at(pair[0]) == a, "Local weather survives exact continuation")
	var before := var_to_bytes(animals.snapshot())
	var copy := animals.snapshot()
	copy.home_positions[0].x = NAN
	assert(not animals.restore(copy))
	assert(before == var_to_bytes(animals.snapshot()))
	# Actual shelter quality depends on finite live cover / fallen wood and flooding.
	animals.home_positions[0] = w.trees.positions[0] + Vector3(.6, 0, .4)
	animals.home_positions[0].y = w.land.height_at(
		animals.home_positions[0].x, animals.home_positions[0].z
	)
	assert(animals.home_quality(0) > .1)
	w.trees.alive.fill(0)
	assert(animals.home_quality(0) == 0, "Removing all cover invalidates an exposed home")
	w.trees.fallen[0] = 1
	w.trees.dead_c[0] = .1
	animals.positions[0] = w.trees.positions[0]
	animals.home_positions[0] = animals._find_home(0)
	assert(
		animals.home_quality(0) > .1, "Fallen wood homes remain inside the supported cover radius"
	)
	w.trees.dead_c[0] = 0
	assert(animals.home_quality(0) == 0, "Exhausted wood supplies no shelter cover")
	w.trees.fallen[0] = 0
	w.trees.alive.fill(1)
	var home := animals.home_positions[0]
	w.water.depth[w.water.index_at(home.x, home.z)] = 1
	assert(animals.home_quality(0) == 0, "Flooded shelter is unusable")
	# Derived tall grass cannot survive removal of its live plant donor.
	var cfg: ForestSettings = CONFIG.duplicate(true)
	cfg.tree_attempts = 0
	var land := ForestLandscape.new(cfg)
	var water := ForestWatershed.new(land)
	var plants := ForestTrees.new(land)
	var grass := -1
	for i in cfg.plants.size():
		if cfg.plants[i].species_id == &"wood_small_reed":
			grass = i
	assert(grass >= 0)
	plants._append(grass, Vector3(340, land.height_at(340, 270), 270), 1.4, 2)
	var cover := ForestGroundcover.new(water)
	cover.bind_plants(plants)
	assert(Array(cover.structure).max() > 2.0, "Tall stand exceeds human eye height")
	plants.alive[0] = 0
	cover.refresh()
	assert(Array(cover.structure).max() == 0 and Array(cover.biomass).max() == 0)
	var mesh := ForestShelterMesh.build()
	assert(mesh.get_aabb().size.y > .8 and mesh.get_faces().size() > 300)
	var report := {
		"passed": true,
		"local_storm_and_calm": pair,
		"exact_local_continuation": true,
		"cover_and_flood_controls": true,
		"tall_grass_donor_control": true
	}
	FileAccess.open("res://artifacts/wild-understory-check.json", FileAccess.WRITE).store_string(
		JSON.stringify(report, "  ")
	)
	print("WILD_UNDERSTORY ", JSON.stringify(report))
	quit()
