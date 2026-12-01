extends SceneTree

## Matched-site policy assay. See verification/beaver-field-protocol.md.
const ARMS := ["open", "sound", "random_wet", "speaker"]
const DIR := "res://artifacts/beaver-field"


func _initialize() -> void:
	call_deferred("_run")


var site_fraction := .45
var output_dir := DIR


func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--site-percent="):
			var percent := arg.trim_prefix("--site-percent=").to_int()
			if percent < 15 or percent > 85:
				quit(2)
				return
			site_fraction = percent / 100.0
			output_dir = DIR + "/site-" + str(percent)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(output_dir))
	var rows := []
	var passed := true
	for seed_id in range(29017, 29021):
		for arm in ARMS:
			var result := _one(seed_id, arm)
			rows.append(result)
			print("FIELD ", JSON.stringify(result))
			passed = passed and result.valid
	var out := FileAccess.open(output_dir + "/report.json", FileAccess.WRITE)
	out.store_string(JSON.stringify({"runs": rows, "passed": passed}, "  "))
	out.close()
	quit(0 if passed else 1)


func _one(seed_id: int, arm: String) -> Dictionary:
	var config: ForestSettings = load("res://data/forest.tres").duplicate(true)
	config.seed = seed_id
	var land := ForestLandscape.new(config)
	var w := ForestWatershed.new(land)
	w.step(60.0)
	var z := config.extent * site_fraction
	var center := Vector2(land.channel_x(z), z)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_id + 293
	var speaker := {}
	var best := INF
	# Fixed, initially dry face nearest the central listener (≤ 18 m).
	for f in w.beaver_candidates(center, false):
		if not _wet(w, f) and center.distance_to(f.position) < best:
			best = center.distance_to(f.position)
			speaker = {"axis": f.axis, "cell": f.cell, "strength": 1e6}
	var drops := 0
	var dry := 0
	var hits := 0
	var max_error := absf(w.balance_error())
	var min_depth: float = _min_depth(w.depth)
	var frames := []
	var origin := Vector2i(int(center.x / w.cell_size) - 12, int(z / w.cell_size) - 12)
	var reach := Rect2(0, config.extent * (site_fraction - .09), config.extent, config.extent * .18)
	for t in range(0, 181, 5):
		if t % 10 == 0 and t < 80 and arm != "open":
			for offset in [-4.0, 0.0, 4.0]:
				var p := Vector2(land.channel_x(z + offset), z + offset)
				var f := {}
				if arm == "random_wet":
					var candidates := w.beaver_candidates(p)
					if not candidates.is_empty():
						f = candidates[rng.randi_range(0, candidates.size() - 1)]
				else:
					f = w.beaver_target(p, speaker if arm == "speaker" else {})
				if not f.is_empty() and w.place_beaver_branch(f):
					drops += 1
					if not _wet(w, f):
						dry += 1
					if (
						arm == "speaker"
						and f.cell == speaker.get("cell", -1)
						and f.axis == speaker.get("axis", -1)
					):
						hits += 1
		if seed_id == 29017:
			var depths := []
			for j in range(origin.y, origin.y + 25):
				for i in range(origin.x, origin.x + 25):
					depths.append(roundi(1000 * w.depth[j * w.resolution + i]))
			var sticks := []
			for k in w.beaver_sticks():
				sticks.append(
					[
						k.x,
						k.y % w.resolution - origin.x,
						floori(float(k.y) / w.resolution) - origin.y
					]
				)
			frames.append(
				{"t": t, "depth_mm": depths, "sticks": sticks, "reach_m3": w.volume_in(reach)}
			)
		if t < 180:
			w.step(5.0)
			max_error = maxf(max_error, absf(w.balance_error()))
			min_depth = minf(min_depth, _min_depth(w.depth))
	if not frames.is_empty():
		var file := FileAccess.open(output_dir + "/" + arm + ".json", FileAccess.WRITE)
		file.store_string(
			JSON.stringify(
				{
					"frames": frames,
					"cell_m": w.cell_size,
					"width": 25,
					"speaker":
					[
						speaker.get("axis", -1),
						int(speaker.get("cell", -1)) % w.resolution - origin.x,
						floori(float(speaker.get("cell", -1)) / w.resolution) - origin.y
					]
				}
			)
		)
	return {
		"seed": seed_id,
		"arm": arm,
		"drops": drops,
		"dry": dry,
		"on_speaker": hits,
		"reach_m3": w.volume_in(reach),
		"domain_m3": w.volume(),
		"outlet_m3": w.outflow,
		"max_balance_error_m3": max_error,
		"min_depth_m": min_depth,
		"valid":
		(
			max_error < 1e-5
			and min_depth >= -1e-12
			and (arm != "speaker" or not speaker.is_empty())
			and drops == (0 if arm == "open" else 24)
		)
	}


func _wet(w: ForestWatershed, f: Dictionary) -> bool:
	var other := int(f.cell) + (1 if f.axis == 0 else w.resolution)
	return maxf(w.depth[f.cell], w.depth[other]) > .01


func _min_depth(field: PackedFloat64Array) -> float:
	var value := INF
	for h in field:
		value = minf(value, h)
	return value
