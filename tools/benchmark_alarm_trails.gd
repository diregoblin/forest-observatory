extends SceneTree

var report := {"passed": false, "scenarios": []}


func _initialize() -> void:
	_run.call_deferred()


func profile(w, enabled: bool, traits: Array) -> void:
	for s in w.animals.definitions.size():
		var d = w.animals.definitions[s]
		for key in traits[s]:
			d.set(key, traits[s][key] if enabled else 0.0)


func dispose(w) -> void:
	w.trees.habitat = null
	w.trees.mycorrhiza = null
	w.habitat.plants = null
	w.habitat.animals = null
	_adopt(w)
	w.free()


func _adopt(node: Node) -> void:
	if node.get_script() == null:
		return
	for property in node.get_script().get_script_property_list():
		var value = node.get(property.name)
		if value is Node and value != node and is_instance_valid(value):
			if value.get_parent() == null:
				node.add_child(value)
			if value.get_parent() == node:
				_adopt(value)


func run_case(stress: bool) -> void:
	var w = load("res://scripts/forest.gd").new()
	w.trees.mycorrhiza = w.fungi
	w.trees.habitat = w.habitat
	w.animals.habitat = w.habitat
	w.animals.establish_homes()
	w.groundcover.bind_plants(w.trees)
	var traits := []
	for s in w.animals.definitions.size():
		w.animals.definitions[s] = w.animals.definitions[s].duplicate(true)
		var values := {}
		for key in ["alarm_call_radius_m", "alarm_hearing_m", "trail_preference", "offtrail_drag"]:
			values[key] = w.animals.definitions[s].get(key)
		traits.append(values)
	if stress:
		for id in w.animals.species.size():
			var d = w.animals.definitions[w.animals.species[id]]
			if d.trophic_role != &"predator" and d.alarm_call_radius_m == 0:
				continue
			var p := Vector3(318 if d.trophic_role == &"predator" else 300, 0, 320)
			p.y = w.land.height_at(p.x, p.z)
			w.animals.positions[id] = p
			w.animals.previous_positions[id] = p
			w.animals.path_history[id] = {
				"points": PackedVector3Array([p]), "times": PackedFloat64Array([0])
			}
	var states := {}
	for enabled in [true, false]:
		profile(w, enabled, traits)
		states[enabled] = ForestWorldState.capture(w._world_models(), {}, {})
	var samples := []
	for pair in 15:
		var sample := {}
		for enabled in [true, false] if pair % 2 else [false, true]:
			profile(w, enabled, traits)
			assert(ForestWorldState.restore(w._world_models(), {}, states[enabled]))
			var budget: PackedFloat64Array = w._ecosystem_budget()
			w.ecology_clock.request(w.settings.ecology_step_s)
			assert(w.ecology_clock.step())
			var climate: Dictionary = w.ecology_clock.sample()
			var begin := Time.get_ticks_usec()
			w._coupled_tick(climate)
			sample["on_us" if enabled else "off_us"] = Time.get_ticks_usec() - begin
			sample["on_animals_us" if enabled else "off_animals_us"] = w.tick_profile_usec.animals
			if enabled:
				sample.calls = w.animals.alarm_events.size()
			var after: PackedFloat64Array = w._ecosystem_budget()
			for e in 3:
				assert(absf(after[e] - budget[e]) < 1e-5)
		if pair >= 3:
			samples.append(sample)
	report.scenarios.append(
		{
			"name": "12_local_emitters" if stress else "default_seed",
			"paired_samples": samples,
			"animals": w.animals.species.size(),
			"plants": w.trees.species.size()
		}
	)
	dispose(w)


func _run() -> void:
	run_case(false)
	run_case(true)
	report.passed = true
	report.boundary = (
		"12 alternating pairs after 3 warmups per case; same starting whole-world state per profile. "
		+ "Feature-on/off changes behavior and resulting work. CPU coupled-tick cost; "
		+ "no rendering/FPS or matched-trajectory additive-cost claim."
	)
	FileAccess.open("res://artifacts/alarm-trails-benchmark.json", FileAccess.WRITE).store_string(
		JSON.stringify(report, "  ")
	)
	print("ALARM_TRAILS_BENCHMARK passed")
	quit()
