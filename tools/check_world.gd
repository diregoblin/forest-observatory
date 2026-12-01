extends RefCounted


static func run(world) -> void:
	# Exercise the actual composed models, not a second toy save implementation.
	world.paused = true
	var original: Dictionary = world._world_snapshot()
	# A placed acoustic stimulus is part of a reproducible world, not a phantom
	# water source. Project onto a dry bank and use the real cursor ray handler.
	var site := Vector3(73, 0, 138)
	site.y = world.camera.ground_at(site)
	world.camera.position = site + Vector3(0, 9, 7)
	world.camera.look_at(site)
	world.painterly_style.pixel_renderer._sync_camera()
	var pixel: Vector2 = world.painterly_style.pixel_renderer.screen_position(site)
	world._toggle_beaver_speaker(pixel)
	var live_face: Vector2i = world.water.speaker_face
	assert(live_face != ForestWatershed.NO_SPEAKER and world.speaker_marker.visible)
	assert(
		(
			Vector2(site.x, site.z).distance_to(
				world.water.beaver_face_position(live_face.x, live_face.y)
			)
			< 4
		)
	)
	var placed: Dictionary = world._world_snapshot()
	assert(placed.models.water == original.models.water)
	world._toggle_beaver_speaker(pixel)
	assert(
		world.water.speaker_face == ForestWatershed.NO_SPEAKER and not world.speaker_marker.visible
	)
	assert(world._restore_world(placed) and world.speaker_marker.visible)
	assert(
		(
			world.water.speaker_face == live_face
			and world._world_snapshot().models.water == original.models.water
		)
	)
	placed.scene.beaver_speaker = Vector2i(-1, 0)
	assert(not world._restore_world(placed) and world.water.speaker_face == live_face)
	assert(world._restore_world(original) and not world.speaker_marker.visible)
	placed.clear()
	var budget: PackedFloat64Array = world._ecosystem_budget()
	var path := "res://artifacts/world-roundtrip.bin"
	assert(ForestSnapshotFile.write(path, original) == OK)
	var saved := ForestSnapshotFile.read(path)
	assert(saved == original, "binary checkpoint preserves packed float64 state")
	world._advance_world(world.settings.ecology_step_s)
	var expected: Dictionary = world._world_snapshot().models
	assert(world._restore_world(saved))
	world._advance_world(world.settings.ecology_step_s)
	assert(world._world_snapshot().models == expected, "whole-world save continues exactly")
	var errors := PackedFloat64Array()
	for e in 3:
		errors.append(world._ecosystem_budget()[e] - budget[e])
		assert(absf(errors[e]) < 1e-5, "whole-world finite CNP budget")
	var before: Dictionary = world._world_snapshot()
	var old_landscape: Dictionary = before.duplicate(true)
	old_landscape.configuration.erase("landscape_revision")
	assert(not world._restore_world(old_landscape) and world._world_snapshot() == before)
	var changed_source: Dictionary = before.duplicate(true)
	changed_source.models.water.source_weights[0] += 1
	assert(not world._restore_world(changed_source) and world._world_snapshot() == before)
	changed_source = before.duplicate(true)
	changed_source.models.water.options.source_m3_s += 1
	assert(not world._restore_world(changed_source) and world._world_snapshot() == before)
	var corrupt: Dictionary = before.duplicate(true)
	corrupt.models.animals.version = -1
	assert(not world._restore_world(corrupt))
	var after: Dictionary = world._world_snapshot()
	if after != before:
		for key in before.models:
			if before.models[key] != after.models[key]:
				for field in before.models[key]:
					if before.models[key][field] != after.models[key][field]:
						print("ROLLBACK_DIFFERENCE ", key, ".", field)
	assert(after == before, "late restore rejection rolls all models back")
	corrupt = before.duplicate(true)
	corrupt.models.animals.life_records[0].rested_s = INF
	assert(
		not world._restore_world(corrupt) and world._world_snapshot() == before,
		"Corrupt personal records must roll the whole world back"
	)
	for selection in [
		{"id": 0}, {"kind": &"plant", "id": "oops"}, {"kind": &"animal", "id": 999999}
	]:
		corrupt = before.duplicate(true)
		corrupt.scene.selection = selection
		assert(not world._restore_world(corrupt) and world._world_snapshot() == before)
	corrupt = before.duplicate(true)
	corrupt.models.weather.snow_water_m = 1
	assert(not world._restore_world(corrupt) and world._world_snapshot() == before)
	corrupt = before.duplicate(true)
	corrupt.models.habitat.traffic[0] = -1.0
	assert(not world._restore_world(corrupt) and world._world_snapshot() == before)
	corrupt = before.duplicate(true)
	corrupt.models.habitat.detritivore_c[0] = -1
	assert(not world._restore_world(corrupt) and world._world_snapshot() == before)
	corrupt = before.duplicate(true)
	corrupt.models.animals.home_positions[0].x = NAN
	assert(not world._restore_world(corrupt) and world._world_snapshot() == before)
	corrupt = before.duplicate(true)
	corrupt.models.clock.ticks += 1
	assert(not world._restore_world(corrupt) and world._world_snapshot() == before)
	corrupt = before.duplicate(true)
	corrupt.models.soil.patches[0].ox += 4
	assert(not world._restore_world(corrupt) and world._world_snapshot() == before)
	corrupt = before.duplicate(true)
	corrupt.scene.camera_position = Vector3(NAN, 0, 0)
	assert(not world._restore_world(corrupt) and world._world_snapshot() == before)
	corrupt = before.duplicate(true)
	corrupt.scene.alarm_audio_serial = before.models.animals.alarm_serial + 1
	assert(not world._restore_world(corrupt) and world._world_snapshot() == before)
	# Real composed v8 upgrade: old traffic and every existing model field survive.
	var v8 := before.duplicate(true)
	v8.models.animals.version = 8
	for field in ["heard_alarm_until_s", "next_alarm_call_s", "alarm_serial", "alarm_events"]:
		v8.models.animals.erase(field)
	for traits in v8.models.animals.configuration.definitions:
		for field in ForestAnimals.NEW_BEHAVIOR_TRAITS:
			traits.erase(field)
	v8.scene.erase("alarm_audio_serial")
	for frame in v8.scene.presentation.get("frames", []):
		frame.erase("alarms")
	assert(world._restore_world(v8))
	assert(
		world.animals.alarm_serial == 0 and world.habitat.traffic == before.models.habitat.traffic
	)
	assert(world._restore_world(before))
	# Act on a committed world, then compare both native momentum/reserves and the
	# facade ledger through an actual restore. A manual obstacle must coexist.
	var prefix: Dictionary = world._world_snapshot()
	var face := {"axis": 1, "cell": world.water.index_at(230.0, 180.0)}
	assert(world.water.place_beaver_branch(face))
	world._toggle_dam()
	var built: Dictionary = world._world_snapshot()
	assert(built.scene.beaver_sticks.size() > prefix.scene.beaver_sticks.size())
	world._advance_world(world.settings.ecology_step_s)
	var next_built: Dictionary = world._world_snapshot()
	assert(world._restore_world(prefix) and world._restore_world(built))
	assert(world.water.beaver_sticks() == built.scene.beaver_sticks)
	assert(world.water.crest_z == built.models.water.crest_z)
	world._advance_world(world.settings.ecology_step_s)
	var resumed_built: Dictionary = world._world_snapshot()
	assert(resumed_built.models == next_built.models)
	assert(resumed_built.scene.beaver_sticks == next_built.scene.beaver_sticks)
	var bad_sticks: Dictionary = built.duplicate(true)
	bad_sticks.scene.beaver_sticks.pop_back()
	assert(not world._restore_world(bad_sticks) and world._world_snapshot() == resumed_built)
	bad_sticks = built.duplicate(true)
	bad_sticks.scene.beaver_sticks.append(Vector2i(10, -1))
	assert(not world._restore_world(bad_sticks) and world._world_snapshot() == resumed_built)
	assert(world._restore_world(prefix))
	# Full production sequence, including animal returns after fungal advances.
	for tick in 32:
		world._advance_world(world.settings.ecology_step_s)
	for e in 3:
		errors[e] = world._ecosystem_budget()[e] - budget[e]
		assert(absf(errors[e]) < 1e-4, "multi-day composed ecosystem budget")
	assert(
		world.habitat.traffic.count(0) < world.habitat.traffic.size(),
		"Production animal paths create real traffic"
	)
	var legacy: Dictionary = world._world_snapshot()
	legacy.models.animals.version = 1
	assert(not world._restore_world(legacy), "Old behavior versions are deliberately incompatible")
	world.soil.deposit_elements(world.trees.positions[0], 0, .01, 0, false)
	assert(world._ecosystem_budget()[1] - budget[1] > .009, "budget detects injected nitrogen")
	assert(world._restore_world(original))
	var report := {
		"passed": true,
		"models": world._world_models().keys(),
		"cnp_error_kg": Array(errors),
		"coupled_ticks_for_budget": 33,
		"injected_nitrogen_detected": true,
		"binary_roundtrip": true,
		"beaver_sticks_and_manual_barrier_exact_continuation": true,
		"speaker_cursor_placement_roundtrip": true,
		"exact_continuation": true,
		"atomic_late_rejection": true,
		"personal_record_rejection_atomic": true,
		"older_behavior_version_rejected": true,
		"old_landscape_rejected_atomically": true,
		"changed_sources_rejected_atomically": true,
		"invalid_scene_rejected": true,
		"invalid_selection_rejected": true,
		"inconsistent_clocks_rejected": true,
		"moved_soil_patch_rejected": true,
		"weather_habitat_home_rejection_atomic": true,
		"version8_upgrade_and_alarm_cursor_validation": true
	}
	var file := FileAccess.open("res://artifacts/world-check.json", FileAccess.WRITE)
	file.store_string(JSON.stringify(report, "  "))
	print("WORLD_CHECK ", JSON.stringify(report))
