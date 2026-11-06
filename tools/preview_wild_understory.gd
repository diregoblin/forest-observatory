extends "res://tools/preview_weather_life.gd"


func _initialize() -> void:
	output = "res://artifacts/wild-understory"
	create_timer(150).timeout.connect(func(): quit(1))
	_run.call_deferred()


func frame_at(point: Vector3, forward: Vector3) -> void:
	point.y = scene.terrain.data.get_surface_height(point)
	scene.camera.position = point + Vector3.UP * 1.65
	scene.camera.look_at(point + forward * 12 + Vector3.UP * 1.3)
	for i in 60:
		scene.turf_cards._process(0)
	scene.painterly_style._process(0)
	await RenderingServer.frame_post_draw


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(output)
	scene = load("res://scripts/forest.gd").new()
	scene.paused = true
	scene.use_model_worker = false
	root.add_child(scene)
	scene._finish_model_work(true)
	scene.use_model_worker = false
	scene.set_process(false)
	scene.camera.set_process(false)
	scene.capture_dir = ""
	scene.hud.visible = false
	Engine.max_fps = 30
	scene.terrain.advance_ecology_display(1)
	var frozen := models()
	var point := Vector3.ZERO
	var forest := Vector3.ZERO
	var best := -INF
	var forest_best := -INF
	for k in 32 * 32:
		var p := Vector3((k % 32 + .5) * 16, 0, (k / 32 + .5) * 16)
		var site: Vector4 = scene.land.habitat_at(p.x, p.z)
		if p.x < 32 or p.z < 32 or p.x > 480 or p.z > 480:
			continue
		if scene.water.depth[scene.water.index_at(p.x, p.z)] > .001:
			continue
		var score: float = (site.y + site.z) * scene.groundcover.structure[k * 4]
		if score > best:
			best = score
			point = p
		var density := 0.0
		for plant_id in scene.animals._nearby(p, 9.0):
			var plant: ForestPlantDefinition = scene.settings.plants[scene.trees.species[plant_id]]
			if plant.growth_form in [&"shrub", &"dwarf_shrub", &"herb"]:
				density += minf(2.0, plant.reference_height_m) * plant.crown_radius_m
		var fs: float = site.x * scene.land.understory_patch(p.x, p.z) * density
		if fs > forest_best:
			forest_best = fs
			forest = p
	assert(best > 1.1)
	await frame_at(point, Vector3(1, 0, 0))
	scene.turf_cards.set_blade_mode(false)
	scene.turf_cards._process(0)
	var cards_image := await photo("01-meadow-cards")
	scene.turf_cards.set_blade_mode(true)
	scene.turf_cards._process(0)
	var blades_image := await photo("02-meadow-blades")
	assert(difference(cards_image, blades_image) > .001)
	var timing := []
	for mode in [false, true, true, false]:
		scene.turf_cards.set_blade_mode(mode)
		scene.turf_cards._process(0)
		for frame in 5:
			await RenderingServer.frame_post_draw
		var gpu := 0.0
		for frame in 12:
			await RenderingServer.frame_post_draw
			gpu += scene.painterly_style.pixel_renderer.frame_times().gpu_ms
		timing.append({"blades": mode, "gpu_ms": gpu / 12})
	scene.turf_cards.set_blade_mode(true)
	await frame_at(point + Vector3(5, 0, 2), Vector3(-.5, 0, .8))
	await photo("03-inside-meadow")
	await frame_at(forest, Vector3(0, 0, -1))
	await photo("04-understory-eye")
	forest.y = scene.terrain.data.get_surface_height(forest)
	scene.camera.position = forest + Vector3(6, 8, 7)
	scene.camera.look_at(Vector3(forest.x, scene.land.height_at(forest.x, forest.z), forest.z))
	await photo("04-understory-context")
	var home_counts := {}
	for id in scene.animals.species.size():
		var d: ForestAnimalDefinition = scene.animals.definitions[scene.animals.species[id]]
		if d.flight_height_m > 0 or home_counts.has(d.shelter_form):
			continue
		var p: Vector3 = scene.animals.home_positions[id]
		p.y = scene.terrain.data.get_surface_height(p)
		var angle := fposmod(p.x * 1.71 + p.z * 2.39, TAU)
		var toward := Vector3(sin(angle), 0, cos(angle))
		scene.camera.position = (
			p
			+ toward * (d.shelter_radius_m * 2.0 + .3)
			+ Vector3.UP * (.5 if d.shelter_form == "burrow" else 1.4)
		)
		scene.camera.look_at(p + Vector3.UP * .25)
		scene.habitat_view.refresh(scene._display_climate())
		await photo("05-home-" + d.shelter_form)
		if d.shelter_form == "burrow":
			var right := Vector3(toward.z, 0, -toward.x)
			scene.camera.position = p + toward * 1.1 + right * .9 + Vector3.UP * .65
			scene.camera.look_at(p + Vector3.UP * .16)
			await photo("06-burrow-side")
		home_counts[d.shelter_form] = true
	assert(home_counts.size() == 2)
	assert(models() == frozen, "Rendering must not mutate models")
	# Restoring a world also refreshes the derived fine home-clearance map.
	var saved: Dictionary = scene._world_snapshot()
	var clearance: PackedByteArray = scene.terrain.shelter_clearance.get_image().get_data()
	scene.animals.home_positions[0] += Vector3(12, 0, 0)
	scene.terrain.refresh_traffic(scene.habitat)
	assert(scene.terrain.shelter_clearance.get_image().get_data() != clearance)
	assert(scene._restore_world(saved))
	assert(scene.terrain.shelter_clearance.get_image().get_data() == clearance)
	assert(models() == frozen)
	# Model-free camera submissions while a worker could own the live arrays.
	var plant_pointer = scene.vegetation.trees
	var habitat_pointer = scene.habitat_view.habitat
	scene.vegetation.trees = null
	scene.habitat_view.habitat = null
	scene.camera.position += Vector3(1, 0, 0)
	scene.habitat_view.advance_display()
	scene.turf_cards._process(0)
	scene.vegetation.trees = plant_pointer
	scene.habitat_view.habitat = habitat_pointer
	assert(models() == frozen)
	var report := {
		"passed": true,
		"meadow": point,
		"forest": forest,
		"grass_height_score": best,
		"grass_abba": timing,
		"models_unchanged": true,
		"renderer": RenderingServer.get_current_rendering_method(),
		"model_free_camera_submission": true,
		"home_clearance_restores_exactly": true
	}
	FileAccess.open(output.path_join("report.json"), FileAccess.WRITE).store_string(
		JSON.stringify(report, "  ")
	)
	print("WILD_RENDER ", JSON.stringify(report))
	scene.free()
	quit()
