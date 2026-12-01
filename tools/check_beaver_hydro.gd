extends SceneTree


func _initialize() -> void:
	var land := ForestLandscape.new(load("res://data/forest.tres"))
	var open := ForestWatershed.new(land)
	var w := ForestWatershed.new(land)
	var z := land.settings.extent * .4
	var site := Vector2(land.channel_x(z), z)
	assert(w.beaver_target(site).is_empty(), "wet/steep but stationary water must be silent")
	open.step(25)
	w.step(25)
	var t := w.beaver_target(site)
	assert(not t.is_empty())
	assert(t.position.distance_to(site) <= w.BEAVER_HEARING_M)
	var candidates := w.beaver_candidates(site)
	assert(candidates.has(t))
	var k: int = t.cell
	var j := k + (1 if t.axis == 0 else w.resolution)
	var h := maxf(w.bed[k], w.bed[j])
	var crest0 := w.crest_z.duplicate() if t.axis == 0 else w.crest_x.duplicate()
	for i in w.BEAVER_FACE_CAP:
		assert(w.place_beaver_branch(t))
		assert(
			is_equal_approx(
				(w.crest_x if t.axis == 0 else w.crest_z)[k], h + (i + 1) * w.BEAVER_STICK_RISE_M
			)
		)
	assert(not w.place_beaver_branch(t))
	assert(not w.beaver_candidates(site).has(t), "cannot announce capped face")
	assert(crest0 == (w.crest_z if t.axis == 0 else w.crest_x))
	# Reconstruction from independent native geometry intersection must match
	# the fast single-face submission, including all untouched neighbour faces.
	var faces := ForestWatershed.crests_for(w.bed, w.resolution, w.cell_size, w.barriers)
	assert(faces.east == w.crest_x and faces.south == w.crest_z)
	var other := land.channel_barrier()
	w.set_barrier(other, true)
	assert(w.barriers.has(other) and w.barriers.size() == w.BEAVER_FACE_CAP + 1)
	w.set_barrier(other, false)
	assert(w.crest_x == faces.east and w.crest_z == faces.south)
	assert(open.depth == w.depth, "placing sticks cannot itself invent retained water")
	open.step(1.5)
	w.step(1.5)
	var q0 := (open.flux_x if t.axis == 0 else open.flux_z)[k]
	var q1 := (w.flux_x if t.axis == 0 else w.flux_z)[k]
	assert(absf(q1) < absf(q0) and w.depth != open.depth, "native flow changed, not just view")
	assert(absf(w.balance_error()) < 1e-5)

	# Dry speaker spends the same stock without drawing any fictitious water.
	var dry := Vector2(22, 38)
	var speaker := {"axis": 0, "cell": w.index_at(dry.x, dry.y), "strength": 1.0}
	assert(w.beaver_target(dry).is_empty())
	var acoustic := w.beaver_target(dry, speaker)
	assert(acoustic.cell == speaker.cell and acoustic.axis == 0)
	assert(w.beaver_target(dry + Vector2(27, 0), speaker).is_empty())
	assert(w.beaver_candidates(dry).is_empty() and w.beaver_candidates(dry, false).has(acoustic))
	assert(w.speaker_face == w.NO_SPEAKER)
	assert(w.nearest_internal_face(Vector2(-1, 40)) == w.NO_SPEAKER)
	assert(w.nearest_internal_face(acoustic.position) == Vector2i(acoustic.axis, acoustic.cell))
	var unchanged: Dictionary = w.native.snapshot()
	w.speaker_face = w.nearest_internal_face(acoustic.position)
	assert(w.beaver_target(dry) == acoustic and w.beaver_target(dry + Vector2(27, 0)).is_empty())
	assert(w.native.snapshot() == unchanged, "powered speaker must not inject flow or obstructions")
	assert(w.place_beaver_branch(acoustic))
	assert(absf(w.balance_error()) < 1e-5)
	var path := "res://artifacts/beaver-hydro-check.bin"
	assert(w.save_state(path) == OK)
	var fresh := ForestWatershed.new(land)
	assert(fresh.load_state(path))
	assert(w.beaver_sticks() == fresh.beaver_sticks())
	assert(fresh.speaker_face == w.speaker_face and fresh.beaver_target(dry) == acoustic)
	var invalid: Dictionary = FileAccess.open(path, FileAccess.READ).get_var()
	invalid.speaker_face = Vector2i(1, -3)
	var bad_path := "res://artifacts/beaver-hydro-invalid-speaker.bin"
	FileAccess.open(bad_path, FileAccess.WRITE).store_var(invalid)
	assert(not fresh.load_state(bad_path) and fresh.speaker_face == w.speaker_face)
	fresh.speaker_face = fresh.NO_SPEAKER
	assert(fresh.beaver_target(dry).is_empty())
	w.step(3)
	fresh.step(3)
	assert(w.depth == fresh.depth and w.flux_x == fresh.flux_x and w.flux_z == fresh.flux_z)
	assert(w.beaver_obstacles([Vector2i(0, w.resolution - 1)], w.bed) == null)
	assert(not w.place_beaver_branch({"axis": 2, "cell": 0}))
	# No global bootstrap stock: building on distinct valid faces continues
	# beyond 36, still bounded by per-face capacity and the material owner.
	for i in 40:
		assert(w.place_beaver_branch({"axis": 0, "cell": i}))
	assert(w.beaver_sticks().size() > 36 and not w.beaver_candidates(site).is_empty())
	var result := {
		"passed": true,
		"face": k,
		"axis": t.axis,
		"radius_m": w.BEAVER_HEARING_M,
		"open_flux_m2_s": q0,
		"built_flux_m2_s": q1,
		"balance_m3": w.balance_error(),
		"speaker_dry": true,
		"playable_speaker_roundtrip": true,
		"face_cap": w.BEAVER_FACE_CAP,
		"resume_exact": true
	}
	var f := FileAccess.open("res://artifacts/beaver-hydro-check.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(result, "  "))
	print("BEAVER_HYDRO ", JSON.stringify(result))
	quit()
