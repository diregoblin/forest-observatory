extends SceneTree


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_check_card_axes()
	_check_stones()
	var settings: ForestSettings = load("res://data/forest.tres")
	var records := []
	for definition in settings.plants:
		if not definition.modules.any(func(m): return m.shape != "mesh"):
			continue
		definition.validate()
		var source := []
		for m in definition.modules:
			source.append(var_to_bytes(m.mesh.surface_get_arrays(0)))
		var mesh := ForestPlantMeshBuilder.build(definition)
		var middle := ForestPlantMeshBuilder.build(definition, true)
		assert(middle.get_faces().size() < mesh.get_faces().size())
		var copy: ForestPlantDefinition = definition.duplicate()
		copy.species_id = &"unseen_botanical_species"
		assert(
			(
				var_to_bytes(mesh.surface_get_arrays(0))
				== var_to_bytes(ForestPlantMeshBuilder.build(copy).surface_get_arrays(0))
			)
		)
		var arrays := mesh.surface_get_arrays(0)
		var cards := 0
		for i in arrays[Mesh.ARRAY_VERTEX].size():
			assert(arrays[Mesh.ARRAY_VERTEX][i].is_finite())
			assert(arrays[Mesh.ARRAY_NORMAL][i].is_normalized())
			if arrays[Mesh.ARRAY_TEX_UV][i].y > 2.5:
				cards += 1
				assert(arrays[Mesh.ARRAY_COLOR][i].a < .5)
				assert(
					Rect2(Vector2.ZERO, Vector2.ONE * 1.00001).has_point(
						arrays[Mesh.ARRAY_TEX_UV2][i]
					)
				)
		assert(cards > 0)
		var tags := ForestPlantMeshBuilder.triangle_foliage(mesh)
		assert(tags.has(0) and tags.has(1))
		var uvs := ForestPlantMeshBuilder.triangle_uvs(mesh)
		assert(uvs.size() == mesh.get_faces().size())
		var clear := false
		var solid := false
		for y in range(1, 64, 3):
			for x in range(1, 64, 3):
				var uv := Vector2(x / 64.0, y / 64.0)
				var hit := ForestPlantMeshBuilder.mask_hit(definition, uv)
				clear = clear or not hit
				solid = solid or hit
		assert(clear and solid, "Leaf mask must contain air as well as leaf")
		var bytes_before: PackedByteArray = (
			definition.canopy_texture.get_image().get_data().duplicate()
		)
		var mat := ShaderMaterial.new()
		mat.shader = load("res://shaders/foliage.gdshader")
		ForestPlantMeshBuilder.set_canopy_material(definition, mat)
		assert(mat.get_shader_parameter("canopy_enabled") == true)
		assert(definition.canopy_texture.get_image().get_data() == bytes_before)
		for i in definition.modules.size():
			assert(source[i] == var_to_bytes(definition.modules[i].mesh.surface_get_arrays(0)))
		records.append(
			{
				"id": definition.species_id,
				"near_triangles": mesh.get_faces().size() / 3,
				"mid_triangles": middle.get_faces().size() / 3,
				"card_vertices": cards
			}
		)
	assert(records.size() == 11)
	FileAccess.open("res://artifacts/herb-geometry-check.json", FileAccess.WRITE).store_string(
		JSON.stringify({"passed": true, "species": records, "identity_independent": true}, "  ")
	)
	print("HERB_GEOMETRY_CHECK PASS ", JSON.stringify(records))
	quit()


static func _check_card_axes() -> void:
	# Two identical blades at right angles must retain their length and
	# width; the fold depth is a fraction of width, not of blade length.
	var d := ForestPlantDefinition.new()
	var m := ForestPlantModule.new()
	m.mesh = QuadMesh.new()
	m.foliage = true
	m.shape = "leaf_card"
	m.scale_start = Vector3(.02, 1, 1)
	m.count = 2
	m.turn = PI / 2
	m.card_curve = 0
	m.card_fold = .14
	d.modules.append(m)
	for low in [false, true]:
		var bounds := ForestPlantMeshBuilder.build(d, low).get_aabb()
		print("CARD_AXES ", bounds)
		assert(absf(bounds.size.x - 1.01) < .001 and absf(bounds.size.z - 1.01) < .001)
		assert(absf(bounds.position.y + .0014) < .0001)


static func _check_stones() -> void:
	# A tilted oblong straddles a tile boundary. Outside its narrow side
	# grass should still grow, even inside the long-axis bounding circle.
	var pose := Transform3D(
		Basis(Vector3.RIGHT, .22) * Basis.from_scale(Vector3(2, .4, .6)), Vector3(8, 0, 4)
	)
	var stones := preload("res://scripts/stone_sites.gd").new([pose])
	for side in [-1, 1]:
		var root := pose * Vector3(.95 * side, 0, 0)
		var key := Vector2i(floori(root.x / stones.TILE_M), 0)
		var masks: Array = stones.by_tile[key]
		assert(stones.contains(root, masks))
		assert(not stones.contains(Vector3(8 + .1 * side, 0, 5.4), masks))
	var planted := stones.reserve(PackedVector3Array([pose.origin]))
	assert(planted and stones.blocked.has(0))
	for tile in [Vector2i(0, 0), Vector2i(1, 0)]:
		assert(stones.revisions[tile] == 1)
		assert(not stones.contains(pose.origin, stones.by_tile[tile]))
	var restored := stones.reserve(PackedVector3Array([Vector3(9, 0, 6)]), true)
	assert(restored and stones.blocked.is_empty())
	assert(stones.contains(pose.origin, stones.by_tile[Vector2i(1, 0)]))
