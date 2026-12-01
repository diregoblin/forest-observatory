class_name ForestRestoration
extends RefCounted

## Player's finite supplies and a conservative mobile soil layer. Models own
## state; commands are called only after the composition root joins its worker.
const BULK_DENSITY := 1300.0  # kg dry substrate / m³; scenario parameter.
const INITIAL_LOOSE := .25 * BULK_DENSITY  # kg/m², mobile 25 cm layer.
const STOCK := {
	"birch": 12,
	"pine": 12,
	"grey_willow": 12,
	"black_alder": 8,
	"tufted_hairgrass": 30,
	"tussock_sedge": 24,
	"common_reed": 16
}
var water: ForestWatershed
var soil: ForestSoil
var plants: ForestTrees
var loose := PackedFloat64Array()
var base_bed := PackedFloat64Array()
var roots := PackedFloat64Array()
var supplies := {}
var organic := Vector3(12, .6, .048)
var imported := Vector3.ZERO
var moved_kg := 0.0
var actions := 0
var barriers: Array[Dictionary] = []
var elapsed_s := 0.0
var revision := 0
var step_count := 0


func _init(w: ForestWatershed, s: ForestSoil, p: ForestTrees) -> void:
	water = w
	soil = s
	plants = p
	base_bed = water.bed.duplicate()
	loose.resize(base_bed.size())
	loose.fill(INITIAL_LOOSE)
	roots.resize(base_bed.size())
	for i in plants.land.settings.plants.size():
		var d: ForestPlantDefinition = plants.land.settings.plants[i]
		if STOCK.has(String(d.species_id)):
			supplies[String(d.species_id)] = int(STOCK[String(d.species_id)])
	imported = element_totals()
	update_structure()


func seedling_size(d: ForestPlantDefinition) -> float:
	return .16 if d.growth_form == &"tree" else (.35 if d.growth_form == &"shrub" else .8)


func seedling_elements(d: ForestPlantDefinition) -> Vector3:
	var c := d.biomass_kg_c * pow(seedling_size(d), 3)
	return Vector3(c, c / d.cn_ratio, c / d.cp_ratio)


func element_totals() -> Vector3:
	var result := organic
	for d in plants.land.settings.plants:
		result += seedling_elements(d) * supplies.get(String(d.species_id), 0)
	return result


func definition(id: String) -> int:
	for i in plants.land.settings.plants.size():
		if String(plants.land.settings.plants[i].species_id) == id:
			return i
	return -1


func command(tool: String, point: Vector3, species_id := "birch") -> String:
	if (
		not point.is_finite()
		or point.x < 0
		or point.z < 0
		or point.x >= plants.land.settings.extent
		or point.z >= plants.land.settings.extent
	):
		return "Выбери участок внутри долины."
	var cell := water.index_at(point.x, point.z)
	match tool:
		"plant":
			var which := definition(species_id)
			if which < 0 or supplies.get(species_id, 0) <= 0:
				return "Эти саженцы закончились."
			if plants.species.size() >= plants.MAX_INDIVIDUALS:
				return "На этом участке уже слишком много растений."
			var d: ForestPlantDefinition = plants.land.settings.plants[which]
			if water.depth[cell] > d.flood_depth_m:
				return "Для этого растения здесь слишком глубоко."
			for i in plants.positions.size():
				if (
					plants.alive[i]
					and (
						(
							Vector2(
								plants.positions[i].x - point.x, plants.positions[i].z - point.z
							)
							. length()
						)
						< .65
					)
				):
					return "Слишком близко к другому растению."
			point.y = plants.land.height_at(point.x, point.z) - .1
			var elements := seedling_elements(d)
			plants._append(which, point, seedling_size(d), .5, elements.x)
			plants.imported_c += elements.x
			plants.imported_n += elements.y
			plants.imported_p += elements.z
			plants.planted += 1
			plants.revision += 1
			supplies[species_id] -= 1
			actions += 1
			update_structure()
			return "%s · посажено" % d.display_name
		"mulch":
			if organic.x < .5:
				return "Органика закончилась. Можно собрать её на другом участке."
			var amount := organic * (.5 / organic.x)
			organic -= soil.deposit(point, amount)
			actions += 1
			update_structure()
			return "Почва укрыта органикой."
		"collect":
			var sample := soil.sample(point)
			var c: float = minf(
				.5,
				(
					float(sample.get("surface_litter_c_kg_m2", 0))
					* float(sample.get("area_m2", sample.get("area", 1)))
				)
			)
			if c <= .0001:
				return "Здесь почти нет свежего опада."
			# Withdraw organic elements in their local ratio; surface tag bounds C.
			var oc: float = sample.get("organic_c_kg_m2", 0)
			var amount := Vector3(
				c,
				c * float(sample.get("organic_n_kg_m2", 0)) / maxf(oc, 1e-12),
				c * float(sample.get("organic_p_kg_m2", 0)) / maxf(oc, 1e-12)
			)
			organic += soil.withdraw(point, amount, true)
			actions += 1
			update_structure()
			return "Собрано немного опада."
		"barrier":
			if barriers.size() >= 12:
				return "Все преграды установлены. Можно убрать одну из прежних."
			var b := ForestBarrier.new()
			b.barrier_id = StringName("restoration_%d" % actions)
			# Cross the local downhill vector; crest remains modest (35 cm).
			var direction := Vector2(water.flux_x[cell], water.flux_z[cell])
			if direction.length() < .0001:
				direction = Vector2(
					(
						plants.land.height_at(point.x - 1, point.z)
						- plants.land.height_at(point.x + 1, point.z)
					),
					(
						plants.land.height_at(point.x, point.z - 1)
						- plants.land.height_at(point.x, point.z + 1)
					)
				)
			if direction.is_zero_approx():
				direction = Vector2.DOWN
			var tangent := direction.normalized().orthogonal() * water.cell_size * 1.5
			var center := Vector2(
				(int(point.x / water.cell_size) + .5) * water.cell_size,
				(int(point.z / water.cell_size) + .5) * water.cell_size
			)
			b.start = center - tangent
			b.end = center + tangent
			b.crest = water.bed[cell] + .35
			water.set_barrier(b, true)
			barriers.append({"id": b.barrier_id, "start": b.start, "end": b.end, "crest": b.crest})
			actions += 1
			revision += 1
			return "Небольшая преграда задержит сток."
		"remove_barrier":
			for i in barriers.size():
				var b := barriers[i]
				if (
					(
						Geometry2D
						. get_closest_point_to_segment(Vector2(point.x, point.z), b.start, b.end)
						. distance_to(Vector2(point.x, point.z))
					)
					<= water.cell_size * 1.5
				):
					var obstacle := obstacle_from(b)
					water.set_barrier(obstacle, false)
					barriers.remove_at(i)
					actions += 1
					revision += 1
					return "Преграда убрана."
			return "Рядом нет преграды."
	return ""


static func obstacle_from(record: Dictionary) -> ForestBarrier:
	var b := ForestBarrier.new()
	b.barrier_id = record.id
	b.start = record.start
	b.end = record.end
	b.crest = record.crest
	return b


func update_structure() -> void:
	roots.fill(0)
	var dx := water.cell_size
	var n := water.resolution
	for i in plants.species.size():
		if not plants.alive[i] or plants.fallen[i]:
			continue
		var d: ForestPlantDefinition = plants.land.settings.plants[plants.species[i]]
		var radius := maxf(dx * .5, d.crown_radius_m * plants.size[i])
		var p := Vector2(plants.positions[i].x, plants.positions[i].z)
		for z in range(
			maxi(0, int((p.y - radius) / dx)), mini(n - 1, int((p.y + radius) / dx)) + 1
		):
			for x in range(
				maxi(0, int((p.x - radius) / dx)), mini(n - 1, int((p.x + radius) / dx)) + 1
			):
				var distance := Vector2((x + .5) * dx, (z + .5) * dx).distance_to(p)
				roots[z * n + x] += (
					maxf(0, 1.0 - distance / (radius + dx * .5)) * minf(1.0, plants.size[i])
				)
	var carbon: PackedFloat64Array = soil.native.diagnostic_field(0)
	var factors := PackedFloat64Array()
	factors.resize(roots.size())
	for k in roots.size():
		roots[k] = 1.0 - exp(-roots[k])
		factors[k] = clampf(.35 + 1.2 * roots[k] + .4 * minf(1, carbon[k] / 2), .1, 4)
	assert(water.native.set_structure(factors))


func step(dt: float, cover: PackedFloat64Array) -> void:
	elapsed_s += dt
	step_count += 1
	if step_count % 10 == 0:
		update_structure()
	var result: Dictionary = ForestHydroNative.transport_soil(
		water.bed,
		water.depth,
		water.flux_x,
		water.flux_z,
		roots,
		cover,
		loose,
		dt,
		water.cell_size,
		water.resolution
	)
	assert(not result.is_empty())
	if result.moved_kg <= 1e-10:
		return
	assert(soil.native.transport(result.from, result.to, result.fraction))
	loose = result.loose
	moved_kg += result.moved_kg
	var offset := PackedFloat64Array()
	var bed := base_bed.duplicate()
	offset.resize(loose.size())
	for k in loose.size():
		offset[k] = (loose[k] - INITIAL_LOOSE) / BULK_DENSITY
		bed[k] += offset[k]
	plants.land.surface_delta = offset
	assert(water.native.set_bed(bed))
	water.bed = bed
	water.settle_beaver_wood()
	water._rebuild_crests()
	for i in plants.positions.size():
		plants.positions[i].y = (
			plants.land.height_at(plants.positions[i].x, plants.positions[i].z) - .1
		)
	revision += 1


func snapshot() -> Dictionary:
	return {
		"version": 1,
		"scenario": plants.land.settings.scenario_id,
		"loose": loose.duplicate(),
		"roots": roots.duplicate(),
		"supplies": supplies.duplicate(),
		"organic": organic,
		"actions": actions,
		"barriers": barriers.duplicate(true),
		"elapsed_s": elapsed_s,
		"moved_kg": moved_kg,
		"revision": revision,
		"step_count": step_count
	}


func valid(state: Dictionary) -> bool:
	if state.get("version") != 1 or state.get("scenario") != plants.land.settings.scenario_id:
		return false
	if not state.get("loose") is PackedFloat64Array or state.loose.size() != loose.size():
		return false
	if not state.get("roots") is PackedFloat64Array or state.roots.size() != roots.size():
		return false
	for v in state.roots:
		if not is_finite(v) or v < 0 or v > 1:
			return false
	var total := 0.0
	for v in state.loose:
		if not is_finite(v) or v < 0:
			return false
		total += v
	if absf(total - INITIAL_LOOSE * loose.size()) > 1e-7 * maxf(1, total):
		return false
	if (
		not state.get("organic") is Vector3
		or not state.organic.is_finite()
		or minf(state.organic.x, minf(state.organic.y, state.organic.z)) < 0
	):
		return false
	if not state.get("supplies") is Dictionary or state.supplies.size() != supplies.size():
		return false
	for key in supplies:
		if (
			not state.supplies.get(key) is int
			or state.supplies[key] < 0
			or state.supplies[key] > STOCK[key]
		):
			return false
	for field in ["actions", "revision", "step_count"]:
		if not state.get(field) is int or state[field] < 0:
			return false
	for field in ["elapsed_s", "moved_kg"]:
		if (
			not (state.get(field) is float or state.get(field) is int)
			or not is_finite(state[field])
			or state[field] < 0
		):
			return false
	if not state.get("barriers") is Array or state.barriers.size() > 12:
		return false
	var ids := {}
	for b in state.barriers:
		if not b is Dictionary or not b.get("id") is StringName or ids.has(b.id):
			return false
		ids[b.id] = true
		for field in ["start", "end"]:
			if not b.get(field) is Vector2 or not b[field].is_finite():
				return false
		if (
			not b.get("crest") is float
			or not is_finite(b.crest)
			or b.start.distance_to(b.end) < .01
		):
			return false
	return true


func restore(state: Dictionary) -> bool:
	if not valid(state):
		return false
	roots = state.roots.duplicate()
	loose = state.loose.duplicate()
	supplies = state.supplies.duplicate()
	organic = state.organic
	barriers.assign(state.barriers.duplicate(true))
	for field in ["actions", "elapsed_s", "moved_kg", "revision", "step_count"]:
		set(field, state[field])
	var offset := PackedFloat64Array()
	offset.resize(loose.size())
	for k in loose.size():
		offset[k] = (loose[k] - INITIAL_LOOSE) / BULK_DENSITY
	plants.land.surface_delta = offset
	return true
