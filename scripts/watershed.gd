class_name ForestWatershed
extends RefCounted

## Engineering stock is counted in coarse bundles of sticks, not metres of
## timber or unaccounted ecosystem C. Each placed bundle is a persistent,
## ordinary ForestBarrier; there is no separate fuel counter to diverge on load.
const BEAVER_STOCK := 36
const BEAVER_FACE_CAP := 4
const BEAVER_STICK_RISE_M := .14
const BEAVER_HEARING_M := 18.0
const BEAVER_PREFIX := "beaver:"
const NO_SPEAKER := Vector2i(-1, -1)
const SPEAKER_STRENGTH := 32.0  # Same uncalibrated relative-power scale as Q*head_drop.
var speaker_face := NO_SPEAKER

## Native local-inertial surface flow + two-layer bucket soil, all in SI.
## Public arrays are read-only snapshots, never the authoritative reserves.
var source_indices := PackedInt32Array()
var source_flow_m3_s := PackedFloat64Array()  # Per-cell external input, m³/s.
var config: ForestSettings
var resolution: int
var cell_size: float
var cell_area: float
var landscape: ForestLandscape
var bed := PackedFloat64Array()
var depth := PackedFloat64Array()
var soil := PackedFloat64Array()
var flux_x := PackedFloat64Array()
var flux_z := PackedFloat64Array()
var top_water_m := PackedFloat64Array()
var root_water_m := PackedFloat64Array()
var pending_water_m := PackedFloat64Array()
var ground_water_m := PackedFloat64Array()
var seepage_m_s := PackedFloat64Array()
var native = ClassDB.instantiate(&"ForestHydroNative")
var stats := {}
var raining := false
var inflow := 0.0
var outflow := 0.0
var infiltrated := 0.0
var evaporated := 0.0
var deep_drain := 0.0
var soil_volume := 0.0
var initial_volume := 0.0
var clock := 0.0
var barriers: Array[ForestBarrier] = []
var crest_x := PackedFloat64Array()
var crest_z := PackedFloat64Array()


func _init(land: ForestLandscape) -> void:
	landscape = land
	config = land.settings
	resolution = land.settings.water_resolution
	cell_size = land.settings.extent / resolution
	cell_area = cell_size * cell_size
	# Packed arrays are copy-on-write; allocate each explicitly.
	bed.resize(resolution * resolution)
	depth.resize(resolution * resolution)
	soil.resize(resolution * resolution)
	source_flow_m3_s.resize(resolution * resolution)
	for j in resolution:
		for i in resolution:
			var k := j * resolution + i
			var x := (i + 0.5) * cell_size
			var z := (j + 0.5) * cell_size
			bed[k] = landscape.height_at(x, z)
			if (
				z < config.headwater_length
				and absf(x - landscape.channel_x(z)) < config.headwater_width / 2
			):
				source_indices.append(k)
			var d := absf(x - landscape.channel_x(z))
			depth[k] = (
				maxf(0.0, 0.65 - (bed[k] - landscape.height_at(landscape.channel_x(z), z)))
				if d < 10.0
				else 0.0
			)
			depth[k] = maxf(depth[k], landscape.initial_spring_depth(x, z))
			soil[k] = 0.4 + 0.4 * exp(-d / 22.0)
			if config.scenario_id == "wasteland":
				soil[k] *= .42
			var wet := landscape.wetland_weight(x, z)
			if wet > .1:
				var c := landscape.wetland_center()
				var stage := landscape.height_at(landscape.channel_x(c.y), c.y) + .5
				depth[k] = maxf(depth[k], maxf(0, stage - bed[k]))
				soil[k] = lerpf(soil[k], .96, wet)
	assert(
		not source_indices.is_empty(),
		"Grid misses headwater source; refine resolution or widen source"
	)
	for k in source_indices:
		source_flow_m3_s[k] = config.headwater_m3_s / source_indices.size()
	if config.spring_enabled:
		var spring := landscape.spring_position()
		var k := index_at(spring.x, spring.y)
		source_flow_m3_s[k] += config.spring_flow_m3_s
		if not source_indices.has(k):
			source_indices.append(k)
	var weights := PackedFloat64Array()
	var source_total := 0.0
	for k in source_indices:
		weights.append(source_flow_m3_s[k])
		source_total += source_flow_m3_s[k]
	assert(native != null, "Build native hydrology with tools/build_hydro.sh")
	var profile := config.soil_profile
	var options := {
		"max_step_s": config.water_step,
		"cfl": config.water_cfl,
		"manning_n": config.manning_n,
		"theta": config.water_theta,
		"max_froude": config.max_froude,
		"rain_m_s": config.rainfall_m_s,
		"source_m3_s": source_total,
		"source_weights": weights,
		"soil_interval_s": config.soil_interval_s,
		"top_m": profile.top_depth_m,
		"root_m": profile.root_depth_m,
		"porosity": profile.porosity,
		"field_theta": profile.field_capacity_theta,
		"residual_theta": profile.residual_theta,
		"conductivity_m_s": profile.saturated_conductivity_m_s,
		"root_conductivity_m_s": profile.root_conductivity_m_s,
		"evaporation_m_s": config.evaporation_m_s
	}
	options.merge(
		{
			"groundwater": profile.groundwater_enabled,
			"aquifer_m": profile.aquifer_depth_m,
			"specific_yield": profile.specific_yield,
			"lateral_k_m_s": profile.lateral_conductivity_m_s,
			"initial_groundwater_fraction": profile.initial_groundwater_fraction
		}
	)
	var ok: bool = native.configure(
		resolution, cell_size, options, bed, depth, soil, source_indices, _initial_groundwater()
	)
	assert(ok, "Invalid native hydrology inputs")
	_rebuild_crests()
	sync_fields()


func _initial_groundwater() -> PackedFloat64Array:
	var values := PackedFloat64Array()
	values.resize(depth.size())
	var profile := config.soil_profile
	if profile.groundwater_enabled:
		for k in depth.size():
			# Initial persistent stream is connected to a saturated shallow store.
			# This is a declared scenario initial condition, not water created later.
			var fraction := 1.0 if depth[k] > 0 else profile.initial_groundwater_fraction
			values[k] = profile.aquifer_depth_m * profile.specific_yield * fraction
	return values


func volume() -> float:
	return native.metrics().surface_m3


func balance_error() -> float:
	return native.metrics().balance_error_m3


func volume_in(bounds: Rect2) -> float:
	# Explicit readback for a diagnostic; never a per-cell extension call.
	sync_fields()
	var total := 0.0
	for j in resolution:
		for i in resolution:
			if bounds.has_point(Vector2((i + .5) * cell_size, (j + .5) * cell_size)):
				total += depth[j * resolution + i] * cell_area
	return total


func _internal_face(axis: int, cell: int) -> bool:
	if cell < 0 or cell >= resolution * resolution:
		return false
	if axis == 0:
		return cell % resolution + 1 < resolution
	return axis == 1 and cell + resolution < resolution * resolution


func beaver_face_position(axis: int, cell: int) -> Vector2:
	@warning_ignore("integer_division")
	var center := Vector2(cell % resolution + .5, cell / resolution + .5)
	return (center + (Vector2.RIGHT if axis == 0 else Vector2.DOWN) * .5) * cell_size


func valid_speaker(face: Variant) -> bool:
	return face is Vector2i and (face == NO_SPEAKER or _internal_face(face.x, face.y))


func nearest_internal_face(position: Vector2) -> Vector2i:
	if (
		not position.is_finite()
		or not Rect2(Vector2.ZERO, Vector2.ONE * config.extent).has_point(position)
	):
		return NO_SPEAKER
	var k := index_at(position.x, position.y)
	var best := NO_SPEAKER
	var nearest := INF
	for face: Vector2i in [
		Vector2i(0, k), Vector2i(1, k), Vector2i(0, k - 1), Vector2i(1, k - resolution)
	]:
		if not _internal_face(face.x, face.y):
			continue
		var d := position.distance_squared_to(beaver_face_position(face.x, face.y))
		if d < nearest:
			nearest = d
			best = face
	return best


func beaver_sticks() -> Array[Vector2i]:
	var sticks: Array[Vector2i] = []
	for b in barriers:
		var id := String(b.barrier_id)
		if id.begins_with(BEAVER_PREFIX):
			var parts := id.split(":")
			sticks.append(Vector2i(parts[1].to_int(), parts[2].to_int()))
	return sticks


func _beaver_crest(axis: int, k: int, level: int, elevation: PackedFloat64Array) -> float:
	return (
		maxf(elevation[k], elevation[k + (1 if axis == 0 else resolution)])
		+ level * BEAVER_STICK_RISE_M
	)


func _beaver_obstacle(face: Vector2i, level: int, elevation: PackedFloat64Array) -> ForestBarrier:
	var b := ForestBarrier.new()
	var center := beaver_face_position(face.x, face.y)
	var span := (Vector2.DOWN if face.x == 0 else Vector2.RIGHT) * .48 * cell_size
	b.start = center - span
	b.end = center + span
	b.crest = _beaver_crest(face.x, face.y, level, elevation)
	b.barrier_id = StringName("%s%d:%d:%d" % [BEAVER_PREFIX, face.x, face.y, level])
	return b


## Decode the small placement ledger before committing a whole-world restore.
## All geometry, IDs and elevations are derived from the recorded faces.
func beaver_obstacles(sticks: Variant, elevation: PackedFloat64Array) -> Variant:
	if not sticks is Array or sticks.size() > BEAVER_STOCK or elevation.size() != bed.size():
		return null
	var result: Array[ForestBarrier] = []
	var counts := {}
	for face in sticks:
		if not face is Vector2i or not _internal_face(face.x, face.y):
			return null
		var level := int(counts.get(face, 0)) + 1
		if level > BEAVER_FACE_CAP:
			return null
		counts[face] = level
		result.append(_beaver_obstacle(face, level, elevation))
	return result


## Listen only to a bounded local window of already-submitted model fields.
## Relative acoustic-power proxy Q*head_drop (m4/s); not a calibrated sound
## model. A speaker is an optional assay stimulus, never a water/flux source.
func beaver_target(position: Vector2, speaker: Dictionary = {}) -> Dictionary:
	if speaker.is_empty() and speaker_face != NO_SPEAKER:
		speaker = {"axis": speaker_face.x, "cell": speaker_face.y, "strength": SPEAKER_STRENGTH}
	return _listen(position, speaker, false, false, [])


## Candidate support for same-budget controls: identical geometry, hearing
## disk, boundary/capacity rules; no selection for acoustic strength.
func beaver_candidates(position: Vector2, wet_only := true) -> Array[Dictionary]:
	var candidates: Array[Dictionary] = []
	_listen(position, {}, true, wet_only, candidates)
	return candidates


func _listen(
	position: Vector2,
	speaker: Dictionary,
	collect: bool,
	wet_only: bool,
	candidates: Array[Dictionary]
) -> Dictionary:
	if not position.is_finite():
		return {}
	var sticks := beaver_sticks()
	if sticks.size() >= BEAVER_STOCK:
		return {}
	var counts := {}
	for face in sticks:
		counts[face] = int(counts.get(face, 0)) + 1
	var strongest := 1e-8
	var selected := Vector2i(-1, -1)
	var radius2 := BEAVER_HEARING_M * BEAVER_HEARING_M
	var dx := cell_size
	var n := resolution
	for z in range(
		maxi(0, floori((position.y - BEAVER_HEARING_M) / dx) - 1),
		mini(n, ceili((position.y + BEAVER_HEARING_M) / dx) + 1)
	):
		for x in range(
			maxi(0, floori((position.x - BEAVER_HEARING_M) / dx) - 1),
			mini(n, ceili((position.x + BEAVER_HEARING_M) / dx) + 1)
		):
			var k := z * n + x
			for axis in 2:
				if (
					not _internal_face(axis, k)
					or int(counts.get(Vector2i(axis, k), 0)) >= BEAVER_FACE_CAP
				):
					continue
				var distance2 := position.distance_squared_to(beaver_face_position(axis, k))
				if distance2 > radius2:
					continue
				var j := k + (1 if axis == 0 else n)
				if collect:
					if not wet_only or maxf(depth[k], depth[j]) > .01:
						candidates.append(
							{"axis": axis, "cell": k, "position": beaver_face_position(axis, k)}
						)
					continue
				var q := flux_x[k] if axis == 0 else flux_z[k]
				var drop := bed[k] + depth[k] - bed[j] - depth[j]
				var acoustic_power := maxf(0, q * dx * drop)
				if speaker.get("cell", -1) == k and speaker.get("axis", -1) == axis:
					acoustic_power += maxf(0.0, float(speaker.get("strength", 0.0)))
				acoustic_power /= 1.0 + distance2 / 16.0
				if acoustic_power > strongest:
					strongest = acoustic_power
					selected = Vector2i(axis, k)
	if selected.x < 0:
		return {}
	return {
		"position": beaver_face_position(selected.x, selected.y),
		"axis": selected.x,
		"cell": selected.y
	}


func place_beaver_branch(target: Dictionary) -> bool:
	if not target.get("axis") is int or not target.get("cell") is int:
		return false
	var axis: int = target.axis
	var k: int = target.cell
	if not _internal_face(axis, k):
		return false
	var face := Vector2i(axis, k)
	var sticks := beaver_sticks()
	var level := sticks.count(face) + 1
	if sticks.size() >= BEAVER_STOCK or level > BEAVER_FACE_CAP:
		return false
	var b := _beaver_obstacle(face, level, bed)
	# This centred, sub-face span crosses exactly one pair of cell centres.
	# Preserve unrelated/user crests; do not rasterize every obstacle per bundle.
	if axis == 0:
		crest_x[k] = maxf(crest_x[k], b.crest)
	else:
		crest_z[k] = maxf(crest_z[k], b.crest)
	var ok: bool = native.set_crests(crest_x, crest_z)
	assert(ok, "Invalid engineering crest field")
	if ok:
		barriers.append(b)
	return ok


func set_barrier(barrier: ForestBarrier, enabled: bool) -> void:
	# Replacing/removing by identity also permits moving an existing obstacle.
	for i in range(barriers.size() - 1, -1, -1):
		if barriers[i].barrier_id == barrier.barrier_id:
			barriers.remove_at(i)
	if enabled:
		assert(barrier.start.distance_to(barrier.end) > 0)
		barriers.append(barrier)
	_rebuild_crests()


static func crests_for(
	elevation: PackedFloat64Array, n: int, dx: float, obstacles: Array[ForestBarrier]
) -> Dictionary:
	var east := PackedFloat64Array()
	var south := PackedFloat64Array()
	east.resize(n * n)
	south.resize(n * n)
	for j in n:
		for i in n:
			var k := j * n + i
			if i < n - 1:
				east[k] = maxf(elevation[k], elevation[k + 1])
			if j < n - 1:
				south[k] = maxf(elevation[k], elevation[k + n])
	# A short barrier touches only a small rectangle. The old nested
	# all-cells x all-obstacles pass made later manual edits/restores expensive.
	for barrier in obstacles:
		var low := barrier.start.min(barrier.end) / dx
		var high := barrier.start.max(barrier.end) / dx
		for j in range(maxi(0, floori(low.y) - 2), mini(n, ceili(high.y) + 1)):
			for i in range(maxi(0, floori(low.x) - 2), mini(n, ceili(high.x) + 1)):
				var k := j * n + i
				var point := Vector2((i + .5) * dx, (j + .5) * dx)
				if (
					i + 1 < n
					and (
						Geometry2D.segment_intersects_segment(
							point, point + Vector2(dx, 0), barrier.start, barrier.end
						)
						!= null
					)
				):
					east[k] = maxf(east[k], barrier.crest)
				if (
					j + 1 < n
					and (
						Geometry2D.segment_intersects_segment(
							point, point + Vector2(0, dx), barrier.start, barrier.end
						)
						!= null
					)
				):
					south[k] = maxf(south[k], barrier.crest)
	return {"east": east, "south": south}


## Deposited bundles rest on the mobile substrate; player barriers are staked
## in place and retain their absolute crest. Settling neither spends a stick nor
## changes any water store. Called only by the model writer after replacing bed.
func settle_beaver_wood() -> void:
	for b in barriers:
		var id := String(b.barrier_id)
		if not id.begins_with(BEAVER_PREFIX):
			continue
		var parts := id.split(":")
		var axis := parts[1].to_int()
		var k := parts[2].to_int()
		b.crest = _beaver_crest(axis, k, parts[3].to_int(), bed)


func _rebuild_crests() -> void:
	var fields := crests_for(bed, resolution, cell_size, barriers)
	crest_x = fields.east
	crest_z = fields.south
	assert(native.set_crests(crest_x, crest_z))


func step(
	dt: float, copy_fields := true, liquid_m_s := -1.0, liquid_field := PackedFloat64Array()
) -> void:
	var ok: bool
	if not liquid_field.is_empty():
		ok = native.advance_field(dt, liquid_field)
	else:
		ok = (
			native.advance(dt, raining) if liquid_m_s < 0 else native.advance_forced(dt, liquid_m_s)
		)
	assert(ok, "Native hydrology advance failed")
	clock += dt
	if copy_fields:
		sync_fields()


func sync_fields() -> void:
	var fields: Dictionary = native.fields()
	bed = fields.bed
	depth = fields.depth
	soil = fields.soil  # Derived saturation of the combined soil profile, not theta.
	top_water_m = fields.top_water_m
	root_water_m = fields.root_water_m
	pending_water_m = fields.pending_water_m
	ground_water_m = fields.ground_water_m
	seepage_m_s = fields.seepage_m_s
	flux_x = fields.qx
	flux_z = fields.qz
	stats = native.metrics()
	clock = stats.time_s
	inflow = stats.input_m3
	outflow = stats.outlet_m3
	infiltrated = stats.infiltrated_m3  # Internal transfer; NEVER an external sink.
	evaporated = stats.evaporated_m3
	deep_drain = stats.deep_drain_m3
	soil_volume = stats.soil_m3
	initial_volume = stats.initial_m3  # Surface + both layers + pending reserve.


func save_state(path: String) -> Error:
	var interventions: Array[Dictionary] = []
	for barrier in barriers:
		interventions.append(
			{
				"id": barrier.barrier_id,
				"start": barrier.start,
				"end": barrier.end,
				"crest": barrier.crest
			}
		)
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_var(
		{
			"version": 1,
			"native": native.snapshot(),
			"raining": raining,
			"speaker_face": speaker_face,
			"barriers": interventions,
			"land_seed": config.seed,
			"extent_m": config.extent
		}
	)
	file.flush()
	return file.get_error()


func load_state(path: String) -> bool:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return false
	var state: Variant = file.get_var()
	if (
		not state is Dictionary
		or state.get("version") != 1
		or state.get("land_seed") != config.seed
		or state.get("extent_m") != config.extent
		or not valid_speaker(state.get("speaker_face", NO_SPEAKER))
		or not state.get("barriers") is Array
		or not state.get("raining") is bool
	):
		return false
	var saved: Dictionary = state.get("native", {})
	var current: Dictionary = native.snapshot()
	if (
		saved.get("n") != resolution
		or saved.get("dx") != cell_size
		or saved.get("options") != current.options
		or saved.get("bed") != current.bed
		or saved.get("sources") != current.sources
		or saved.get("source_weights") != current.source_weights
	):
		return false
	var restored_barriers: Array[ForestBarrier] = []
	var restored_sticks: Array[Vector2i] = []
	for entry in state.barriers:
		if (
			not entry is Dictionary
			or not entry.get("start") is Vector2
			or not entry.get("end") is Vector2
			or not entry.get("crest") is float
			or not (entry.get("id") is String or entry.get("id") is StringName)
			or not entry.start.is_finite()
			or not entry.end.is_finite()
			or not is_finite(entry.crest)
			or entry.start == entry.end
		):
			return false
		var barrier := ForestBarrier.new()
		barrier.barrier_id = entry.id
		barrier.start = entry.start
		barrier.end = entry.end
		barrier.crest = entry.crest
		if String(barrier.barrier_id).begins_with(BEAVER_PREFIX):
			var parts := String(barrier.barrier_id).split(":")
			if parts.size() != 4 or not parts[1].is_valid_int() or not parts[2].is_valid_int():
				return false
			var face := Vector2i(parts[1].to_int(), parts[2].to_int())
			var level := restored_sticks.count(face) + 1
			if (
				not _internal_face(face.x, face.y)
				or restored_sticks.size() >= BEAVER_STOCK
				or level > BEAVER_FACE_CAP
			):
				return false
			var expected := _beaver_obstacle(face, level, saved.bed)
			if (
				expected.barrier_id != barrier.barrier_id
				or expected.start != barrier.start
				or expected.end != barrier.end
				or expected.crest != barrier.crest
			):
				return false
			restored_sticks.append(face)
		restored_barriers.append(barrier)
	var expected_crests := crests_for(saved.bed, resolution, cell_size, restored_barriers)
	if (
		saved.get("crest_x") != expected_crests.east
		or saved.get("crest_z") != expected_crests.south
	):
		return false
	if not native.restore(saved):
		return false
	barriers = restored_barriers
	bed = saved.bed
	crest_x = saved.crest_x
	crest_z = saved.crest_z
	raining = state.raining
	speaker_face = state.get("speaker_face", NO_SPEAKER)
	sync_fields()
	return true


func index_at(x: float, z: float) -> int:
	return (
		clampi(int(z / cell_size), 0, resolution - 1) * resolution
		+ clampi(int(x / cell_size), 0, resolution - 1)
	)
