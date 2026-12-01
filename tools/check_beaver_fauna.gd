extends SceneTree

const ANIMAL_DEFINITION = preload("res://scripts/animal_definition.gd")
const CONFIG = preload("res://data/forest.tres")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var config: ForestSettings = CONFIG.duplicate(true)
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
	var ids: Array = a.species_members[-1]
	assert(ids.size() == 3)
	var founders: Array = []
	for id in ids:
		founders.append(a.positions[id])
		assert(a.definitions[a.species[id]].species_id == &"castor_fiber")
		assert(a._dry(a.positions[id], a.definitions[a.species[id]]))
		assert(a.positions[id].distance_to(a.positions[ids[0]]) < 3.0)
	var max_sticks := 0
	var first_tick := -1
	var last: int = 0
	var swam := false
	var approached := false
	for tick in 85:
		water.step(config.ecology_step_s)
		a.step(config.ecology_step_s * config.year_speed_multiplier)
		for id in ids:
			swam = swam or a.is_swimming(id)
			approached = approached or a.actions[id] == "seek_flow"
		var count := water.beaver_sticks().size()
		assert(count >= last and count <= water.BEAVER_STOCK)
		if count > last:
			if first_tick < 0:
				first_tick = tick + 1
			assert(a.restore(a.snapshot()), "In-progress building snapshot rejected")
		max_sticks = maxi(max_sticks, count)
		last = count
		if count == water.BEAVER_STOCK:
			break
	assert(first_tick > 0 and approached and swam)
	assert(max_sticks >= 6, "Riparian founders must construct, not just approach or animate")
	var report := {
		"passed": true,
		"default_seed": config.seed,
		"founders": founders,
		"first_tick": first_tick,
		"placed": max_sticks,
		"stock": water.BEAVER_STOCK,
		"swam": swam,
		"approached": approached,
		"legacy_continuation": true
	}
	FileAccess.open("res://artifacts/beaver-fauna-check.json", FileAccess.WRITE).store_string(
		JSON.stringify(report, "  ")
	)
	print("BEAVER_FAUNA_CHECK PASS ", JSON.stringify(report))
	quit()
