extends RefCounted

## Display priority: rooted individuals > decorative stones > micro-turf.
## All lookups use the same CPU placements, even on the dummy renderer.
const TILE_M := 8.0
var inverse_masks: Array[Transform2D] = []
var by_tile := {}
var blocked := {}
var revisions := {}
var examined := 0


# Orthogonal XZ projection of a tilted ellipsoid. The two rows of its
# basis determine the projected ellipse, including the vertical axis.
# Factor the 2x2 Gram matrix once; each root then costs one affine map.
func _init(rocks: Array[Transform3D]) -> void:
	for id in rocks.size():
		var pose := rocks[id]
		var axes := pose.basis.transposed()
		var center := Vector2(pose.origin.x, pose.origin.z)
		var width := axes.x.length()
		var skew := axes.x.dot(axes.z) / width
		var depth := sqrt(maxf(.0001, axes.z.length_squared() - skew * skew))
		# Allow for the spread of a tuft, without clearing a square of ground.
		var pad := 1.0 + .18 / minf(width, depth)
		var inverse := (
			Transform2D(Vector2(width, skew) * pad, Vector2(0, depth) * pad, center)
			. affine_inverse()
		)
		inverse_masks.append(inverse)
		var span := Vector2(width, axes.z.length()) * pad
		var lo := Vector2i(((center - span) / TILE_M).floor())
		var hi := Vector2i(((center + span) / TILE_M).floor())
		for z in range(lo.y, hi.y + 1):
			for x in range(lo.x, hi.x + 1):
				var key := Vector2i(x, z)
				if not by_tile.has(key):
					by_tile[key] = []
				by_tile[key].append(id)


func contains(point: Vector3, candidates: Array) -> bool:
	var root := Vector2(point.x, point.z)
	for id in candidates:
		if not blocked.has(id) and (inverse_masks[id] * root).length_squared() <= 1.0:
			return true
	return false


# Plant IDs are append-only between restores. Reserve the site even after
# death so a boulder cannot materialise the instant a plant dies.
func reserve(roots: PackedVector3Array, restore := false) -> bool:
	var previous := blocked.duplicate()
	if restore or roots.size() < examined:
		examined = 0
		blocked.clear()
	for i in range(examined, roots.size()):
		var point := Vector2(roots[i].x, roots[i].z)
		var key := Vector2i((point / TILE_M).floor())
		if not by_tile.has(key):
			continue
		for id in by_tile[key]:
			if (inverse_masks[id] * point).length_squared() <= 1.0:
				blocked[id] = true
	examined = roots.size()
	if previous == blocked:
		return false
	for key in by_tile:
		for id in by_tile[key]:
			if previous.has(id) != blocked.has(id):
				revisions[key] = revisions.get(key, 0) + 1
				break
	return true
