extends MultiMeshInstance3D

## A delivered hydraulic bundle is represented by interleaved, forked limbs.
## The model supplies the exact horizontal span and top of each new layer.
## Only refresh() reads obstacles, after the worker is joined; no live references.
var submitted: Array[Transform3D] = []


func refresh(barriers: Array[ForestBarrier]) -> void:
	var transforms: Array[Transform3D] = []
	for b in barriers:
		if not String(b.barrier_id).begins_with(ForestWatershed.BEAVER_PREFIX):
			continue
		var span := b.end - b.start
		var center := (b.end + b.start) * .5
		var direction := Vector3(span.x, 0, span.y).normalized()
		# Adjacent layers interlock instead of repeating the same vertical fork.
		if hash(b.barrier_id) % 2 == 0:
			direction = -direction
		var basis := Basis(direction * span.length(), Vector3.UP, direction.cross(Vector3.UP))
		transforms.append(Transform3D(basis, Vector3(center.x, b.crest, center.y)))
	if submitted == transforms:
		return
	submitted = transforms
	if multimesh == null:
		multimesh = MultiMesh.new()
		multimesh.transform_format = MultiMesh.TRANSFORM_3D
		multimesh.mesh = _limbs()
	multimesh.instance_count = submitted.size()
	for i in submitted.size():
		multimesh.set_instance_transform(i, submitted[i])


static func _limbs() -> Mesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Build in metres first so tapered cross-sections and the twig joints are round.
	var stem_color := Color("805139").srgb_to_linear()
	var peeled := Color("b78b59").srgb_to_linear()
	var upper := Vector3(1.88, -.04, .06)
	var lower := Vector3(-1.88, -.08, -.06)
	var bow := Vector3(0, -.015, .055)
	ForestCanopyGeometry.branch(surface, lower, upper, bow, .052, .028, stem_color, false)
	for i in 4:
		var fork := ForestCanopyGeometry.curve(lower, upper, bow, .19 + i * .2)
		var tip := fork + Vector3(.41 - i * .023, .12 + (i % 2) * .065, .24 if i % 2 else -.19)
		ForestCanopyGeometry.branch(
			surface, fork, tip, Vector3.UP * .025, .023, .005, stem_color, false
		)
	ForestCanopyGeometry.branch(
		surface,
		Vector3(1.65, -.10, -.15),
		Vector3(-1.34, -.05, .13),
		Vector3(0, .03, .035),
		.039,
		.011,
		peeled,
		false
	)
	# Unit X length allows the instance transform to follow the actual face span.
	var rescaled := SurfaceTool.new()
	rescaled.append_from(
		ForestPlantMeshBuilder.commit_indexed(surface),
		0,
		Transform3D(Basis.from_scale(Vector3(1.0 / (upper.x - lower.x), 1, 1)))
	)
	var mesh := rescaled.commit()
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.roughness = .91
	mesh.surface_set_material(0, material)
	return mesh
