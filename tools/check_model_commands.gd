extends SceneTree
## Also run with a template_release binary: GDScript assert expressions are erased.
## Never call a command (or test a result) only from inside an assert here.


func _initialize() -> void:
	var settings: ForestSettings = load("res://data/forest.tres").duplicate(true)
	settings.tree_attempts = 0
	var land := ForestLandscape.new(settings)
	var water := ForestWatershed.new(land)
	var soil := ForestSoil.new(water)
	var carbon := soil.native.diagnostic_field(0)
	var clouds := ForestCloudField.new(settings)
	var sample := clouds.native.sample_grid(2, settings.extent, Vector2.ZERO, .8, .001, 0)
	var before: Dictionary = water.native.snapshot()
	water.set_barrier(land.channel_barrier(), true)
	var after: Dictionary = water.native.snapshot()
	var failures: Array[String] = []
	if carbon.is_empty() or carbon.count(carbon[0]) == carbon.size():
		failures.append("native soil still has uniform initial stocks")
	if sample.is_empty() or sample.rates.size() != 4:
		failures.append("cloud field kernel was never configured")
	if after.crest_x == before.crest_x and after.crest_z == before.crest_z:
		failures.append("manual barrier did not reach the native flow solver")
	if after.crest_x != water.crest_x or after.crest_z != water.crest_z:
		failures.append("native and facade crests diverged")
	# A single flowing interior face moves both substrate and its native C/N/P.
	var plants := ForestTrees.new(land, soil)
	var player := ForestRestoration.new(water, soil, plants)
	var factors: PackedFloat64Array = water.native.snapshot().infiltration_factor
	if factors.is_empty() or factors.count(1.0) == factors.size():
		failures.append("plant/soil structure did not reach infiltration solver")
	var k := water.index_at(settings.extent * .5, settings.extent * .5)
	var cover := PackedFloat64Array()
	cover.resize(water.bed.size())
	water.flux_x[k] = 1.0
	player.step(1.0, cover)
	var moved: Dictionary = water.native.snapshot()
	if player.moved_kg <= 0 or moved.bed == after.bed or moved.bed != water.bed:
		failures.append("mobile bed update disagrees with hydraulic state")
	if soil.native.diagnostic_field(0)[k] >= carbon[k]:
		failures.append("transported substrate left its C/N/P behind")
	if not failures.is_empty():
		printerr("MODEL_COMMANDS failed: ", failures)
		quit(1)
		return
	print("MODEL_COMMANDS passed (debug_build=", OS.is_debug_build(), ")")
	quit()
