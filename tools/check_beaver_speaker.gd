extends SceneTree


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	set_meta(&"forest_scenario", "floodplain")
	var config := ForestScenarios.settings()
	const TICKS := 160
	# Pre-specified dry-bank choice from the first founder (closest dry face
	# at least 5 m away), same seed, trees and number of real model ticks.
	var arms := []
	for active in [false, true]:
		var land := ForestLandscape.new(config)
		var w := ForestWatershed.new(land)
		var soil := ForestSoil.new(w)
		var trees := ForestTrees.new(land, soil)
		var a := ForestAnimals.new(land, trees, w, soil)
		var id: int = a.species_members[-1][0]
		var p := Vector2(a.positions[id].x, a.positions[id].z)
		var best := INF
		var dry := w.NO_SPEAKER
		for f in w.beaver_candidates(p, false):
			var j: int = f.cell + (1 if f.axis == 0 else w.resolution)
			var d := p.distance_to(f.position)
			if maxf(w.depth[j], w.depth[f.cell]) > 1e-5 or d < 5 or d >= best:
				continue
			best = d
			dry = Vector2i(f.axis, f.cell)
		assert(dry != w.NO_SPEAKER)
		if active:
			w.speaker_face = dry
		for tick in TICKS:
			w.step(config.ecology_step_s)
			a.step(config.ecology_step_s * config.year_speed_multiplier)
		arms.append(
			{
				"active": active,
				"dry_face": dry,
				"distance": best,
				"dry_sticks": w.beaver_sticks().count(dry),
				"total": w.beaver_sticks().size(),
				"depth_m": w.depth[dry.y]
			}
		)
	assert(
		arms[0].dry_face == arms[1].dry_face and arms[0].dry_sticks == 0 and arms[1].dry_sticks >= 1
	)
	var report := {"passed": true, "ticks": TICKS, "arms": arms}
	(
		FileAccess
		. open("res://artifacts/beaver-live-speaker-check.json", FileAccess.WRITE)
		. store_string(JSON.stringify(report, "  "))
	)
	print("LIVE_SPEAKER ", JSON.stringify(report))
	quit()
