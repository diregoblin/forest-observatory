class_name ForestShelterMesh
extends RefCounted


## Read-only representation of actual home sites. Local soil/litter is shown
## as a mound or bed, with no independent reserve or terrain excavation.
static func build() -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Irregular litter bed: a low rim and broken dry sticks, not a marker disc.
	for k in 18:
		var a := k * TAU / 18.0
		var b := (k + 1) * TAU / 18.0
		var r := .9 + .08 * sin(k * 3.7)
		var p := Vector3(cos(a) * r, .10 + .03 * sin(k * 2.1), sin(a) * r * .72)
		var q := Vector3(cos(b) * .9, .10, sin(b) * .65)
		_quad(
			surface,
			p,
			q,
			q * Vector3(.65, .20, .65),
			p * Vector3(.65, .20, .65),
			Color(.43, .31, .16),
			0
		)
		var end := p + Vector3(.35 * sin(k), .04, .25 * cos(k))
		_quad(
			surface,
			p,
			end,
			end + Vector3(.025, .025, 0),
			p + Vector3(.025, .025, 0),
			Color(.54, .39, .21),
			0
		)
	# A low bank with a forward overhang and a side entrance into a bent tunnel.
	# The narrow lip sits in front of a turfed roof, rather than radiating outward.
	for k in 16:
		var a := k * PI / 16.0
		var b := (k + 1) * PI / 16.0
		var inner_a := _tunnel(a, 0.0)
		var inner_b := _tunnel(b, 0.0)
		_quad(surface, _bank(a, 0), _bank(b, 0), inner_b, inner_a, Color(.60, .48, .33), 1)
		for section in 3:
			_quad(
				surface,
				_bank(a, section),
				_bank(a, section + 1),
				_bank(b, section + 1),
				_bank(b, section),
				Color(.58, .47, .32),
				1,
				1.0
			)
		for section in 4:
			var t := section / 4.0
			var next := (section + 1) / 4.0
			var shade := Color(.31, .22, .12).lerp(Color(.045, .032, .018), t)
			_quad(
				surface, _tunnel(a, t), _tunnel(b, t), _tunnel(b, next), _tunnel(a, next), shade, 1
			)
		_triangle(
			surface,
			Vector3(.28, .02, -1.4),
			_tunnel(a, 1),
			_tunnel(b, 1),
			Color(.025, .02, .014),
			1
		)
	for section in 4:
		var t := section / 4.0
		var next := (section + 1) / 4.0
		_quad(
			surface,
			_tunnel(PI, t),
			_tunnel(0, t),
			_tunnel(0, next),
			_tunnel(PI, next),
			Color(.19, .13, .07).lerp(Color(.04, .03, .02), t),
			1
		)
	# Exposed roots hold the upper lip and disappear into the bank.
	for side in [-1.0, 1.0]:
		var root_a := Vector3(side * .35, .69, .63)
		var root_b := Vector3(side * .58, .54, .95)
		var root_c := Vector3(side * .78, .10, 1.02)
		_root(surface, root_a, root_b, .055)
		_root(surface, root_b, root_c, .035)
		_root(surface, root_b, root_b + Vector3(-side * .12, -.20, .08), .019)
	# A few low spoil clods on the approach, with an open central path.
	for k in 7:
		var sign_x := -1.0 if k % 2 == 0 else 1.0
		var p := Vector3(sign_x * (.73 + .10 * sin(k * 2.8)), .025, 1.05 + k * .06)
		_triangle(
			surface,
			p + Vector3(-.12, 0, 0),
			p + Vector3(0, .11, .04),
			p + Vector3(.15, 0, .13),
			Color(.43, .31, .18),
			1
		)
	surface.index()
	return surface.commit()


static func _bank(angle: float, section: int) -> Vector3:
	var radii := [.87, 2.20, 1.82, .12]
	var heights := [.74, 1.06, .68, .015]
	var depths := [.90, -.18, -1.45, -2.40]
	var clod := 1.0 + .075 * sin(angle * 5.0 + section) + .045 * cos(angle * 9.0)
	return Vector3(
		cos(angle) * radii[section] * clod + sin(angle) * .14,
		pow(sin(angle), .82) * heights[section] * clod,
		depths[section] + sin(angle * 3.0) * .10
	)


static func _tunnel(angle: float, t: float) -> Vector3:
	return Vector3(
		cos(angle) * lerpf(.66, .44, t) + .28 * t * t + sin(angle) * .09,
		.025 + sin(angle) * lerpf(.56, .44, t) * (1.0 + .07 * sin(angle * 4.0)),
		lerpf(.75, -1.4, t)
	)


static func _root(s: SurfaceTool, a: Vector3, b: Vector3, radius: float) -> void:
	var axis := (b - a).normalized()
	var right := axis.cross(Vector3.UP).normalized()
	var up := right.cross(axis).normalized()
	for k in 6:
		var p := (right * cos(k * TAU / 6) + up * sin(k * TAU / 6)) * radius
		var q := (right * cos((k + 1) * TAU / 6) + up * sin((k + 1) * TAU / 6)) * radius
		_quad(s, a + p, a + q, b + q * .7, b + p * .7, Color(.49, .36, .20), 1)


static func _quad(
	s: SurfaceTool,
	a: Vector3,
	b: Vector3,
	c: Vector3,
	d: Vector3,
	color: Color,
	form: int,
	turf: float = 0.0
) -> void:
	_triangle(s, a, b, c, color, form, turf)
	_triangle(s, a, c, d, color, form, turf)


static func _triangle(
	s: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, color: Color, form: int, turf: float = 0.0
) -> void:
	var normal := (b - a).cross(c - a).normalized()
	if normal.length_squared() < .1:
		normal = Vector3.UP
	for p in [a, b, c]:
		s.set_normal(normal)
		s.set_color(color.srgb_to_linear())
		s.set_uv2(Vector2(form, turf))
		s.add_vertex(p)
