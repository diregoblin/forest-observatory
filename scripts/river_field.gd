extends RefCounted

## One immutable publication per water upload. RG: centred drift (m/s);
## BA: positive Q * stage drop on each east/south face (m4/s), as for beaver
## hearing. No model access in the listener or shader. No decoy in this field.
var pixels := PackedFloat32Array()
var size: int
var spacing: float


func _init(water: ForestWatershed) -> void:
	size = water.resolution
	spacing = water.cell_size
	var qx := water.flux_x
	var qz := water.flux_z
	var bed := water.bed
	var depth := water.depth
	pixels.resize(size * size * 4)
	for k in depth.size():
		if depth[k] < .001 and qx[k] == 0.0 and qz[k] == 0.0:
			continue
		var x := k % size
		var stage := bed[k] + depth[k]
		# Limit streaks at a receding wet edge, never the solver's own fluxes.
		var drift := Vector2(qx[k], qz[k])
		if x > 0:
			drift.x += qx[k - 1]
		if k >= size:
			drift.y += qz[k - size]
		drift = (drift * .5 / maxf(.04, depth[k])).limit_length(2.5)
		pixels[4 * k] = drift.x
		pixels[4 * k + 1] = drift.y
		if x + 1 < size:
			pixels[4 * k + 2] = maxf(0, qx[k] * spacing * (stage - bed[k + 1] - depth[k + 1]))
		if k + size < depth.size():
			pixels[4 * k + 3] = maxf(0, qz[k] * spacing * (stage - bed[k + size] - depth[k + size]))


func image() -> Image:
	return Image.create_from_data(size, size, false, Image.FORMAT_RGBAF, pixels.to_byte_array())


## Continuous power and its first spatial moment, not a jumping loudest cell.
## The vertical distance also fades the river in flight.
func listen(ear: Vector3, bed: Image, depth: Image) -> Vector3:
	const RADIUS := 26.0
	var center := Vector2(ear.x, ear.z)
	var moment := Vector2.ZERO
	var power := 0.0
	var first := Vector2i((center - Vector2.ONE * RADIUS) / spacing) - Vector2i.ONE
	var last := Vector2i((center + Vector2.ONE * RADIUS) / spacing)
	for z in range(maxi(0, first.y), mini(size, last.y + 1)):
		for x in range(maxi(0, first.x), mini(size, last.x + 1)):
			var i := 4 * (x + z * size)
			if pixels[i + 2] + pixels[i + 3] <= 0:
				continue
			var height := ear.y - bed.get_pixel(x, z).r - depth.get_pixel(x, z).r
			for axis in 2:
				var face := Vector2(x + 1, z + .5) if axis == 0 else Vector2(x + .5, z + 1)
				var offset := face * spacing - center
				var d2 := offset.length_squared() + height * height
				var weight := pixels[i + 2 + axis] / (1.0 + d2 / 16.0)
				weight *= 1.0 - smoothstep(.25, 1.0, d2 / (RADIUS * RADIUS))
				moment += offset * weight
				power += weight
	moment /= maxf(1e-12, power)
	return Vector3(moment.x, power, moment.y)
