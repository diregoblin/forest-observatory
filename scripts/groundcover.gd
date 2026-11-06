class_name ForestGroundcover
extends RefCounted

## Read-only occupancy derived from the authoritative plant arrays. It is NOT
## another biomass/food reserve, and cannot regrow independently of plants.
var biomass := PackedFloat64Array()  # Historical shader API: dimensionless cover.
var ticks := 0
var elapsed := 0.0
var settings: ForestSettings
var plants: ForestTrees
var resolution := 0
var cell_size := 0.0
const STRUCTURE_N := 32
# Read-only representative grass height/footprint, no independent reserves.
var structure := PackedFloat32Array()


func _init(water: ForestWatershed) -> void:
	settings = water.landscape.settings
	resolution = water.resolution
	cell_size = water.cell_size
	biomass.resize(resolution * resolution)
	structure.resize(STRUCTURE_N * STRUCTURE_N * 4)


func bind_plants(model: ForestTrees) -> void:
	plants = model
	refresh()


func refresh() -> void:
	biomass.fill(0)
	structure.fill(0)
	if plants == null:
		return
	for i in plants.species.size():
		if not plants.alive[i]:
			continue
		var d: ForestPlantDefinition = settings.plants[plants.species[i]]
		if d.growth_form == &"tree":
			continue
		if d.growth_form == &"grass":
			var p := plants.positions[i]
			var gx := clampi(int(p.x / settings.extent * STRUCTURE_N), 0, STRUCTURE_N - 1)
			var gz := clampi(int(p.z / settings.extent * STRUCTURE_N), 0, STRUCTURE_N - 1)
			var index := (gz * STRUCTURE_N + gx) * 4
			var area := PI * pow(d.crown_radius_m * plants.size[i], 2)
			structure[index] += d.reference_height_m * plants.size[i] * area
			structure[index + 1] += area
			structure[index + 3] = maxf(structure[index + 3], d.reference_height_m * plants.size[i])
		var cell := plants.root_cells[i]
		biomass[cell] += PI * pow(d.crown_radius_m * plants.size[i], 2) / (cell_size * cell_size)
	for k in STRUCTURE_N * STRUCTURE_N:
		var index := k * 4
		if structure[index + 1] > 0:
			structure[index] /= structure[index + 1]
			structure[index + 1] /= pow(settings.extent / STRUCTURE_N, 2)
	for i in biomass.size():
		biomass[i] = 1.0 - exp(-biomass[i])


func step(_dt: float, _water: ForestWatershed) -> void:
	# Signature retained for consumers; no independent biological clock/state.
	refresh()
