extends SceneTree

const CONFIG = preload("res://data/forest.tres")


func _initialize() -> void:
	var settings: ForestSettings = CONFIG.duplicate(true)
	settings.tree_attempts = 240
	settings.grass_attempts = 0
	settings.initial_fallen_fraction = 0
	settings.water_resolution = 4
	settings.headwater_length = 512
	settings.headwater_width = 512
	var land := ForestLandscape.new(settings)
	var trees := ForestTrees.new(land)
	var id := trees.wood_source_at(Vector2(200, 200), 400, 1)
	assert(id >= 0 and trees.alive[id])
	var p := Vector2(trees.positions[id].x, trees.positions[id].z)
	assert(trees.wood_source_at(p, 0, 1) == id)
	var initial := trees.snapshot()
	var mass := Vector3(trees.biomass_c[id], trees.biomass_n[id], trees.biomass_p[id])
	var pool := trees.available_wood_c(id)
	assert(trees.cut_wood(id, pool + 1, p) == Vector3.ZERO and trees.snapshot() == initial)
	var wood := trees.cut_wood(id, 1, p + Vector2.DOWN)
	assert(wood.x == 1 and wood.y > 0 and wood.z > 0)
	assert(trees.fallen[id] and not trees.alive[id] and trees.inspect(id).cut_stem)
	assert(is_equal_approx(trees.yaw[id], PI / 2))
	assert(is_equal_approx(trees.available_wood_c(id), pool - wood.x))
	var cut := trees.snapshot()
	assert(trees.restore(initial) and trees.cut_stems.is_empty())
	assert(trees.restore(cut) and trees.snapshot() == cut)
	var bad := cut.duplicate(true)
	bad.cut_stems[id] = 1.0
	assert(not trees.restore(bad) and trees.snapshot() == cut)
	var deliveries := 1
	while trees.available_wood_c(id) >= 1:
		wood += trees.cut_wood(id, 1, p)
		deliveries += 1
	assert(deliveries == floori(pool))
	assert(trees.wood_source_at(p, 0, 1) == -1 and trees.cut_wood(id, 1, p) == Vector3.ZERO)
	var left := Vector3(trees.dead_c[id], trees.dead_n[id], trees.dead_p[id])
	assert(left.x > mass.x * .69 and (left + wood).is_equal_approx(mass))
	assert(trees.deaths == 1 and trees.cut_stems.size() == 1)
	for key in ["carbon_error_kg", "nitrogen_error_kg", "phosphorus_error_kg"]:
		assert(absf(trees.metrics()[key]) < 1e-8)
	# Physiological chamber: same live trees, ordinary native growth/stress and
	# death, no animals or windthrow. No claim about emergent valley hydraulics.
	var open := ForestTrees.new(land)
	var pond := ForestTrees.new(land)
	var open_water := _chamber(land, 0.0)
	var pond_water := _chamber(land, 0.90)
	open.step(ForestClimate.DAY_S, open_water, 0)
	pond.step(ForestClimate.DAY_S, pond_water, 0)
	assert(pond.alive == open.alive, "one wet day must not fell a stand")
	open.step(69 * ForestClimate.DAY_S, open_water, 0)
	pond.step(69 * ForestClimate.DAY_S, pond_water, 0)
	var drowned := 0
	var snag := -1
	var survivors := 0
	for i in initial.alive.size():
		var d: ForestPlantDefinition = settings.plants[initial.species[i]]
		if d.growth_form != &"tree" or not open.alive[i]:
			continue
		if not pond.alive[i]:
			drowned += 1
			snag = i
			assert(pond.dead_c[i] > 0 and not pond.fallen[i] and pond.stress[i] >= d.lethal_stress)
		elif d.flood_depth_m >= .6:
			survivors += 1
	assert(drowned > 0 and survivors > 0)
	var before_decay := pond.metrics()
	var snag_c_before := pond.dead_c[snag]
	pond.step(ForestClimate.DAY_S, pond_water, 0)
	assert(pond.dead_c[snag] < snag_c_before and pond.litter_kg_c > float(before_decay.litter_kg_c))
	var report := {
		"passed": true,
		"cut_kg_c": wood.x,
		"felled": 1,
		"remaining_bole_kg_c": left.x,
		"deliveries": deliveries,
		"standing_flood_kills_70_days": drowned,
		"tolerant_trees_alive_70_days": survivors,
		"forced_depth_m": .9,
		"boundary": "Controlled plant physiology, not a valley flood measurement."
	}
	FileAccess.open("res://artifacts/beaver-wood-check.json", FileAccess.WRITE).store_string(
		JSON.stringify(report, "  ")
	)
	print("BEAVER_WOOD_CHECK PASS ", JSON.stringify(report))
	quit()


func _chamber(land: ForestLandscape, stage: float) -> ForestWatershed:
	var water := ForestWatershed.new(land)
	var flat := PackedFloat64Array()
	flat.resize(16)
	var depth := flat.duplicate()
	depth.fill(stage)
	var soil := flat.duplicate()
	soil.fill(.8)
	assert(
		water.native.configure(
			4,
			land.settings.extent / 4,
			{"max_step_s": 5.0, "source_m3_s": 0.0, "outlet": false},
			flat,
			depth,
			soil,
			PackedInt32Array()
		)
	)
	water.sync_fields()
	return water
