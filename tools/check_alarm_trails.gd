extends SceneTree

const CONFIG = preload("res://data/forest.tres")
var report := {"passed": false, "alarms": {}, "trails": {}}


func _initialize() -> void:
	_run.call_deferred()


func point(land, x: float, z: float) -> Vector3:
	return Vector3(x, land.height_at(x, z), z)


func fixture(mode: String) -> Dictionary:
	var s: ForestSettings = CONFIG.duplicate(true)
	s.tree_attempts = 0
	s.grass_attempts = 0
	s.water_resolution = 128 if mode == "trails" else 16
	s.headwater_length = s.extent
	s.headwater_width = s.extent
	s.headwater_m3_s = 0
	s.spring_enabled = false
	var plant: ForestPlantDefinition = load("res://data/plants/rowan.tres").duplicate(true)
	plant.minimum_channel_distance = 0
	s.plants = [plant]
	var land := ForestLandscape.new(s)
	var water := ForestWatershed.new(land)
	water.depth.fill(0)
	water.soil.fill(.65)
	var soil := ForestSoil.new(water)
	var plants := ForestTrees.new(land, soil)
	# Familiar cover and food at both listening sites.
	for xy in [Vector2(280, 320), Vector2(120, 120), Vector2(300, 320)]:
		plants._append(0, point(land, xy.x, xy.y), 1, 25)
	plants._initial_count = plants.species.size()
	var totals := plants._totals()
	plants.initial_c = totals[0]
	plants.initial_n = totals[1]
	plants.initial_p = totals[2]
	var defs: Array = []
	for path in ["thrush", "fox", "hare"]:
		var d = load("res://data/animals/" + path + ".tres").duplicate(true)
		d.initial_count = 0
		d.sleep_duration_h = 0
		d.reproduction_enabled = false
		defs.append(d)
	var a = ForestAnimals.new(land, plants, water, soil, defs)
	for i in defs.size():
		defs[i].initial_count = [1, 1, 2][i]
	a._append_animal(0, point(land, 300, 320))
	a._append_animal(1, point(land, 318, 320))
	a._append_animal(2, point(land, 280, 320))
	a._append_animal(2, point(land, 120, 120))
	a.initial_cnp = a.element_totals()
	var h := ForestHabitat.new(plants, water, soil, a)
	a.habitat = h
	plants.habitat = h
	a.establish_homes()
	if mode == "muted":
		for d in defs:
			d.alarm_hearing_m = 0
	if mode == "no_observer":
		defs[0].alarm_call_radius_m = 0
	if mode == "no_predator":
		a.positions[1] = point(land, 480, 480)
	return {
		"settings": s,
		"land": land,
		"water": water,
		"soil": soil,
		"trees": plants,
		"animals": a,
		"habitat": h
	}


func budget(w: Dictionary) -> PackedFloat64Array:
	var sum := PackedFloat64Array([0, 0, 0])
	for id in w.animals.species.size():
		sum[0] += w.animals.biomass_c[id] + w.animals.gestation_c[id]
		sum[1] += w.animals.biomass_n[id] + w.animals.gestation_n[id]
		sum[2] += w.animals.biomass_p[id] + w.animals.gestation_p[id]
	for m in [w.trees, w.soil, w.habitat]:
		var v: Dictionary = m.metrics()
		sum[0] += v.carbon_kg
		sum[1] += v.nitrogen_kg
		sum[2] += v.phosphorus_kg
	sum[0] += w.animals.respired_c_kg
	return sum


func dispose(w: Dictionary) -> void:
	w.trees.habitat = null
	w.habitat.plants = null
	w.habitat.animals = null


func registry(w: Dictionary) -> Dictionary:
	return {
		"water": w.water.native,
		"soil": w.soil,
		"trees": w.trees,
		"animals": w.animals,
		"habitat": w.habitat
	}


func check_alarms() -> bool:
	for mode in ["active", "muted", "no_observer", "no_predator"]:
		var w := fixture(mode)
		var a: ForestAnimals = w.animals
		assert(a._nearest_threat(2) == -1)
		var initial := budget(w)
		a.step(900)
		var after := budget(w)
		for e in 3:
			assert(absf(after[e] - initial[e]) < 1e-5)
		var result := {
			"calls": a.alarm_events.size(),
			"heard": a.heard_alarm_until_s[2],
			"action": a.actions[2],
			"food_c": a.life_records[2].consumed_c_kg
		}
		if mode == "active":
			assert(result.calls == 1 and result.heard > a.elapsed_s)
			assert(a.heard_alarm_until_s[3] == 0 and a.alarm_remaining[2] == 0)
			assert(result.action in ["seek_cover", "shelter"])
			var state := a.snapshot()
			for field in ["heard_alarm_until_s", "next_alarm_call_s", "alarm_events"]:
				var bad := state.duplicate(true)
				if field == "alarm_events":
					bad.alarm_events[0].emitter = 99999
				else:
					bad[field][0] = NAN
				assert(not a.restore(bad) and a.snapshot() == state)
			var bad_old := state.duplicate(true)
			bad_old.version = 8
			bad_old.configuration = 12
			assert(not a.restore(bad_old) and a.snapshot() == state)
			# Actual whole-owner continuation, including a pending heard alarm.
			var copy := fixture(mode)
			var captured := ForestWorldState.capture(registry(w), {}, {})
			for key in registry(w):
				var owner = registry(w)[key]
				if not owner.restore(owner.snapshot()):
					push_error("Alarm fixture self-restore rejected: " + key)
					return false
			assert(ForestWorldState.restore(registry(copy), {}, captured))
			for tick in 3:
				a.step(900)
				copy.animals.step(900)
				assert(
					(
						ForestWorldState.capture(registry(w), {}, {}).models
						== ForestWorldState.capture(registry(copy), {}, {}).models
					)
				)
			dispose(copy)
			# Version-8 migration must preserve old state, reject old config drift.
			var legacy := state.duplicate(true)
			legacy.version = 8
			for key in ["heard_alarm_until_s", "next_alarm_call_s", "alarm_serial", "alarm_events"]:
				legacy.erase(key)
			for traits in legacy.configuration.definitions:
				for key in ForestAnimals.NEW_BEHAVIOR_TRAITS:
					traits.erase(key)
			assert(a.restore(legacy))
			assert(a.alarm_serial == 0 and a.heard_alarm_until_s[2] == 0)
			assert(a.positions == state.positions and a.rng.state == state.rng_state)
			var invalid_legacy := legacy.duplicate(true)
			invalid_legacy.configuration.seed += 1
			var clean := a.snapshot()
			assert(not a.restore(invalid_legacy) and a.snapshot() == clean)
			assert(a.restore(state))
			# Once the source disappears, the original listener resumes feeding.
			a.positions[1] = point(w.land, 480, 480)
			for tick in 8:
				a.step(900)
			assert(a.heard_alarm_until_s[2] < a.elapsed_s and a.alarm_events.is_empty())
			assert(a.life_records[2].consumed_c_kg > result.food_c)
		else:
			assert(a.heard_alarm_until_s[2] == 0 and result.action == "eat")
		report.alarms[mode] = result
		dispose(w)
	var crowded := fixture("active")
	for i in 40:
		crowded.animals._append_animal(0, point(crowded.land, 300, 320))
	crowded.animals.initial_cnp = crowded.animals.element_totals()
	crowded.animals.step(900)
	assert(crowded.animals.alarm_events.size() == ForestAnimals.ALARM_LIMIT)
	report.alarms["bounded_calls"] = crowded.animals.alarm_events.size()
	dispose(crowded)
	var direct := fixture("active")
	direct.animals.positions[1] = point(direct.land, 285, 320)
	direct.animals.step(900)
	assert(direct.animals.actions[2] == "flee")
	dispose(direct)
	var hungry := fixture("active")
	var a: ForestAnimals = hungry.animals
	a.biomass_c[2] = a._minimum_carbon(2) + .1 * (a._maximum_carbon(2) - a._minimum_carbon(2))
	a.step(900)
	assert(a.heard_alarm_until_s[2] > 0 and a.life_records[2].consumed_c_kg > 0)
	dispose(hungry)
	return true


func check_repeated_alarms() -> void:
	var results := {}
	for mode in ["active", "muted"]:
		var w := fixture(mode)
		var a: ForestAnimals = w.animals
		a.definitions[0].movement_m_biological_s = 0
		a.definitions[1].movement_m_biological_s = 0
		var calls := 0
		var cautious := 0
		var initial := budget(w)
		for tick in 288:
			a.step(900)
			calls += a.alarm_events.size()
			if (
				a.actions[2] in ["shelter", "seek_cover"]
				and a.heard_alarm_until_s[2] > a.elapsed_s - 900
			):
				cautious += 1
		assert(a.alive[2] and a.life_records[2].consumed_c_kg > 0 and cautious < 144)
		var after := budget(w)
		for e in 3:
			assert(absf(after[e] - initial[e]) < 1e-5)
		results[mode] = {
			"calls": calls,
			"cautious_steps": cautious,
			"intake_c": a.life_records[2].consumed_c_kg,
			"body_c": a.biomass_c[2]
		}
		dispose(w)
	report.alarms["three_biological_days"] = results


func check_trails() -> void:
	for mode in ["ground", "flight", "swim"]:
		var results := []
		for traffic in [0.0, 1.0]:
			var w := fixture("trails")
			var a: ForestAnimals = w.animals
			var d = a.definitions[2]
			d.trail_preference = 0
			d.max_slope = 100
			if mode == "flight":
				d.flight_height_m = 2
			if mode == "swim":
				d.can_swim = true
				w.water.depth.fill(1)
			w.habitat.traffic.fill(traffic)
			var initial := budget(w)
			var start: Vector3 = a.positions[2]
			var carbon := a.biomass_c[2]
			assert(a._move(2, Vector3.RIGHT, 2))
			var moved := Vector2(a.positions[2].x - start.x, a.positions[2].z - start.z).length()
			var spent: float = carbon - a.biomass_c[2]
			assert(moved <= 2.00001)
			var after := budget(w)
			for e in 3:
				assert(absf(after[e] - initial[e]) < 1e-5)
			results.append({"distance_m": moved, "carbon_per_m": spent / moved})
			dispose(w)
		if mode == "ground":
			assert(results[1].distance_m > results[0].distance_m * 1.2)
			assert(results[1].carbon_per_m < results[0].carbon_per_m * .81)
		else:
			assert(results[0] == results[1])
		report.trails[mode] = results
	var w := fixture("trails")
	var a: ForestAnimals = w.animals
	var start: Vector3 = a.positions[2]
	assert(a._trail_direction(2, Vector3.RIGHT, 2) == Vector3.RIGHT)
	var expected := Vector3.RIGHT.rotated(Vector3.UP, PI / 6)
	var probe: Vector3 = start + expected * w.water.cell_size * 1.5
	w.habitat.traffic[w.water.index_at(probe.x, probe.z)] = 1
	assert(a._trail_direction(2, Vector3.RIGHT, 2).distance_to(expected) < 1e-6)
	assert(a._trail_direction(2, Vector3.RIGHT, .1).distance_to(expected) < 1e-6)
	a.definitions[2].max_slope = 100
	assert(a._move(2, Vector3.RIGHT, .1))
	var moved: Vector3 = a.positions[2] - start
	moved.y = 0
	assert(moved.normalized().distance_to(expected) < .001)
	a.positions[2] = start
	# Existing recovery removes a long-unused route's directional advantage.
	w.habitat._record_traffic(300 * ForestClimate.DAY_S, {"growth": 1.0})
	assert(a._trail_direction(2, Vector3.RIGHT, 2) == Vector3.RIGHT)
	assert(w.habitat.restore(w.habitat.snapshot()))
	# Existing water rejection still applies even to a fully trodden route.
	w.habitat.traffic.fill(1)
	w.water.depth.fill(1)
	a.definitions[2].can_swim = false
	assert(not a._move(2, Vector3.RIGHT, 2) and a.positions[2] == start)
	# Repeated real path samples create the same field that movement consumes.
	w.water.depth.fill(0)
	w.habitat.traffic.fill(0)
	a.path_history[2] = {
		"points": PackedVector3Array([start, start + Vector3.RIGHT * 2]),
		"times": PackedFloat64Array([0, 900])
	}
	for passage in 32:
		a.ticks += 1
		w.habitat._record_traffic(900, {"growth": 1.0})
	assert(w.habitat.trail_strength_at(start + Vector3.RIGHT) > .95)
	report.trails["actual_paths_create_movement_advantage"] = true
	report.trails["bounded_turn_recovery_and_flood_rejection"] = true
	dispose(w)


func check_alarm_audio() -> void:
	var w := fixture("active")
	w.animals.step(900)
	var view = load("res://scripts/animals_view.gd").new()
	view.model = w.animals
	var frame: Dictionary = view.capture_frame()
	assert(view.valid_frame(frame, w.animals.species.size()))
	var frozen: Dictionary = w.animals.snapshot()
	var parent := Node3D.new()
	root.add_child(parent)
	var camera := Camera3D.new()
	parent.add_child(camera)
	camera.position = w.animals.positions[0]
	var sound = load("res://scripts/habitat_view.gd").new()
	parent.add_child(sound)
	sound.configure(w.habitat, camera)
	sound.play_alarm_frame(frame, frame.end_s, true)
	assert(sound.alarm_play_count == 0 and sound.alarm_audio_serial == 0)
	sound.play_alarm_frame(frame, frame.end_s, false)
	assert(sound.alarm_play_count == 1 and sound.alarm_audio_serial == 1)
	sound.play_alarm_frame(frame, frame.end_s, false)
	assert(sound.alarm_play_count == 1)
	sound.reset_alarm_audio(1)
	sound.play_alarm_frame(frame, frame.end_s, false)
	assert(sound.alarm_play_count == 1)
	var future := frame.duplicate(true)
	future.alarms[0].serial = 2
	future.alarms[0].time_s = frame.end_s
	sound.play_alarm_frame(future, frame.end_s - .1, false)
	assert(sound.alarm_audio_serial == 1)
	camera.position += Vector3.ONE * 200
	sound.play_alarm_frame(future, frame.end_s, false)
	assert(sound.alarm_audio_serial == 2 and sound.alarm_play_count == 1)
	assert(w.animals.snapshot() == frozen)
	frame.alarms[0].position.x += 1
	assert(w.animals.snapshot() == frozen, "Frame alarms must be detached")
	var bad := future.duplicate(true)
	bad.alarms[0].radius_m = NAN
	assert(not view.valid_frame(bad, w.animals.species.size()))
	view.free()
	parent.free()
	dispose(w)
	report.alarms["audio_pause_cursor_future_inaudible_detached"] = true


func _run() -> void:
	if not check_alarms():
		quit(1)
		return
	check_repeated_alarms()
	check_trails()
	check_alarm_audio()
	report.passed = true
	FileAccess.open("res://artifacts/alarm-trails-check.json", FileAccess.WRITE).store_string(
		JSON.stringify(report, "  ")
	)
	print("ALARM_TRAILS passed")
	quit()
