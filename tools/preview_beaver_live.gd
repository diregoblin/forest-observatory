extends SceneTree

## Capture a real swim and real first construction, without moving any animal
## or editing water/crests. The final plate is an explicitly marked dry cutaway.
const ANIMAL_DEFINITION := preload("res://scripts/animal_definition.gd")
const OUT := "res://artifacts/beaver-live"
var camera := Camera3D.new()
var water_view := ForestWaterView.new()
var animal_view := ForestAnimalsView.new()
var wood_view := preload("res://scripts/beaver_wood_view.gd").new()
var report := {}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	assert(RenderingServer.get_current_rendering_method() == "forward_plus")
	var adapter := RenderingServer.get_video_adapter_name()
	print("BEAVER_PREVIEW_DEVICE ", adapter)
	if OS.get_environment("FOREST_REQUIRE_SOFTWARE") != "" and "llvmpipe" not in adapter.to_lower():
		push_error("Expected isolated software Vulkan, not a shared hardware device.")
		quit(1)
		return
	root.size = Vector2i(720, 450)
	DirAccess.make_dir_recursive_absolute(OUT)
	set_meta(&"forest_scenario", "floodplain")
	var config := ForestScenarios.settings()
	var land := ForestLandscape.new(config)
	var water := ForestWatershed.new(land)
	var soil := ForestSoil.new(water)
	var trees := ForestTrees.new(land, soil)
	var animals := ForestAnimals.new(land, trees, water, soil)
	var first: int = animals.species_members[-1][0]
	var site := animals.positions[first]
	_setup_reach(land, site)
	root.add_child(water_view)
	water_view.configure(water)
	root.add_child(wood_view)
	root.add_child(animal_view)
	animal_view.display_water_stage = water_view.display_stage_at
	animal_view.configure(animals)
	root.add_child(camera)
	camera.current = true
	camera.near = .025
	camera.far = 42
	camera.fov = 46
	Engine.max_fps = 15
	var wet := false
	var built := false
	var finished_lodge := false
	for tick in range(1, 601):
		water.step(config.ecology_step_s)
		animals.step(config.ecology_step_s * config.year_speed_multiplier)
		water_view.refresh(true)
		wood_view.refresh(water.barriers)
		var colony := animals.lodge_status()
		var loc: Vector2 = colony.position
		var bank := Vector3(loc.x, land.height_at(loc.x, loc.y), loc.y)
		wood_view.refresh_lodge(bank, colony.bundles, colony.required)
		var view := animal_view
		var frame := view.capture_frame()
		view.model = null  # Display and pick cannot peek at future/worker-owned state.
		view.advance_display(frame, 1.0)
		if not report.has("haul_tick") and not animals.carried_wood.is_empty():
			var carrier: int = animals.carried_wood.keys()[0]
			assert(view.cargo_nodes[carrier].visible)
			var nose: Vector3 = view.cargo_nodes[carrier].global_position
			var facing: Basis = view.displayed_transforms[carrier].basis.orthonormalized()
			camera.position = nose + facing * Vector3(1.4, .8, 1.3)
			camera.look_at(nose)
			await _photo("05-carry")
			report["haul_tick"] = tick
		if not wet:
			for id in animals.species.size():
				if animals.definitions[animals.species[id]].species_id != &"castor_fiber":
					continue
				if not animals.is_swimming(id) or view.animation_clips[id] != "swim":
					continue
				var shape := view.selection_shape(id)
				var group: AABB = shape.bounds
				for member in animals.species_members[animals.species[id]]:
					var visible_body := view.display_shape(member)
					if not visible_body.is_empty():
						group = group.merge(visible_body.bounds)
				var focus := group.get_center()
				var facing: Basis = view.displayed_transforms[id].basis.orthonormalized()
				var distance := maxf(2.0, group.size.length() * 1.25)
				camera.position = focus + facing * Vector3(1.2, 1.1, .73).normalized() * distance
				camera.look_at(focus)
				await _photo("01-swimming")
				report["swim_tick"] = tick
				report["swimmer_id"] = id
				wet = true
				break
		if not built and not wood_view.submitted.is_empty():
			var bundle: Transform3D = wood_view.submitted[-1]
			var bundle_count: int = wood_view.submitted.size()
			assert(bundle_count == water.beaver_sticks().size())
			camera.position = (
				bundle.origin + bundle.basis.orthonormalized() * Vector3(2.10, 1.30, 2.8)
			)
			camera.look_at(bundle.origin)
			await _photo("02-first-placement")
			# Some deliveries land below the opaque river shader; show those exactly
			# where the model put them, with unchanged simulation and camera.
			water_view.hide()
			await _photo("03-first-placement-water-hidden")
			water_view.show()
			report["placement_tick"] = tick
			report["committed_bundles"] = bundle_count
			built = true
		if not finished_lodge and colony.bundles == colony.required:
			camera.position = bank + Vector3(3.6, 2.1, 3.3)
			camera.look_at(bank + Vector3.UP * .47)
			await _photo("04-family-lodge")
			finished_lodge = true
			report["lodge_tick"] = tick
			report["lodge"] = colony
		view.model = animals
		if wet and built and finished_lodge:
			break
	report["renderer"] = RenderingServer.get_current_rendering_method()
	report["adapter"] = adapter
	report["passed"] = wet and built and finished_lodge
	FileAccess.open(OUT + "/report.json", FileAccess.WRITE).store_string(
		JSON.stringify(report, "  ")
	)
	print("BEAVER_PREVIEW ", JSON.stringify(report))
	for child in root.get_children():
		child.free()
	quit(0 if report.passed else 1)


func _photo(label: String) -> void:
	for i in 3:
		await RenderingServer.frame_post_draw
	assert(root.get_texture().get_image().save_png(OUT + "/" + label + ".png") == OK)


# Only this fixture's backdrop is simplified; the river, wood and animal views
# are exactly those of the live world, built from the unmodified default models.
func _setup_reach(land: ForestLandscape, point: Vector3) -> void:
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color("abbdc2")
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color("e6e6dc")
	env.environment.ambient_light_energy = .47
	root.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48, 28, 0)
	sun.light_color = Color("fff0d9")
	sun.light_energy = 1.3
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 18
	root.add_child(sun)
	var mesh := SurfaceTool.new()
	mesh.begin(Mesh.PRIMITIVE_TRIANGLES)
	var origin := Vector2(point.x, point.z).floor() - Vector2(32, 32)
	for z in 64:
		for x in 64:
			for corner in [
				Vector2.ZERO, Vector2.RIGHT, Vector2.DOWN, Vector2.RIGHT, Vector2.ONE, Vector2.DOWN
			]:
				var p: Vector2 = origin + Vector2(x, z) + corner
				var y := land.height_at(p.x, p.y)
				var detail := clampf(land.noise.get_noise_2d(p.x * 8, p.y * 8) * .5 + .5, 0, 1)
				mesh.set_color(Color("73755b").lerp(Color("9a8c69"), detail).srgb_to_linear())
				mesh.add_vertex(Vector3(p.x, y, p.y))
	mesh.generate_normals()
	mesh.index()
	var floor_node := MeshInstance3D.new()
	floor_node.mesh = mesh.commit()
	var floor_mat := StandardMaterial3D.new()
	floor_mat.vertex_color_use_as_albedo = true
	floor_mat.roughness = .94
	floor_node.material_override = floor_mat
	root.add_child(floor_node)
