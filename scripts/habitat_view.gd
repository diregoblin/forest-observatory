class_name ForestHabitatView
extends Node3D

## Bounded representatives of model pools, actual homes/tracks and spatial sound.
## No ecological stocks or decisions advance in this view.
# Presentation limits only; they never alter ecology or save configuration.
@export var insect_view_distance_m := 18.0
@export var footprint_view_distance_m := 40.0
@export var home_view_distance_m := 60.0
@export var rootplate_view_distance_m := 100.0
var last_submitted_instances := 0
var last_visibility_updates := 0

var terrain: Terrain3D
var habitat: ForestHabitat
var observer: Camera3D
var bugs := MultiMeshInstance3D.new()
var footprints := MultiMeshInstance3D.new()
var homes := MultiMeshInstance3D.new()
var cut_stumps := MultiMeshInstance3D.new()
var rootplates := MultiMeshInstance3D.new()
var sound := AudioStreamPlayer3D.new()
var chirp: AudioStreamWAV
var phrases: Array[AudioStreamWAV] = []
var phrase_index := 0
var rustle: AudioStreamWAV
var last_sound_s := -10.0
var last_seen_positions := PackedVector3Array()
var paused := false
var alarm_audio_serial := 0
var alarm_voices: Array[AudioStreamPlayer3D] = []
var alarm_play_count := 0  # Presentation diagnostic; never a biological counter.
var _track_geometry_cache := {}
var _candidates := {}
var _display_dirty := true
var _last_camera_position := Vector3(INF, INF, INF)
var _last_parent_transform := Transform3D.IDENTITY
var _last_distances := PackedFloat64Array()


func _batch(node: MultiMeshInstance3D, mesh: Mesh, count: int, color: Color) -> void:
	node.multimesh = MultiMesh.new()
	node.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	node.multimesh.use_colors = true
	node.multimesh.use_custom_data = node == bugs or node == homes
	node.multimesh.mesh = mesh
	node.multimesh.instance_count = count
	node.multimesh.visible_instance_count = 0
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 1
	node.material_override = mat
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)


func configure(model: ForestHabitat, camera: Camera3D, ground: Terrain3D = null) -> void:
	terrain = ground
	_track_geometry_cache.clear()
	habitat = model
	observer = camera
	var bug := SphereMesh.new()
	bug.radius = .022
	bug.height = .028
	bug.radial_segments = 6
	bug.rings = 3
	_batch(bugs, bug, 128, Color(.68, .49, .12))
	var insect_material := ShaderMaterial.new()
	insect_material.shader = load("res://shaders/habitat_insects.gdshader")
	bugs.material_override = insect_material
	bugs.extra_cull_margin = 1
	var print_mesh := PlaneMesh.new()
	print_mesh.size = Vector2(2, 2)
	_batch(footprints, print_mesh, ForestHabitat.TRACK_LIMIT * 2, Color.WHITE)
	var print_material := ShaderMaterial.new()
	print_material.shader = preload("res://shaders/footprint.gdshader")
	footprints.material_override = print_material
	_batch(homes, ForestShelterMesh.build(), 256, Color.WHITE)
	var shelter_material := ShaderMaterial.new()
	shelter_material.shader = preload("res://shaders/shelter.gdshader")
	shelter_material.set_shader_parameter(
		"turf_albedo_height", load("res://art/ground-turf/albedo-height.png")
	)
	homes.material_override = shelter_material
	homes.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	var root := CylinderMesh.new()
	root.top_radius = 1
	root.bottom_radius = 1
	root.height = .20
	root.radial_segments = 8
	_batch(rootplates, root, 256, Color(.19, .135, .07))
	var stump := CylinderMesh.new()
	stump.bottom_radius = .22
	stump.top_radius = .06
	stump.height = .43
	stump.radial_segments = 9
	_batch(cut_stumps, stump, 256, Color(.58, .38, .19))
	# Whistles in pairs or triplets. Time, length, start/end and arch (Hz).
	for phrase in [
		[
			[.0, .17, 1820, 2240, 470],
			[.22, .11, 2480, 1730, 210],
			[.46, .17, 1800, 2320, 485],
			[.69, .11, 2490, 1710, 200],
		],
		[
			[.0, .1, 2620, 1960, 160],
			[.13, .1, 2670, 1890, 180],
			[.26, .09, 2490, 1740, 205],
			[.55, .21, 1540, 2280, -260],
		],
		[
			[.0, .22, 1580, 1430, 440],
			[.34, .23, 1570, 1460, 470],
			[.68, .2, 1640, 1430, 460],
		],
	]:
		phrases.append(_phrase(phrase))
	chirp = phrases[0]
	rustle = preload("res://art/sound/litter0.wav")
	sound.max_distance = 45
	sound.unit_size = 6
	sound.volume_db = -17
	add_child(sound)
	var alarm_clip := _alarm_tone()
	for voice_id in 4:
		var voice := AudioStreamPlayer3D.new()
		voice.stream = alarm_clip
		voice.max_distance = 40
		voice.unit_size = 6
		voice.volume_db = -14
		add_child(voice)
		alarm_voices.append(voice)
	refresh({})


func refresh(climate: Dictionary) -> void:
	# Called only while the main thread owns the models. Cache all bounded
	# candidates, so camera-only updates during a worker tick read no model data.
	_candidates = {bugs: [], footprints: [], homes: [], rootplates: [], cut_stumps: []}
	var t: float = climate.get("weather_time_s", 0.0)
	set_weather_time(t)
	for k in ForestHabitat.GRID * ForestHabitat.GRID:
		if habitat.insect_carbon(habitat.center(k)) < 1e-7:
			continue
		var point := habitat.center(k)
		if ForestHabitat.insect_activity(habitat.climate_at(point, climate)) < .12:
			continue
		var which: int = habitat.insect_sites[k]
		if which >= 0:
			point = habitat.plants.positions[which]
		var height := .08
		if which >= 0:
			var plant_trait: ForestPlantDefinition = habitat.plants.land.settings.plants[
				habitat.plants.species[which]
			]
			height = (
				.25
				if habitat.plants.fallen[which]
				else minf(2, plant_trait.reference_height_m * habitat.plants.size[which] * .8)
			)
		point.y += height
		_candidates[bugs].append(
			[
				Transform3D(Basis.IDENTITY, point),
				Color.WHITE,
				Color(float(k), .45 if height > .1 else .12, 0, 0)
			]
		)
	var geometry_cache := {}
	for track in habitat.tracks:
		var point: Vector3 = track.position
		if habitat.water.depth[habitat.water.index_at(point.x, point.z)] > .02:
			continue
		var fade := clampf(1 - (habitat.elapsed_s - track.born_s) / track.life_s, 0, 1)
		var key := Vector4(point.x, point.z, track.yaw, track.size)
		var poses: Array = _track_geometry_cache.get(key, [])
		if poses.is_empty():
			poses = _track_poses(point, track.yaw, track.size)
		geometry_cache[key] = poses
		for pose in poses:
			_candidates[footprints].append([pose, Color(1, 1, 1, smoothstep(0, .8, fade)), Color()])
	_track_geometry_cache = geometry_cache
	for id in habitat.animals.species.size():
		var d: ForestAnimalDefinition = habitat.animals.definitions[habitat.animals.species[id]]
		if not habitat.animals.alive[id] or d.flight_height_m > 0:
			continue
		if habitat.animals._has_lodge(id):
			continue  # One shared lodge mesh replaces the individual burrow markers.
		var point := habitat.animals.home_positions[id]
		if not habitat.animals._dry(point, d):
			continue
		var burrow := d.shelter_form == "burrow"
		var radius := d.shelter_radius_m
		point.y = _surface_height(point)
		var normal := (
			Vector3(
				(
					_surface_height(point - Vector3(.3, 0, 0))
					- _surface_height(point + Vector3(.3, 0, 0))
				),
				.6,
				(
					_surface_height(point - Vector3(0, 0, .3))
					- _surface_height(point + Vector3(0, 0, .3))
				)
			)
			. normalized()
		)
		var angle := fposmod(point.x * 1.71 + point.z * 2.39, TAU)
		var basis := Basis(Quaternion(Vector3.UP, normal)) * Basis(Vector3.UP, angle)
		_candidates[homes].append(
			[
				Transform3D(basis.scaled(Vector3.ONE * radius), point + Vector3.UP * .015),
				Color.WHITE,
				Color(1 if burrow else 0, 0, 0, 0)
			]
		)
	for id in habitat.plants.species.size():
		if not habitat.plants.fallen[id] or habitat.plants.dead_c[id] <= .01:
			continue
		var radius := clampf(habitat.plants.size[id] * .65, .25, 1.8)
		if habitat.plants.cut_stems.has(id):
			var p := habitat.plants.positions[id] + Vector3.UP * (.10 + .205 * radius)
			_candidates[cut_stumps].append([Transform3D(Basis.from_scale(Vector3.ONE * radius), p), Color.WHITE, Color()])
			continue
		var position := habitat.plants.positions[id] + Vector3.UP * radius * .7
		var basis := Basis(Vector3.RIGHT, PI / 2).scaled(Vector3(radius, 1, radius))
		_candidates[rootplates].append([Transform3D(basis, position), Color.WHITE, Color()])
	_display_dirty = true
	advance_display()
	_sounds(climate)


func _surface_height(point: Vector3) -> float:
	if terrain != null:
		return terrain.data.get_surface_height(point)
	return habitat.plants.land.height_at(point.x, point.z)


func _track_poses(point: Vector3, yaw: float, size: float) -> Array:
	var result := []
	for side in [-1, 1]:
		var p := point + Vector3(side * size * .3, 0, 0).rotated(Vector3.UP, yaw)
		p.y = _surface_height(p) + .025
		var normal := (
			Vector3(
				_surface_height(p - Vector3(.2, 0, 0)) - _surface_height(p + Vector3(.2, 0, 0)),
				.4,
				_surface_height(p - Vector3(0, 0, .2)) - _surface_height(p + Vector3(0, 0, .2))
			)
			. normalized()
		)
		var forward := Vector3(sin(yaw), 0, cos(yaw))
		var right := normal.cross(forward).normalized()
		forward = right.cross(normal)
		result.append(Transform3D(Basis(right * size * .22, normal, forward * size * .34), p))
	return result


func advance_display() -> void:
	# Safe with the worker running: only submitted geometry and camera transforms.
	last_visibility_updates = 0
	if observer == null or _candidates.is_empty():
		return
	var camera_position := observer.global_position
	var distances := PackedFloat64Array(
		[
			insect_view_distance_m,
			footprint_view_distance_m,
			home_view_distance_m,
			rootplate_view_distance_m,
			rootplate_view_distance_m
		]
	)
	if (
		not _display_dirty
		and camera_position == _last_camera_position
		and global_transform == _last_parent_transform
		and distances == _last_distances
	):
		return
	_last_camera_position = camera_position
	_last_parent_transform = global_transform
	_last_distances = distances.duplicate()
	_display_dirty = false
	last_submitted_instances = 0
	bugs.material_override.set_shader_parameter("view_distance_m", insect_view_distance_m)
	var nodes := [bugs, footprints, homes, rootplates, cut_stumps]
	for index in nodes.size():
		var node: MultiMeshInstance3D = nodes[index]
		var count := 0
		var limit_squared: float = maxf(0, distances[index]) ** 2
		var batch_transform := node.global_transform
		for record in _candidates[node]:
			var pose: Transform3D = record[0]
			if (
				distances[index] <= 0
				or (
					(batch_transform * pose.origin).distance_squared_to(camera_position)
					> limit_squared
				)
			):
				continue
			if count >= node.multimesh.instance_count:
				break
			node.multimesh.set_instance_transform(count, pose)
			node.multimesh.set_instance_color(count, record[1])
			if node == bugs or node == homes:
				node.multimesh.set_instance_custom_data(count, record[2])
			count += 1
		node.multimesh.visible_instance_count = count
		last_submitted_instances += count
	last_visibility_updates = 1


func set_weather_time(t: float) -> void:
	if bugs.material_override is ShaderMaterial:
		bugs.material_override.set_shader_parameter("weather_time", t)


func _sounds(climate: Dictionary) -> void:
	var a := habitat.animals
	var old := last_seen_positions.size()
	last_seen_positions.resize(a.positions.size())
	var elapsed: float = climate.get("weather_time_s", 0.0)
	var ready := not paused and elapsed - last_sound_s > 3 and not sound.playing
	for id in a.species.size():
		var moved := id < old and a.positions[id].distance_squared_to(last_seen_positions[id]) > .04
		last_seen_positions[id] = a.positions[id]
		if not ready or not a.alive[id] or a.positions[id].distance_to(observer.position) > 35:
			continue
		var local := habitat.climate_at(a.positions[id], climate)
		var bird: bool = a.definitions[a.species[id]].flight_height_m > 0
		var singing: bool = (
			bird
			and a.actions[id] not in ["sleep", "flee", "eat", "seek_cover", "shelter"]
			and climate.get("hour", 12.0) > 4
			and climate.get("hour", 12.0) < 20
			and local.get("rain_fraction", 0.0) < .15
			and local.get("wind_m_s", 0.0) < 10
		)
		if not singing and not moved:
			continue
		sound.position = a.positions[id] + Vector3.UP * (1.8 if singing else .1)
		if singing:
			chirp = phrases[phrase_index % phrases.size()]
			phrase_index += 1
		sound.volume_db = -15 if singing else -29
		sound.pitch_scale = (1.0 + .037 * sin(id * 8.1)) if singing else 1.27
		sound.stream = chirp if singing else rustle
		sound.play()
		last_sound_s = elapsed
		ready = false


func reset_alarm_audio(serial := 0) -> void:
	alarm_audio_serial = serial
	for voice in alarm_voices:
		voice.stop()


func play_alarm_frame(frame: Dictionary, display_s: float, freeze: bool) -> void:
	# Detached frame only: valid during busy-worker frames and on pause.
	for voice in alarm_voices:
		voice.stream_paused = freeze
	if freeze:
		return
	var due := []
	for call in frame.get("alarms", []):
		if call.serial > alarm_audio_serial and call.time_s <= display_s + 1e-8:
			due.append(call)
	# Consume each event even if inaudible/full; never replay stale calls later.
	for call in due:
		alarm_audio_serial = maxi(alarm_audio_serial, call.serial)
	due.sort_custom(
		func(a, b):
			return (
				a.position.distance_squared_to(observer.global_position)
				< b.position.distance_squared_to(observer.global_position)
			)
	)
	for call in due:
		if call.position.distance_to(observer.global_position) > call.radius_m:
			continue
		for voice in alarm_voices:
			if not voice.playing:
				voice.position = call.position + Vector3.UP * 1.8
				voice.max_distance = call.radius_m
				voice.play()
				alarm_play_count += 1
				break


static func _alarm_tone() -> AudioStreamWAV:
	var clip := AudioStreamWAV.new()
	clip.mix_rate = 22050
	clip.format = AudioStreamWAV.FORMAT_16_BITS
	var data := PackedByteArray()
	var samples := int(.36 * clip.mix_rate)
	data.resize(samples * 2)
	for i in samples:
		var t := float(i) / clip.mix_rate
		var burst := fmod(t, .12)
		var window := sin(PI * minf(1, burst / .085)) if burst < .085 else 0.0
		var carrier := sin(TAU * (2400 * t + 28 * sin(TAU * 34 * t)))
		var value := .28 * window * window * carrier
		data.encode_s16(i * 2, int(value * 32767))
	clip.data = data
	return clip


static func _phrase(notes: Array) -> AudioStreamWAV:
	var clip := AudioStreamWAV.new()
	clip.mix_rate = 24000
	clip.format = AudioStreamWAV.FORMAT_16_BITS
	var data := PackedByteArray()
	data.resize(2 * clip.mix_rate)
	for note in notes:
		var phase := 0.0
		var count := int(note[1] * clip.mix_rate)
		for i in count:
			var u := float(i) / count
			var t := float(i) / clip.mix_rate
			var frequency := lerpf(note[2], note[3], u) + float(note[4]) * sin(PI * u)
			phase += TAU * (frequency + 42 * sin(TAU * 32 * t) * u) / clip.mix_rate
			var envelope := smoothstep(0, .09, u) * (1 - smoothstep(.43, 1, u))
			var voice := sin(phase) + .14 * sin(phase * 2) + .04 * sin(phase * 3)
			data.encode_s16(2 * (int(note[0] * clip.mix_rate) + i), int(6550 * voice * envelope))
	clip.data = data
	return clip
