class_name ForestAnimals
extends RefCounted

## Resource-driven herbivore/predator individuals, reproduction and finite transfers. Index is retained as the stable ID, even
## after death. All movements are executed here, never in the view.
const ANIMAL_DEFINITION = preload("res://scripts/animal_definition.gd")
static var DEFAULT: ForestAnimalDefinition:
	get:
		return load("res://data/animals/hare.tres")
static var FOX: ForestAnimalDefinition:
	get:
		return load("res://data/animals/fox.tres")
static var THRUSH: ForestAnimalDefinition:
	get:
		return load("res://data/animals/thrush.tres")
static var VOLE: ForestAnimalDefinition:
	get:
		return load("res://data/animals/bank_vole.tres")
static var BOAR: ForestAnimalDefinition:
	get:
		return load("res://data/animals/boar.tres")
const BIN_M := 8.0
const HISTORY_LIMIT := 16
const ALARM_LIMIT := 32  # Per coupled tick, independent of population/render FPS.
const NEW_BEHAVIOR_TRAITS := [
	"alarm_threat_roles",
	"alarm_call_radius_m",
	"alarm_call_cooldown_s",
	"alarm_hearing_m",
	"alarm_attention_s",
	"trail_preference",
	"offtrail_drag"
]
# Cosmetic only: monotone personal records, never population totals or starting age.
const DISTINCTIONS := [
	{
		"title": "Гроза подлеска",
		"metric": "consumed_c_kg",
		"minimum": 3.75,
		"reason": "Основательно познакомился с местной растительностью."
	},
	{
		"title": "Ушёл за хлебом",
		"metric": "distance_m",
		"minimum": 500.0,
		"reason": "Намотал немало лесных дорог."
	},
	{
		"title": "Мастер тихого часа",
		"metric": "rested_s",
		"minimum": 15 * ForestClimate.DAY_S,
		"reason": "Знает толк в долгом отдыхе и уютных укрытиях."
	},
	{
		"title": "Местная легенда",
		"metric": "lived_s",
		"minimum": 150 * ForestClimate.DAY_S,
		"reason": "150 биологических суток в наблюдаемом лесу."
	}
]
var land: ForestLandscape
var plants
var water
var soil
var definitions: Array = []
var _default_stream_catalog := false
# Transient: the current water fields are constant across biological substeps.
var _flow_targets := {}
var species_members: Array = []  # Derived append-only ID index; not authoritative state.
var species := PackedInt32Array()
var positions := PackedVector3Array()
var previous_positions := PackedVector3Array()
var yaw := PackedFloat64Array()
var age_years := PackedFloat64Array()
var energy_kj := PackedFloat64Array()
var biomass_c := PackedFloat64Array()
var biomass_n := PackedFloat64Array()
var biomass_p := PackedFloat64Array()
var alive := PackedByteArray()
var actions := PackedStringArray()
var alarm_remaining := PackedFloat64Array()
var heard_alarm_until_s := PackedFloat64Array()
var next_alarm_call_s := PackedFloat64Array()
var alarm_serial := 0
var alarm_events: Array = []  # Detached by presentation capture; never consumed by a view.
var danger_positions := PackedVector3Array()
var targets := PackedInt32Array()
var wander_yaw := PackedFloat64Array()
var routines := PackedStringArray()
var routine_time := PackedFloat64Array()
var fatigue := PackedFloat64Array()
var excursion_targets := PackedVector3Array()
var histories: Array = []
var life_records: Array = []
var home_positions := PackedVector3Array()
var food_memories := PackedInt32Array()
var danger_until_s := PackedFloat64Array()
var home_changes := PackedInt32Array()
var known_food_sites: Array = []
var _habitat_ref: WeakRef
var habitat: RefCounted:
	get:
		return _habitat_ref.get_ref() if _habitat_ref != null else null
	set(value):
		_habitat_ref = weakref(value) if value != null else null
var path_history: Array = []  # Per tick: {times: PackedFloat64Array, points: PackedVector3Array}.
var _bin_width := 0
var _bin_heads := PackedInt32Array()
var _bin_next := PackedInt32Array()
var _insect_bin_heads := PackedInt32Array()
var _insect_bin_next := PackedInt32Array()
var _insect_index_active := false  # Valid only inside this model's coupled step.
var rng := RandomNumberGenerator.new()
var elapsed_s := 0.0
var ticks := 0
var revision := 0
var total_distance_m := 0.0
var respired_c_kg := 0.0
var consumed_totals := PackedFloat64Array([0, 0, 0])
# Compatibility/display vector only. Never use float32 for cumulative accounting.
var consumed_cnp: Vector3:
	get:
		return Vector3(consumed_totals[0], consumed_totals[1], consumed_totals[2])
var excreted_cnp := Vector3.ZERO
var carcass_to_soil_cnp := Vector3.ZERO
var initial_cnp := Vector3.ZERO
var deaths := 0
var decision_checks := 0
var sexes := PackedByteArray()
var mothers := PackedInt32Array()
var fathers := PackedInt32Array()
var born_at := PackedFloat64Array()  # -1: scenario founder, not a simulated past.
var phenotypes: Array = []
var gestation_remaining := PackedFloat64Array()
var gestation_c := PackedFloat64Array()
var gestation_n := PackedFloat64Array()
var gestation_p := PackedFloat64Array()  # Owned float64 escrow, included in totals.
var killed_by := PackedInt32Array()
var pregnancy_fathers := PackedInt32Array()
var reproduction_cooldown := PackedFloat64Array()
var prey_targets := PackedInt32Array()
var kills := PackedInt32Array()
var births := 0
var predation_deaths := 0
var _alarm_sources: Array = []  # Derived species indices and perceived threat species.

var use_home_cover_witness := true  # Implementation comparison switch; no saved state.
var _home_cover_step := false
var _home_cover_witnesses := {}
var use_native_queries := true:
	set(value):
		use_native_queries = value
		if land != null and plants != null:
			_rebuild_bins()
var _query_kernel = ClassDB.instantiate(&"ForestAnimalQueriesNative")
var _query_plant_traits := {}


# Resolve the builder recipe after script initialization: preloading it can
# return a bare Resource in standalone Redot scene/fixture entry points.
static func default_catalog(stream_builders: bool) -> Array:
	var roster := [DEFAULT, FOX, VOLE, THRUSH, BOAR]
	if stream_builders:
		roster.append(load("res://data/animals/beaver.tres"))
	return roster


func _init(
	l: ForestLandscape, plant_model, water_model, soil_model, species_definitions: Array = []
) -> void:
	land = l
	plants = plant_model
	water = water_model
	soil = soil_model
	_default_stream_catalog = (
		species_definitions.is_empty() and land.settings.scenario_id != "wasteland"
	)
	definitions = (
		species_definitions.duplicate()
		if not species_definitions.is_empty()
		else default_catalog(_default_stream_catalog)
	)
	rng.seed = land.settings.seed + 41873
	var identities := {}
	for definition in definitions:
		definition.validate()
		assert(not identities.has(definition.species_id))
		identities[definition.species_id] = true
	_rebuild_bins()
	var observation := land.settings.fungi_plot_centers[0] * land.settings.extent
	var founder_groups: Array[Dictionary] = []
	for s in definitions.size():
		var sites := _founder_sites(definitions[s])
		var center := observation
		var group_size: int = definitions[s].founder_group_size
		for _individual in definitions[s].initial_count:
			# Family groups share a patch, but different groups/species occupy
			# separated suitable sites across the domain, not one observation plot.
			if _individual % group_size == 0:
				center = _founder_center(
					sites, founder_groups, definitions[s].founder_pair_spacing_m, observation
				)
			var spawn := _spawn_position(center, definitions[s])
			var group_index: int = _individual % group_size
			var offset := Vector3.ZERO
			if group_index > 0:
				offset = Vector3(1.8, 0, 1.2).rotated(Vector3.UP, (group_index - 1) * 2.4)
			if definitions[s].trophic_role == &"predator":
				offset += Vector3(18, 0, 9)
			var candidate := spawn + offset
			candidate.x = clampf(candidate.x, 1, land.settings.extent - 1)
			candidate.z = clampf(candidate.z, 1, land.settings.extent - 1)
			candidate.y = land.height_at(candidate.x, candidate.z)
			if _founder_ground(candidate, definitions[s]):
				spawn = candidate
			if _individual % group_size == 0:
				founder_groups.append(
					{
						"point": Vector2(spawn.x, spawn.z),
						"spacing": definitions[s].founder_pair_spacing_m
					}
				)
			_append_animal(s, spawn)
	initial_cnp = element_totals()


func _append_animal(
	s: int,
	position: Vector3,
	mother := -1,
	father := -1,
	birth_time := -1.0,
	elements := Vector3.ZERO
) -> void:
	var definition: ForestAnimalDefinition = definitions[s]
	var newborn := mother >= 0
	var mass: Vector3 = elements if newborn else definition.initial_elements
	var id := species.size()
	species.append(s)
	species_members[s].append(id)
	home_positions.append(position)
	food_memories.append(-1)
	danger_until_s.append(0)
	home_changes.append(0)
	known_food_sites.append([])
	positions.append(position)
	previous_positions.append(position)
	yaw.append(0)
	age_years.append(0.0 if newborn else definition.initial_age_years)
	biomass_c.append(mass.x)
	biomass_n.append(mass.y)
	biomass_p.append(mass.z)
	energy_kj.append(
		(
			(
				mass.x
				- (
					definition.minimum_body_carbon_kg
					* (definition.newborn_fraction if newborn else 1.0)
				)
			)
			* definition.carbon_energy_kj_kg
		)
	)
	alive.append(1)
	actions.append("rest")
	alarm_remaining.append(0)
	heard_alarm_until_s.append(0)
	next_alarm_call_s.append(0)
	danger_positions.append(position)
	targets.append(-1)
	wander_yaw.append(rng.randf() * TAU)
	routines.append("forage")
	routine_time.append(0)
	fatigue.append(0)
	excursion_targets.append(position)
	histories.append([])
	life_records.append(_empty_life_record())
	path_history.append(
		{"times": PackedFloat64Array([0]), "points": PackedVector3Array([position])}
	)
	sexes.append(rng.randi_range(0, 1) if newborn else id % 2)
	mothers.append(mother)
	fathers.append(father)
	born_at.append(birth_time)
	phenotypes.append(_phenotype(mother, father))
	gestation_remaining.append(0)
	gestation_c.append(0)
	gestation_n.append(0)
	gestation_p.append(0)
	killed_by.append(-1)
	pregnancy_fathers.append(-1)
	reproduction_cooldown.append(0)
	prey_targets.append(-1)
	kills.append(0)
	_event(
		id,
		"born" if newborn else "initial",
		"Родители #%d и #%d" % [mother, father] if newborn else "Заданное начальное состояние",
		birth_time
	)


func _gestation_amount(id: int) -> Vector3:
	return Vector3(gestation_c[id], gestation_n[id], gestation_p[id])


func _set_gestation(id: int, amount: Vector3) -> void:
	gestation_c[id] = amount.x
	gestation_n[id] = amount.y
	gestation_p[id] = amount.z


static func _valid_escrow(state: Dictionary, id: int) -> bool:
	for field in ["gestation_c", "gestation_n", "gestation_p"]:
		if not is_finite(state[field][id]) or state[field][id] < 0:
			return false
	return (
		state.killed_by[id] >= -1
		and state.killed_by[id] < state.species.size()
		and (state.killed_by[id] < 0 or not state.alive[id])
	)


func _phenotype(mother: int, father: int) -> Dictionary:
	var result := {}
	for key in ["build", "length", "ears", "ear_angle", "coat", "markings"]:
		result[key] = (
			rng.randf()
			if mother < 0
			else clampf(
				(
					(phenotypes[mother][key] + phenotypes[father][key]) * .5
					+ rng.randf_range(-.13, .13)
				),
				0,
				1
			)
		)
	return result


static func _age_fraction(d: ForestAnimalDefinition, age: float) -> float:
	return lerpf(d.newborn_fraction, 1.0, clampf(age * 365.0 / d.maturity_days, 0, 1))


func _growth_fraction(id: int) -> float:
	return _age_fraction(definitions[species[id]], age_years[id])


func _minimum_carbon(id: int) -> float:
	return definitions[species[id]].minimum_body_carbon_kg * _growth_fraction(id)


func _maximum_carbon(id: int) -> float:
	return definitions[species[id]].maximum_body_carbon_kg * _growth_fraction(id)


func _nearest_threat(id: int) -> int:
	var nearest: float = definitions[species[id]].sense_radius_m
	var threat := -1
	var prey_species: StringName = definitions[species[id]].species_id
	for s in definitions.size():
		if not definitions[s].prey_species.has(prey_species):
			continue
		for other in species_members[s]:
			if not alive[other]:
				continue
			var distance := positions[id].distance_to(positions[other])
			# Preserve the original global-ID tie break, including newborns.
			if distance < nearest or (threat >= 0 and distance == nearest and other < threat):
				nearest = distance
				threat = other
	return threat


func _concealed(id: int) -> bool:
	# Running from a nearby predator is not the same as remaining still in cover.
	# Detection is still local: _hunt checks its sensing radius before calling here.
	if actions[id] == "flee":
		return false
	var d: ForestAnimalDefinition = definitions[species[id]]
	for plant in _nearby(positions[id], 1.8):
		var plant_definition: ForestPlantDefinition = land.settings.plants[plants.species[plant]]
		if (
			plants.alive[plant]
			and plant_definition.reference_height_m * plants.size[plant] >= d.cover_minimum_height_m
		):
			return true
	return false


func _hunt(id: int, dt: float, event_time: float) -> void:
	var d: ForestAnimalDefinition = definitions[species[id]]
	var reserve := (
		(biomass_c[id] - _minimum_carbon(id)) / (_maximum_carbon(id) - _minimum_carbon(id))
	)
	var nearest := INF
	var target := -1
	prey_targets[id] = -1
	# Bounded hunting trips, interrupted by rest after a catch or fruitless search.
	# Critical hunger can interrupt recovery; neither rest nor search creates food.
	if routines[id] == "recover" and reserve >= .2:
		routine_time[id] += dt
		if routine_time[id] < d.hunting_rest_s:
			_set_action(id, "rest", event_time)
			life_records[id].rested_s += dt
			return
		routines[id] = "forage"
		routine_time[id] = 0
	elif routines[id] == "recover":
		routines[id] = "forage"
		routine_time[id] = 0
	if reserve >= d.hungry_fraction:
		routine_time[id] = 0
		_set_action(id, "rest", event_time)
		life_records[id].rested_s += dt
		return
	routine_time[id] += dt
	if routine_time[id] >= d.hunting_bout_s and reserve >= .2:
		routines[id] = "recover"
		routine_time[id] = 0
		_set_action(id, "rest", event_time)
		life_records[id].rested_s += dt
		return
	if reserve < d.hungry_fraction:
		for other in species.size():
			if not alive[other] or not d.prey_species.has(definitions[species[other]].species_id):
				continue
			if positions[other].distance_to(home_positions[id]) > d.home_range_m:
				continue
			var distance := positions[id].distance_to(positions[other])
			if distance > d.sense_radius_m:
				continue  # Do not inspect cover outside local perception.
			var range_m: float = d.sense_radius_m * (.4 if _concealed(other) else 1.0)
			if distance <= range_m and distance < nearest and _dry(positions[other], d):
				nearest = distance
				target = other
	prey_targets[id] = target
	if target >= 0:
		if nearest <= d.capture_reach_m:
			_consume_prey(id, target, event_time, dt)
		else:
			_move(
				id,
				(positions[target] - positions[id]).normalized(),
				minf(nearest, d.movement_m_biological_s * d.chase_multiplier * dt)
			)
			_set_action(id, "hunt", event_time)
		return
	# Persistent local patrol legs instead of redrawing a random heading each
	# locomotion substep. No global prey positions are used to pick a search goal.
	var direction := excursion_targets[id] - positions[id]
	direction.y = 0
	if direction.length() < d.bite_reach_m:
		_choose_excursion_goal(id, d)
		direction = excursion_targets[id] - positions[id]
		direction.y = 0
	var moved := _move(
		id, direction.normalized(), minf(direction.length(), d.movement_m_biological_s * dt)
	)
	if not moved:
		_choose_excursion_goal(id, d)
	_set_action(id, "search_prey", event_time)


func _consume_prey(id: int, prey: int, event_time: float, dt := -1.0) -> void:
	assert(alive[id] and alive[prey])
	var d: ForestAnimalDefinition = definitions[species[id]]
	var food := Vector3(biomass_c[prey], biomass_n[prey], biomass_p[prey]) + _gestation_amount(prey)
	if habitat != null:
		var request := (
			d.intake_carbon_kg_day * (d.action_step_s if dt < 0 else dt) / ForestClimate.DAY_S
		)
		request = minf(
			request, maxf(0, _maximum_carbon(id) - biomass_c[id]) / d.assimilation_fraction
		)
		var portion := food * minf(1, request / maxf(food.x, 1e-12))
		_assimilate_meal(id, portion)
		habitat.add_carcass(prey, positions[prey], food - portion)
		_remember_food(id, "carcass", prey, positions[prey], event_time)
	var fraction := minf(
		d.assimilation_fraction, maxf(0, _maximum_carbon(id) - biomass_c[id]) / maxf(food.x, 1e-12)
	)
	if habitat == null:
		var assimilated := food * fraction
		biomass_c[id] += assimilated.x
		biomass_n[id] += assimilated.y
		biomass_p[id] += assimilated.z
		_record_consumed(food)
		life_records[id].consumed_c_kg += food.x
		_deposit(prey, food - assimilated)
	biomass_c[prey] = 0
	biomass_n[prey] = 0
	biomass_p[prey] = 0
	_set_gestation(prey, Vector3.ZERO)
	gestation_remaining[prey] = 0
	pregnancy_fathers[prey] = -1
	energy_kj[prey] = 0
	alive[prey] = 0
	killed_by[prey] = id
	actions[prey] = "dead"
	targets[prey] = -1
	deaths += 1
	predation_deaths += 1
	kills[id] += 1
	routines[id] = "recover"
	routine_time[id] = 0
	_event(
		prey, "dead", "Поймана хищником #%d; запасы переданы, не продублированы" % id, event_time
	)
	_set_action(id, "eat", event_time)
	_event(id, "kill", "Добыча #%d" % prey, event_time)
	prey_targets[id] = -1


func _reproduce(id: int, dt: float, event_time: float) -> void:
	var d: ForestAnimalDefinition = definitions[species[id]]
	reproduction_cooldown[id] = maxf(0, reproduction_cooldown[id] - dt)
	if gestation_remaining[id] > 0:
		gestation_remaining[id] = maxf(0, gestation_remaining[id] - dt)
		if gestation_remaining[id] == 0:
			var father := pregnancy_fathers[id]
			var remaining := _gestation_amount(id)
			for kit in d.litter_size:
				var mass := remaining / float(d.litter_size - kit)
				remaining -= mass
				_append_animal(species[id], positions[id], id, father, event_time, mass)
				births += 1
			_set_gestation(id, Vector3.ZERO)
			pregnancy_fathers[id] = -1
			reproduction_cooldown[id] = d.reproduction_cooldown_days * ForestClimate.DAY_S
			_event(
				id,
				"litter",
				"Родилось %d; масса передана из оплаченного запаса" % d.litter_size,
				event_time
			)
		return
	if (
		not d.reproduction_enabled
		or sexes[id] != 0
		or age_years[id] * 365 < d.maturity_days
		or reproduction_cooldown[id] > 0
	):
		return
	var day := fposmod(land.settings.start_day - 1 + event_time / ForestClimate.DAY_S, 365) + 1
	if day < d.breeding_start_day or day > d.breeding_end_day:
		return
	var cost := d.initial_elements * (d.newborn_fraction * d.litter_size)
	var reserve_margin := (
		(_maximum_carbon(id) - _minimum_carbon(id)) * d.reproduction_reserve_fraction
	)
	if (
		biomass_c[id] - cost.x < _minimum_carbon(id) + reserve_margin
		or biomass_n[id] < cost.y
		or biomass_p[id] < cost.z
	):
		return
	var mate := -1
	var nearest := d.mating_radius_m
	for other in species.size():
		if (
			not alive[other]
			or species[other] != species[id]
			or sexes[other] != 1
			or age_years[other] * 365 < d.maturity_days
		):
			continue
		if mothers[other] == id or fathers[id] == other:
			continue
		var distance := positions[id].distance_to(positions[other])
		if distance < nearest and biomass_c[other] > _minimum_carbon(other) + reserve_margin:
			nearest = distance
			mate = other
	if mate < 0:
		return
	biomass_c[id] -= cost.x
	biomass_n[id] -= cost.y
	biomass_p[id] -= cost.z
	_set_gestation(id, cost)
	gestation_remaining[id] = d.gestation_days * ForestClimate.DAY_S
	pregnancy_fathers[id] = mate
	energy_kj[id] = maxf(0, biomass_c[id] - _minimum_carbon(id)) * d.carbon_energy_kj_kg
	_event(
		id,
		"pregnant",
		"Партнёр #%d; C/N/P выводка заранее отложены из тела матери" % mate,
		event_time
	)


func _valid_population(state: Dictionary) -> bool:
	var count: int = state.species.size()
	var founders := 0
	for d in definitions:
		founders += d.initial_count
	if (
		count < founders
		or state.births != count - founders
		or state.predation_deaths < 0
		or state.predation_deaths > state.deaths
	):
		return false
	for field in [
		"home_positions",
		"food_memories",
		"danger_until_s",
		"home_changes",
		"known_food_sites",
		"sexes",
		"mothers",
		"fathers",
		"born_at",
		"phenotypes",
		"gestation_remaining",
		"gestation_c",
		"gestation_n",
		"gestation_p",
		"killed_by",
		"pregnancy_fathers",
		"reproduction_cooldown",
		"prey_targets",
		"kills",
		"alive"
	]:
		if state[field].size() != count:
			return false
	var founder_index := 0
	for s in definitions.size():
		for _founder in definitions[s].initial_count:
			if state.species[founder_index] != s:
				return false
			founder_index += 1
	for id in count:
		if state.species[id] < 0 or state.species[id] >= definitions.size() or state.sexes[id] > 1:
			return false
		if not state.phenotypes[id] is Dictionary or state.phenotypes[id].size() != 6:
			return false
		for key in ["build", "length", "ears", "ear_angle", "coat", "markings"]:
			var value: Variant = state.phenotypes[id].get(key)
			if not value is float or not is_finite(value) or value < 0 or value > 1:
				return false
		if not is_finite(state.born_at[id]) or state.born_at[id] > state.elapsed_s:
			return false
		if id < founders:
			if state.mothers[id] != -1 or state.fathers[id] != -1 or state.born_at[id] != -1:
				return false
		else:
			var mother: int = state.mothers[id]
			var father: int = state.fathers[id]
			if mother < 0 or father < 0 or mother >= id or father >= id or state.born_at[id] < 0:
				return false
			if (
				state.species[mother] != state.species[id]
				or state.species[father] != state.species[id]
				or state.sexes[mother] != 0
				or state.sexes[father] != 1
			):
				return false
		for field in ["gestation_remaining", "reproduction_cooldown"]:
			if not is_finite(state[field][id]) or state[field][id] < 0:
				return false
		if (
			not _valid_escrow(state, id)
			or state.kills[id] < 0
			or state.prey_targets[id] < -1
			or state.prey_targets[id] >= count
		):
			return false
		var father: int = state.pregnancy_fathers[id]
		if state.gestation_remaining[id] > 0:
			if (
				father < 0
				or father >= count
				or state.sexes[id] != 0
				or state.sexes[father] != 1
				or state.species[father] != state.species[id]
				or not state.alive[id]
				or state.gestation_c[id] <= 0
			):
				return false
		elif (
			father != -1
			or (
				state.gestation_c[id] != 0
				or state.gestation_n[id] != 0
				or state.gestation_p[id] != 0
			)
		):
			return false
	return true


func _empty_life_record() -> Dictionary:
	return {"consumed_c_kg": 0.0, "distance_m": 0.0, "rested_s": 0.0, "lived_s": 0.0}


func _spawn_position(observation: Vector2, definition: ForestAnimalDefinition) -> Vector3:
	var origin := Vector3(observation.x, 0, observation.y)
	if definition.branch_work_interval_s > 0:
		# Keep bank founders together, rather than moving them to distant forage.
		origin.y = land.height_at(origin.x, origin.z)
		return origin
	var nearest := -1
	var distance := 28.0
	for id in _nearby(origin, distance):
		if not _edible(id, definition):
			continue
		var d: float = Vector2(plants.positions[id].x, plants.positions[id].z).distance_to(
			observation
		)
		if d < distance and _founder_ground(plants.positions[id], definition):
			nearest = id
			distance = d
	if nearest >= 0:
		origin = plants.positions[nearest] + Vector3(1.4, 0, .8)
	for attempt in 24:
		var candidate := (
			origin + Vector3(cos(attempt * 2.4), 0, sin(attempt * 2.4)) * (attempt * .7)
		)
		candidate.x = clampf(candidate.x, 1, land.settings.extent - 1)
		candidate.z = clampf(candidate.z, 1, land.settings.extent - 1)
		candidate.y = land.height_at(candidate.x, candidate.z)
		if _founder_ground(candidate, definition):
			return candidate
	# Explicit fallback initial condition; model immediately reports blocked state.
	origin.y = land.height_at(origin.x, origin.z)
	return origin


func _founder_ground(point: Vector3, definition: ForestAnimalDefinition) -> bool:
	if not _dry(point, definition):
		return false
	var slope := (
		Vector2(
			land.height_at(point.x + 1, point.z) - land.height_at(point.x - 1, point.z),
			land.height_at(point.x, point.z + 1) - land.height_at(point.x, point.z - 1)
		)
		* .5
	)
	return slope.length() <= definition.max_slope


func _founder_sites(definition: ForestAnimalDefinition) -> PackedVector2Array:
	if definition.branch_work_interval_s > 0:
		var banks := PackedVector2Array()
		var n: int = water.resolution
		var dx: float = water.cell_size
		for z in range(1, n - 1):
			for x in range(1, n - 1):
				var cell := z * n + x
				if water.depth[cell] > definition.flood_depth_m:
					continue
				var wet_neighbor := maxf(
					maxf(water.depth[cell - 1], water.depth[cell + 1]),
					maxf(water.depth[cell - n], water.depth[cell + n])
				)
				if wet_neighbor <= definition.flood_depth_m:
					continue
				var center := Vector2(x + .5, z + .5) * dx
				if _founder_ground(Vector3(center.x, 0, center.y), definition):
					banks.append(center)
		if not banks.is_empty():
			return banks
	var food := PackedVector2Array()
	var shelter := PackedVector2Array()
	var food_cells := {}
	var shelter_cells := {}
	for id in plants.positions.size():
		if not plants.alive[id] or not _founder_ground(plants.positions[id], definition):
			continue
		var point: Vector3 = plants.positions[id]
		var cell := _bin(point)
		if _edible(id, definition) and not food_cells.has(cell):
			food.append(Vector2(point.x, point.z))
			food_cells[cell] = true
		if not shelter_cells.has(cell):
			shelter.append(Vector2(point.x, point.z))
			shelter_cells[cell] = true
	return shelter if food.is_empty() else food


func _founder_center(
	sites: PackedVector2Array, occupied: Array[Dictionary], spacing: float, fallback: Vector2
) -> Vector2:
	var best := fallback
	var best_score := -INF
	for candidate in sites:
		var score := -candidate.distance_squared_to(fallback) if occupied.is_empty() else INF
		for group in occupied:
			var gap := maxf(spacing, group.spacing)
			score = minf(score, candidate.distance_squared_to(group.point) / (gap * gap))
		if score > best_score:
			best_score = score
			best = candidate
	return best


func _refresh_query_traits() -> void:
	# Species resources remain fixed while the coupled worker owns this step.
	var edible := PackedFloat64Array()
	var height := PackedFloat64Array()
	for definition in land.settings.plants:
		edible.append(definition.edible_fraction)
		height.append(definition.reference_height_m)
	_query_plant_traits = {"edible": edible, "height": height}


func _rebuild_bins() -> void:
	_insect_index_active = false
	species_members.clear()
	for _definition in definitions:
		species_members.append([])
	for id in species.size():
		species_members[species[id]].append(id)
	_alarm_sources.clear()
	for s in definitions.size():
		if definitions[s].alarm_call_radius_m <= 0:
			continue
		var threats := []
		for target in definitions.size():
			if definitions[s].alarm_threat_roles.has(definitions[target].trophic_role):
				threats.append(target)
		if not threats.is_empty():
			_alarm_sources.append({"species": s, "threats": threats})
	_bin_width = ceili(land.settings.extent / BIN_M)
	if use_native_queries:
		_refresh_query_traits()
		var built: bool = _query_kernel.rebuild(plants.positions, plants.alive, land.settings.extent, BIN_M)
		assert(built)
		return
	# The bounded world has dense cell indices. Keep only heads and stable-ID
	# links, avoiding a hash lookup and an empty Array for every visited bin.
	_bin_heads.resize(_bin_width * _bin_width)
	_bin_heads.fill(-1)
	_bin_next.resize(plants.positions.size())
	# Prepending in reverse ID order preserves the old bin's ascending order.
	for id in range(plants.positions.size() - 1, -1, -1):
		if not plants.alive[id]:
			continue
		var key := _bin(plants.positions[id])
		var index := key.y * _bin_width + key.x
		_bin_next[id] = _bin_heads[index]
		_bin_heads[index] = id


func _bin(point: Vector3) -> Vector2i:
	return Vector2i(floori(point.x / BIN_M), floori(point.z / BIN_M))


func _nearby(point: Vector3, radius: float) -> Array:
	if use_native_queries:
		return _query_kernel.nearby(point, radius, plants.positions)
	var result := []
	var center := _bin(point)
	var count := ceili(radius / BIN_M)
	for z in range(maxi(0, center.y - count), mini(_bin_width - 1, center.y + count) + 1):
		for x in range(maxi(0, center.x - count), mini(_bin_width - 1, center.x + count) + 1):
			var id := _bin_heads[z * _bin_width + x]
			while id >= 0:
				var offset: Vector3 = plants.positions[id] - point
				if Vector2(offset.x, offset.z).length_squared() <= radius * radius:
					result.append(id)
				id = _bin_next[id]
	return result


func _edible_carbon(id: int) -> float:
	if id < 0 or id >= plants.positions.size() or not plants.alive[id]:
		return 0
	return plants.biomass_c[id] * land.settings.plants[plants.species[id]].edible_fraction


func _edible(id: int, definition: ForestAnimalDefinition) -> bool:
	return _food_carbon(id, definition) >= definition.minimum_edible_carbon_kg


func step(biological_dt: float) -> void:
	assert(is_finite(biological_dt) and biological_dt > 0)
	_home_cover_witnesses.clear()
	_flow_targets.clear()
	_home_cover_step = true
	_rebuild_bins()  # Once per shared tick, not every locomotion substep.
	_rebuild_insect_index()
	previous_positions = positions.duplicate()
	alarm_events.clear()
	for id in species.size():
		path_history[id] = {
			"times": PackedFloat64Array([0]), "points": PackedVector3Array([positions[id]])
		}
	var progressed := 0.0
	while progressed < biological_dt:
		var dt := biological_dt - progressed
		for definition in definitions:
			dt = minf(dt, definition.action_step_s)
			if definition.movement_m_biological_s > 0:
				dt = minf(
					dt,
					(
						definition.maximum_segment_m
						/ (
							definition.movement_m_biological_s
							* maxf(definition.escape_multiplier, definition.chase_multiplier)
						)
					)
				)
		_update_alarm_signals(elapsed_s + progressed)
		for id in species.size():
			if alive[id]:
				life_records[id].lived_s += dt
				_act(id, dt, elapsed_s + progressed)
				age_years[id] += dt / ForestClimate.YEAR_S
				_metabolize(id, dt)
				if (
					biomass_c[id] <= _minimum_carbon(id) + 1e-12
					or age_years[id] >= definitions[species[id]].lifespan_years
				):
					_die(id, elapsed_s + progressed + dt)
			path_history[id].times.append(progressed + dt)
			path_history[id].points.append(positions[id])
		for id in species.size():
			if alive[id]:
				_reproduce(id, dt, elapsed_s + progressed + dt)
		progressed += dt
	elapsed_s += biological_dt
	ticks += 1
	revision += 1
	_insect_index_active = false
	_home_cover_step = false
	_flow_targets.clear()
	_home_cover_witnesses.clear()


func _update_alarm_signals(event_time: float) -> void:
	# A substep samples all callers before listeners act. No heard cue is relayed.
	if alarm_events.size() >= ALARM_LIMIT:
		return
	var fresh := []
	for source in _alarm_sources:
		var d: ForestAnimalDefinition = definitions[source.species]
		for id in species_members[source.species]:
			if not alive[id] or next_alarm_call_s[id] > event_time or actions[id] == "sleep":
				continue
			var observed := false
			for target in source.threats:
				for other in species_members[target]:
					if not alive[other]:
						continue
					var delta := Vector2(
						positions[id].x - positions[other].x, positions[id].z - positions[other].z
					)
					if delta.length_squared() < d.sense_radius_m * d.sense_radius_m:
						observed = true
						break
				if observed:
					break
			if not observed:
				continue
			alarm_serial += 1
			var call := {
				"serial": alarm_serial,
				"emitter": id,
				"position": positions[id],
				"time_s": event_time,
				"radius_m": d.alarm_call_radius_m
			}
			alarm_events.append(call)
			fresh.append(call)
			next_alarm_call_s[id] = event_time + d.alarm_call_cooldown_s
			if alarm_events.size() >= ALARM_LIMIT:
				break
		if alarm_events.size() >= ALARM_LIMIT:
			break
	for call in fresh:
		for id in species.size():
			var d: ForestAnimalDefinition = definitions[species[id]]
			if not alive[id] or d.alarm_hearing_m <= 0:
				continue
			var radius := minf(d.alarm_hearing_m, call.radius_m)
			var delta := Vector2(
				positions[id].x - call.position.x, positions[id].z - call.position.z
			)
			if delta.length_squared() < radius * radius:
				heard_alarm_until_s[id] = maxf(
					heard_alarm_until_s[id], event_time + d.alarm_attention_s
				)


static func valid_alarm_event(call: Variant, population: int, end_s: float, extent := INF) -> bool:
	if not call is Dictionary:
		return false
	if not call.get("serial") is int or call.serial <= 0:
		return false
	if not call.get("emitter") is int or call.emitter < 0 or call.emitter >= population:
		return false
	if not call.get("position") is Vector3 or not call.position.is_finite():
		return false
	if (
		call.position.x < 0
		or call.position.z < 0
		or call.position.x > extent
		or call.position.z > extent
	):
		return false
	for key in ["time_s", "radius_m"]:
		if not call.get(key) is float or not is_finite(call[key]) or call[key] < 0:
			return false
	return call.radius_m > 0 and call.time_s <= end_s + 1e-8


func _migrate_v8(old: Dictionary) -> Dictionary:
	# Add only the new traits; every pre-existing configuration value remains checked.
	var migrated := old.duplicate(true)
	if (
		not migrated.get("configuration") is Dictionary
		or not migrated.get("species") is PackedInt32Array
	):
		return {}
	var traits: Variant = migrated.configuration.get("definitions")
	if not traits is Array or traits.size() != definitions.size():
		return {}
	for s in traits.size():
		if not traits[s] is Dictionary:
			return {}
		for key in NEW_BEHAVIOR_TRAITS:
			if not traits[s].has(key):
				traits[s][key] = definitions[s].get(key)
	var count: int = migrated.get("species", PackedInt32Array()).size()
	var empty := PackedFloat64Array()
	empty.resize(count)
	migrated.heard_alarm_until_s = empty.duplicate()
	migrated.next_alarm_call_s = empty.duplicate()
	migrated.alarm_serial = 0
	migrated.alarm_events = []
	migrated.version = 9
	return migrated


func _act(id: int, dt: float, event_time: float) -> void:
	var definition: ForestAnimalDefinition = definitions[species[id]]
	if not _dry(home_positions[id], definition) or not _home_has_cover(id):
		var flooded := not _dry(home_positions[id], definition)
		var replacement := _find_home(id)
		if replacement != home_positions[id] and _dry(replacement, definition):
			home_positions[id] = replacement
			home_changes[id] += 1
			if habitat != null and flooded:
				habitat.flooded_homes += 1
			_event(
				id,
				"home",
				"Выбрано сухое укрытие с растительным или древесным покровом",
				event_time
			)
	var threat := _nearest_threat(id)
	if threat >= 0:
		danger_positions[id] = positions[threat]
		danger_until_s[id] = event_time + 5 * ForestClimate.DAY_S
		alarm_remaining[id] = definition.alarm_memory_s
	else:
		alarm_remaining[id] = maxf(0, alarm_remaining[id] - dt)
	if threat >= 0 or alarm_remaining[id] > 0:
		var direction: Vector3 = positions[id] - danger_positions[id]
		direction.y = 0
		if direction.length_squared() < 1e-8:
			direction = Vector3(cos(wander_yaw[id]), 0, sin(wander_yaw[id]))
		_move(
			id,
			direction.normalized(),
			definition.movement_m_biological_s * definition.escape_multiplier * dt,
			danger_positions[id]
		)
		routines[id] = "forage"
		routine_time[id] = 0
		_set_action(id, "flee", event_time)
		return
	var reserve_fraction := (
		(biomass_c[id] - _minimum_carbon(id)) / (_maximum_carbon(id) - _minimum_carbon(id))
	)
	if (
		heard_alarm_until_s[id] > event_time
		and reserve_fraction > .2
		and _dry(home_positions[id], definition)
	):
		_home_action(id, dt, event_time, definition)
		return
	if habitat != null and needs_weather_shelter(id) and reserve_fraction > .2:
		_home_action(id, dt, event_time, definition)
		return
	if (
		habitat != null
		and definition.scavenges
		and reserve_fraction < definition.sated_fraction
		and _scavenge(id, dt, event_time, definition)
	):
		return
	if (
		definition.insect_diet
		and habitat != null
		and reserve_fraction < definition.sated_fraction
		and habitat.insect_carbon(positions[id]) >= definition.minimum_edible_carbon_kg
	):
		var request := minf(
			definition.intake_carbon_kg_day * dt / ForestClimate.DAY_S,
			(_maximum_carbon(id) - biomass_c[id]) / definition.assimilation_fraction
		)
		var insect_food: Vector3 = habitat.harvest_insects(positions[id], maxf(0, request))
		if insect_food.x > 0:
			_assimilate_meal(id, insect_food)
			_remember_food(id, "insects", habitat.cell(positions[id]), positions[id], event_time)
			_ground_feeding(id, dt, event_time, insect_food.x, request)
			return
	if _sleep_action(id, dt, event_time, reserve_fraction, definition):
		return
	if definition.trophic_role == &"predator" and not _nearby_fruit(id, definition):
		_hunt(id, dt, event_time)
		return
	if definition.branch_work_interval_s > 0:
		# Feeding, danger and shelter still matter. Work cannot starve a builder.
		if (
			reserve_fraction >= definition.hungry_fraction
			and _work_at_flow(id, dt, event_time, definition)
		):
			return
		if routines[id] == "branch_work":
			routines[id] = "forage"
			routine_time[id] = 0
	if _routine_action(id, dt, event_time, reserve_fraction, definition):
		return
	var hungry := reserve_fraction < definition.sated_fraction
	if (
		hungry
		and definition.insect_diet
		and habitat != null
		and _seek_insects(id, dt, event_time, definition)
	):
		return
	var target := -1
	var score := INF
	if use_native_queries:
		if not _home_cover_step:
			_refresh_query_traits()
		var selected: Dictionary = _query_kernel.select_target(
			plants.positions,
			{"species": plants.species, "alive": plants.alive, "size": plants.size,
			"biomass_c": plants.biomass_c, "fruit_c": plants.fruit_c}, _query_plant_traits,
			{"point": positions[id], "home": home_positions[id], "danger": danger_positions[id],
			"sense": definition.sense_radius_m, "home_range": definition.home_range_m,
			"flood": definition.flood_depth_m, "minimum_food": definition.minimum_edible_carbon_kg,
			"cover": definition.cover_minimum_height_m, "time": event_time, "hungry": hungry,
			"fruit_diet": definition.fruit_diet, "vegetation_fallback": definition.vegetation_fallback,
			"danger_active": danger_until_s[id] > event_time, "food_memory": food_memories[id],
			"memories": known_food_sites[id]}, water.depth, water.resolution, water.cell_size
		)
		assert(not selected.is_empty())
		target = selected.target
		score = selected.score
		decision_checks += int(selected.checks)
	else:
		for plant_id in _nearby(positions[id], definition.sense_radius_m):
			decision_checks += 1
			if not plants.alive[plant_id]:
				continue
			if hungry and _remembered_empty(id, "plant", plant_id, event_time):
				continue
			var plant_trait: ForestPlantDefinition = land.settings.plants[plants.species[plant_id]]
			if hungry and not _edible(plant_id, definition):
				continue
			if (
				not hungry
				and (
					plant_trait.reference_height_m * plants.size[plant_id]
					< definition.cover_minimum_height_m
				)
			):
				continue
			var distance: float = positions[id].distance_to(plants.positions[plant_id])
			if plants.positions[plant_id].distance_to(home_positions[id]) > definition.home_range_m:
				continue
			if (
				danger_until_s[id] > event_time
				and (
					plants.positions[plant_id].distance_to(danger_positions[id])
					< definition.sense_radius_m
				)
			):
				distance += definition.sense_radius_m
			if food_memories[id] == plant_id:
				distance *= .75
			if distance < score and _dry(plants.positions[plant_id], definition):
				target = plant_id
				score = distance
	targets[id] = target
	if target >= 0 and score <= definition.bite_reach_m:
		if hungry:
			if not _edible(target, definition):
				targets[id] = -1
				_set_action(id, "seek_food", event_time)
				return
			var request := minf(
				definition.intake_carbon_kg_day * dt / ForestClimate.DAY_S,
				(_maximum_carbon(id) - biomass_c[id]) / definition.assimilation_fraction
			)
			request = minf(request, _food_carbon(target, definition))
			var eats_fruit: bool = (
				definition.fruit_diet
				and plants.fruit_c[target] >= definition.minimum_edible_carbon_kg
			)
			var food: Vector3 = (
				plants.harvest_fruit(target, maxf(0, request))
				if eats_fruit
				else plants.harvest(target, maxf(0, request))
			)
			assert(food.x >= 0 and food.y >= 0 and food.z >= 0 and food.x <= request + 1e-6)
			_assimilate_meal(id, food)
			if not eats_fruit:
				_ground_feeding(id, dt, event_time, food.x, request)
			else:
				_set_action(id, "eat", event_time)
			if food.x > 0:
				food_memories[id] = target
				_remember_food(
					id,
					"plant",
					target,
					plants.positions[target],
					event_time,
					_food_carbon(target, definition) < definition.minimum_edible_carbon_kg
				)
				if eats_fruit and habitat != null:
					habitat.carry_seed(id, target)
			routine_time[id] += dt
			fatigue[id] = minf(1, fatigue[id] + dt / (2 * ForestClimate.DAY_S))
			if routine_time[id] >= definition.feeding_bout_s:
				_begin_excursion(id, definition)
		else:
			_set_action(id, "shelter", event_time)
			life_records[id].rested_s += dt
		return
	if not hungry and target < 0:
		_set_action(id, "rest", event_time)
		life_records[id].rested_s += dt
		return
	var direction: Vector3
	if target >= 0:
		direction = plants.positions[target] - positions[id]
	elif hungry and _seek_remembered_food(id, dt, event_time, definition):
		return
	else:
		wander_yaw[id] += rng.randf_range(-.3, .3)
		direction = Vector3(sin(wander_yaw[id]), 0, cos(wander_yaw[id]))
	direction.y = 0
	direction = direction.normalized()
	var moved := _move(id, direction, definition.movement_m_biological_s * dt)
	_set_action(id, ("seek_food" if hungry else "seek_cover") if moved else "blocked", event_time)
	if not hungry:
		_begin_excursion(id, definition)


## One local listening decision per coupled water tick, never from the view.
## A finished/occupied face invalidates the whole group's transient choices.
func _work_at_flow(id: int, dt: float, event_time: float, d: ForestAnimalDefinition) -> bool:
	var here := Vector2(positions[id].x, positions[id].z)
	var heard: Dictionary
	if _home_cover_step and _flow_targets.has(id):
		heard = _flow_targets[id]
	else:
		heard = water.beaver_target(here)
		if _home_cover_step:
			_flow_targets[id] = heard
	if heard.is_empty():
		return false
	var site: Vector2 = heard.position
	var goal := Vector3(site.x, 0, site.y)
	var offset := site - here
	targets[id] = -1
	if routines[id] != "branch_work" or excursion_targets[id] != goal:
		routines[id] = "branch_work"
		routine_time[id] = 0
		excursion_targets[id] = goal
	if offset.length() > d.bite_reach_m:
		routine_time[id] = 0
		var direction := Vector3(offset.x, 0, offset.y).normalized()
		var moved := _move(id, direction, minf(offset.length(), d.movement_m_biological_s * dt))
		_set_action(id, "seek_flow" if moved else "blocked", event_time)
	else:
		if actions[id] != "place_branch":
			routine_time[id] = 0
		_set_action(id, "place_branch", event_time)
		routine_time[id] += dt
		if routine_time[id] >= d.branch_work_interval_s:
			if water.place_beaver_branch(heard):
				_event(id, "place_branch", "Уложена связка ветвей в месте шума воды", event_time + dt)
			routine_time[id] = 0
			_flow_targets.clear()
	return true


func _begin_excursion(id: int, definition: ForestAnimalDefinition) -> void:
	routines[id] = "explore"
	routine_time[id] = 0
	_choose_excursion_goal(id, definition)


func _choose_excursion_goal(id: int, definition: ForestAnimalDefinition) -> void:
	wander_yaw[id] += rng.randf_range(1.0, 5.0)
	var offset := (
		Vector3(sin(wander_yaw[id]), 0, cos(wander_yaw[id])) * definition.excursion_distance_m
	)
	var goal := positions[id] + offset
	goal.x = clampf(goal.x, 1, land.settings.extent - 1)
	goal.z = clampf(goal.z, 1, land.settings.extent - 1)
	goal.y = land.height_at(goal.x, goal.z)
	excursion_targets[id] = goal


func _routine_action(
	id: int, dt: float, event_time: float, reserve: float, definition: ForestAnimalDefinition
) -> bool:
	# Low reserves interrupt excursions; none of these activities manufacture food.
	if reserve < .2:
		routines[id] = "forage"
		routine_time[id] = 0
		return false  # Hunger must win even over high fatigue, not restart an excursion.
	if routines[id] == "forage":
		if reserve >= definition.sated_fraction or fatigue[id] >= .7:
			_begin_excursion(id, definition)
		else:
			return false
	targets[id] = -1
	routine_time[id] += dt
	if routines[id] == "explore":
		var direction := excursion_targets[id] - positions[id]
		direction.y = 0
		if direction.length() < definition.bite_reach_m or routine_time[id] > ForestClimate.DAY_S:
			routines[id] = "survey"
			routine_time[id] = 0
		else:
			var moved := _move(
				id,
				direction.normalized(),
				minf(direction.length(), definition.movement_m_biological_s * dt)
			)
			fatigue[id] = minf(1, fatigue[id] + dt / ForestClimate.DAY_S)
			_set_action(id, "explore" if moved else "blocked", event_time)
			return true
	if routines[id] == "survey":
		_set_action(id, "survey", event_time)
		if routine_time[id] >= definition.surveying_bout_s:
			routines[id] = "recover"
			routine_time[id] = 0
		return true
	_home_action(id, dt, event_time, definition)
	if routine_time[id] >= definition.resting_bout_s and fatigue[id] < .3:
		routines[id] = "forage"
		routine_time[id] = 0
	return true


func solar_hour(event_time: float) -> float:
	return fposmod(
		(
			land.settings.start_hour
			+ (
				event_time
				* land.settings.day_speed_multiplier
				/ land.settings.year_speed_multiplier
				/ 3600.0
			)
		),
		24
	)


func _sleep_action(
	id: int, dt: float, event_time: float, reserve: float, d: ForestAnimalDefinition
) -> bool:
	# A stable behavioral phase from append-only ID, independent of cosmetic genes/RNG.
	var phase := (fposmod(id * .61803398875, 1) * 2 - 1) * d.sleep_phase_spread_h
	var in_window := (
		fposmod(solar_hour(event_time) - d.sleep_start_hour - phase, d.sleep_period_h)
		< d.sleep_duration_h
	)
	var threshold := d.sleep_wake_reserve_fraction if actions[id] == "sleep" else d.sated_fraction
	if not in_window or reserve < threshold or not _dry(positions[id], d):
		return false
	if positions[id].distance_to(home_positions[id]) > d.bite_reach_m:
		_home_action(id, dt, event_time, d)
		return true
	_set_action(id, "sleep", event_time)
	life_records[id].rested_s += dt
	fatigue[id] = maxf(0, fatigue[id] - dt / d.resting_bout_s)
	routines[id] = "forage"
	routine_time[id] = 0
	prey_targets[id] = -1
	return true


func _ground_effort(point: Vector3, d: ForestAnimalDefinition) -> float:
	if habitat == null or d.flight_height_m > 0 or d.offtrail_drag <= 0:
		return 1.0
	return 1.0 + d.offtrail_drag * (1.0 - habitat.trail_strength_at(point))


func _trail_direction(id: int, direction: Vector3, distance: float) -> Vector3:
	var d: ForestAnimalDefinition = definitions[species[id]]
	if (
		habitat == null
		or d.trail_preference <= 0
		or d.flight_height_m > 0
		or not _dry(positions[id], d)
		or distance <= 0
	):
		return direction
	# Three field reads; turning is bounded and still pays a progress penalty.
	var probe := maxf(water.cell_size * 1.5, distance * 3.0)
	var best := direction
	var best_score := -INF
	for angle in [0.0, PI / 6.0, -PI / 6.0]:
		var candidate := direction.rotated(Vector3.UP, angle)
		var point := positions[id] + candidate * probe
		if (
			point.x <= 0
			or point.z <= 0
			or point.x >= land.settings.extent
			or point.z >= land.settings.extent
		):
			continue
		var score: float = cos(angle) + d.trail_preference * habitat.trail_strength_at(point)
		if score > best_score:
			best_score = score
			best = candidate
	return best


func _move(
	id: int, direction: Vector3, maximum_distance: float, danger := Vector3(INF, INF, INF)
) -> bool:
	var definition: ForestAnimalDefinition = definitions[species[id]]
	var best := positions[id]
	var best_swimming := false
	if use_native_queries:
		var selected: Dictionary = _query_kernel.movement(
			{"point": positions[id], "home": home_positions[id], "direction": direction, "danger": danger,
			"extent": land.settings.extent, "distance": maximum_distance, "flight": definition.flight_height_m,
			"trail_preference": definition.trail_preference, "drag": definition.offtrail_drag,
			"flood": definition.flood_depth_m, "home_range": definition.home_range_m,
			"swim_fraction": definition.swim_speed_fraction, "slope": definition.max_slope,
			"habitat": habitat != null, "can_swim": definition.can_swim}, water.depth,
			habitat.traffic if habitat != null else PackedFloat64Array(), water.resolution,
			water.cell_size, Callable(land, "height_at")
		)
		assert(not selected.is_empty())
		best = selected.point
		best_swimming = selected.swimming
	else:
		var escaping := danger.is_finite()
		if not escaping:
			direction = _trail_direction(id, direction, maximum_distance)
		var best_score := positions[id].distance_squared_to(danger) if escaping else -INF
		for angle in [0.0, .785398, -.785398, 1.570796, -1.570796, 2.356194, -2.356194, PI]:
			var candidate := positions[id] + direction.rotated(Vector3.UP, angle) * maximum_distance
			if (
				candidate.x <= 0
				or candidate.z <= 0
				or candidate.x >= land.settings.extent
				or candidate.z >= land.settings.extent
			):
				continue
			if not escaping and candidate.distance_to(home_positions[id]) > definition.home_range_m:
				if (
					candidate.distance_to(home_positions[id])
					> positions[id].distance_to(home_positions[id])
				):
					continue
			var wet := (
				not _dry(candidate, definition)
				or not _dry(positions[id].lerp(candidate, .5), definition)
			)
			var swimming := definition.can_swim and definition.flight_height_m <= 0 and wet
			if swimming:
				candidate = (
					positions[id]
					+ (
						direction.rotated(Vector3.UP, angle)
						* maximum_distance
						* definition.swim_speed_fraction
					)
				)
			elif definition.flight_height_m <= 0:
				var effort := _ground_effort(positions[id].lerp(candidate, .5), definition)
				candidate = positions[id].lerp(candidate, 1.0 / effort)
			candidate.y = land.height_at(candidate.x, candidate.z)
			if (
				definition.flight_height_m <= 0
				and not swimming
				and absf(candidate.y - positions[id].y) > maximum_distance * definition.max_slope
			):
				continue
			if (
				definition.flight_height_m <= 0
				and not definition.can_swim
				and (
					not _dry(candidate, definition)
					or not _dry(positions[id].lerp(candidate, .5), definition)
				)
			):
				continue
			var score := candidate.distance_squared_to(danger) if escaping else 0.0
			if score > best_score:
				best = candidate
				best_score = score
				best_swimming = swimming
			if not escaping:
				break
	var offset := best - positions[id]
	var distance := Vector2(offset.x, offset.z).length()
	if distance <= 0:
		return false
	var effort := (
		definition.swim_cost_multiplier
		if best_swimming
		else _ground_effort(positions[id].lerp(best, .5), definition)
	)
	positions[id] = best
	yaw[id] = atan2(offset.x, offset.z)
	total_distance_m += distance
	life_records[id].distance_m += distance
	var carbon := minf(biomass_c[id], distance * definition.movement_carbon_kg_m * effort)
	biomass_c[id] -= carbon
	respired_c_kg += carbon
	return true


func _dry(position: Vector3, definition: ForestAnimalDefinition) -> bool:
	return water.depth[water.index_at(position.x, position.z)] <= definition.flood_depth_m


func is_swimming(id: int) -> bool:
	var d: ForestAnimalDefinition = definitions[species[id]]
	return bool(alive[id]) and d.can_swim and d.flight_height_m <= 0 and not _dry(positions[id], d)


func _metabolize(id: int, dt: float) -> void:
	var definition: ForestAnimalDefinition = definitions[species[id]]
	var resting_rate := definition.sleep_metabolism_fraction if actions[id] == "sleep" else 1.0
	var carbon := minf(
		biomass_c[id],
		(
			definition.basal_carbon_kg_day
			* pow(_growth_fraction(id), .75)
			* resting_rate
			* dt
			/ ForestClimate.DAY_S
		)
	)
	biomass_c[id] -= carbon
	respired_c_kg += carbon
	energy_kj[id] = (maxf(0, biomass_c[id] - _minimum_carbon(id)) * definition.carbon_energy_kj_kg)
	# Excess assimilated N/P cannot accumulate forever as fictitious animal growth.
	var excess := Vector3(
		0,
		maxf(0, biomass_n[id] - definition.initial_elements.y),
		maxf(0, biomass_p[id] - definition.initial_elements.z)
	)
	biomass_n[id] -= excess.y
	biomass_p[id] -= excess.z
	_deposit(id, excess)


func _record_consumed(food: Vector3) -> void:
	consumed_totals[0] += food.x
	consumed_totals[1] += food.y
	consumed_totals[2] += food.z


func _deposit(id: int, amount: Vector3) -> void:
	if amount.length_squared() > 0:
		soil.deposit(positions[id], amount, true)
		excreted_cnp += amount


func _die(id: int, event_time := -1.0) -> void:
	if not alive[id]:
		return
	var amount := Vector3(biomass_c[id], biomass_n[id], biomass_p[id]) + _gestation_amount(id)
	if habitat != null:
		habitat.add_carcass(id, positions[id], amount)
	else:
		soil.deposit(positions[id], amount, true)
		carcass_to_soil_cnp += amount
	biomass_c[id] = 0
	biomass_n[id] = 0
	biomass_p[id] = 0
	energy_kj[id] = 0
	_set_gestation(id, Vector3.ZERO)
	gestation_remaining[id] = 0
	pregnancy_fathers[id] = -1
	alive[id] = 0
	actions[id] = "dead"
	targets[id] = -1
	deaths += 1
	_event(
		id,
		"dead",
		(
			"Останки остаются на месте; доступна падаль"
			if habitat != null
			else "Биомасса передана почве ровно один раз"
		),
		event_time
	)


func _set_action(id: int, action: String, event_time: float) -> void:
	if actions[id] != action:
		actions[id] = action
		_event(id, action, "", event_time)


func _event(id: int, action: String, detail := "", event_time := -1.0) -> void:
	histories[id].append(
		{"time_s": elapsed_s if event_time < 0 else event_time, "action": action, "detail": detail}
	)
	if histories[id].size() > HISTORY_LIMIT:
		histories[id].pop_front()


func display_position(id: int, alpha := 1.0) -> Vector3:
	var path: Dictionary = path_history[id]
	var target_time: float = path.times[-1] * clampf(alpha, 0, 1)
	for i in range(1, path.times.size()):
		if target_time <= path.times[i]:
			var weight: float = (
				(target_time - path.times[i - 1]) / maxf(1e-12, path.times[i] - path.times[i - 1])
			)
			return path.points[i - 1].lerp(path.points[i], weight)
	return positions[id]


func inspect(id: int) -> Dictionary:
	if id < 0 or id >= species.size():
		return {}
	var definition: ForestAnimalDefinition = definitions[species[id]]
	var labels := {
		"rest": "отдыхает",
		"sleep": "спит",
		"eat": "ест",
		"root": "роет почву и кормится",
		"seek_flow": "идёт на шум воды",
		"place_branch": "укладывает ветви",
		"shelter": "в укрытии",
		"seek_food": "ищет местный корм",
		"seek_cover": "идёт в укрытие",
		"explore": "обходит окрестности",
		"survey": "осматривается и прислушивается",
		"blocked": "проход затоплен или слишком крут",
		"flee": "убегает от хищника",
		"hunt": "преследует добычу",
		"search_prey": "ищет добычу",
		"dead": "погибла" if sexes[id] == 0 else "погиб"
	}
	var movement_note := (
		"Сценарно %.2f м / биологические сутки, не скорость бега"
		% (definition.movement_m_biological_s * ForestClimate.DAY_S)
	)
	var distinctions := []
	for rule in DISTINCTIONS:
		if life_records[id][rule.metric] >= rule.minimum:
			distinctions.append({"title": rule.title, "reason": rule.reason})
	var action_label: String = (
		("плывёт · " if alive[id] and is_swimming(id) else "")
		+ labels.get(actions[id], actions[id])
	)
	return {
		"kind": "animal",
		"id": id,
		"stable_id": id,
		"species_id": definition.species_id,
		"title": "%s #%d" % [definition.display_name, id],
		"subtitle": definition.latin_name,
		"display_name": definition.display_name,
		"latin_name": definition.latin_name,
		"description": definition.description,
		"source_url": definition.source_url,
		"life_cycle": definition.life_cycle,
		"age_years": age_years[id],
		"initial_age": born_at[id] < 0,
		"alive": bool(alive[id]),
		"sex_label": "самка" if sexes[id] == 0 else "самец",
		"action_label": action_label,
		"stage":
		(
			("детёныш" if age_years[id] * 365 < definition.maturity_days else "взрослая особь")
			if alive[id]
			else labels.dead
		),
		"state": actions[id],
		"action": actions[id],
		"position": positions[id],
		"energy_kj": energy_kj[id],
		"target_plant_id": targets[id],
		"elements_kg": Vector3(biomass_c[id], biomass_n[id], biomass_p[id]),
		"history": histories[id].duplicate(true),
		"distinctions": distinctions,
		"selection_radius_m": definition.selection_radius_m,
		"selection_height_m": definition.selection_height_m,
		"movement_note": movement_note,
		"initial_age_source":
		(
			"Начальный возраст задан сценарием; далее возрастает по общим биологическим часам"
			if born_at[id] < 0
			else "Родилась в наблюдаемом мире; возраст отсчитывается от рождения"
		),
		"details":
		{
			"Действие": action_label,
			"Укрытие": "%s · покров %.0f %%" % [definition.shelter_kind, home_quality(id) * 100],
			"Энергия": "%.0f кДж" % energy_kj[id],
			"Суточный ритм": "Сон по солнечным часам; голод и опасность будят",
			"Тревога": "Помнит угрозу" if alarm_remaining[id] > 0 else "Нет замеченной угрозы",
			"Сигнал соседей":
			"Насторожено" if heard_alarm_until_s[id] > elapsed_s else "Нет свежего крика",
			"Корм":
			(
				(
					"Добыча #%d" % prey_targets[id]
					if prey_targets[id] >= 0
					else "Местная добыча не замечена"
				)
				if definition.trophic_role == &"predator"
				else (
					"Растение #%d" % targets[id] if targets[id] >= 0 else "Местный корм не выбран"
				)
			),
			"Шкала движения": movement_note,
			"Порои":
			(
				(
					"Нарушение покрова в местной ячейке: %.1f %%"
					% (100 * habitat.rooting[water.index_at(positions[id].x, positions[id].z)])
				)
				if habitat != null and definition.rooting_pressure_day > 0
				else "Не роющий вид"
			),
			"Возраст":
			"Начальный возраст задан сценарием" if born_at[id] < 0 else "Родилась в симуляции",
			"Пол": "самка" if sexes[id] == 0 else "самец",
			"Родители":
			(
				"Заданная исходная особь"
				if mothers[id] < 0
				else "#%d и #%d" % [mothers[id], fathers[id]]
			),
			"Выводок":
			(
				"До рождения %.1f биодня" % (gestation_remaining[id] / ForestClimate.DAY_S)
				if gestation_remaining[id] > 0
				else "Нет ожидаемого выводка"
			),
			"Удачные охоты": str(kills[id]),
			"Кормовые места":
			"%d / 4 помнятся; истощённые временно пропускаются" % known_food_sites[id].size(),
			"Останки":
			(
				"%.4f кг C осталось на месте" % habitat.carcass_carbon(id)
				if habitat != null and not alive[id]
				else "—"
			),
			"Дом":
			(
				"%s · %.1f м от дома · смен %d"
				% [
					definition.shelter_kind,
					positions[id].distance_to(home_positions[id]),
					home_changes[id]
				]
			),
			"Знакомый корм":
			"Растение #%d" % food_memories[id] if food_memories[id] >= 0 else "Ещё не найден",
			"Память опасности":
			"Избегает места встречи" if danger_until_s[id] > elapsed_s else "Нет свежей опасности"
		},
		"reproduction":
		"Ресурсно-ограниченное" if definition.reproduction_enabled else "Отключено для этого вида"
	}


func element_totals() -> Vector3:
	var total := Vector3.ZERO
	for id in species.size():
		total += Vector3(biomass_c[id], biomass_n[id], biomass_p[id]) + _gestation_amount(id)
	return total


func metrics() -> Dictionary:
	return {
		"count": species.size(),
		"alive": alive.count(1),
		"deaths": deaths,
		"elapsed_s": elapsed_s,
		"distance_m": total_distance_m,
		"respired_c_kg": respired_c_kg,
		"consumed_cnp": consumed_cnp,
		"excreted_cnp": excreted_cnp,
		"carcass_to_soil_cnp": carcass_to_soil_cnp,
		"initial_cnp": initial_cnp,
		"elements": element_totals(),
		"decision_checks": decision_checks,
		"reproduction_implemented": true,
		"births": births,
		"predation_deaths": predation_deaths
	}


func _configuration() -> Dictionary:
	var traits := []
	for definition in definitions:
		var values := {}
		for property in definition.get_property_list():
			if property.usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
				values[property.name] = definition.get(property.name)
		# Default-off additions do not alter prior species' save fingerprints.
		if definition.founder_group_size == 2:
			values.erase("founder_group_size")
		if definition.branch_work_interval_s == 0:
			values.erase("branch_work_interval_s")
		traits.append(values)
	return {
		"seed": land.settings.seed,
		"extent": land.settings.extent,
		"definitions": traits,
		"start_hour": land.settings.start_hour,
		"day_multiplier": land.settings.day_speed_multiplier,
		"year_multiplier": land.settings.year_speed_multiplier
	}


func snapshot() -> Dictionary:
	var state := {"version": 9, "configuration": _configuration(), "rng_state": rng.state}
	for field in _state_fields():
		var value: Variant = get(field)
		state[field] = (
			value.duplicate(true)
			if value is Array or value is Dictionary
			else (
				value.duplicate()
				if (
					typeof(value)
					in [
						TYPE_PACKED_INT32_ARRAY,
						TYPE_PACKED_FLOAT64_ARRAY,
						TYPE_PACKED_VECTOR3_ARRAY,
						TYPE_PACKED_BYTE_ARRAY,
						TYPE_PACKED_STRING_ARRAY
					]
				)
				else value
			)
		)
	return state


func _state_fields() -> Array:
	return [
		"home_positions",
		"food_memories",
		"danger_until_s",
		"home_changes",
		"known_food_sites",
		"sexes",
		"mothers",
		"fathers",
		"born_at",
		"phenotypes",
		"gestation_remaining",
		"gestation_c",
		"gestation_n",
		"gestation_p",
		"killed_by",
		"pregnancy_fathers",
		"reproduction_cooldown",
		"prey_targets",
		"kills",
		"births",
		"predation_deaths",
		"species",
		"positions",
		"previous_positions",
		"yaw",
		"age_years",
		"energy_kj",
		"biomass_c",
		"biomass_n",
		"biomass_p",
		"alive",
		"actions",
		"alarm_remaining",
		"heard_alarm_until_s",
		"next_alarm_call_s",
		"alarm_serial",
		"alarm_events",
		"danger_positions",
		"targets",
		"wander_yaw",
		"routines",
		"routine_time",
		"fatigue",
		"excursion_targets",
		"histories",
		"life_records",
		"path_history",
		"elapsed_s",
		"ticks",
		"revision",
		"total_distance_m",
		"respired_c_kg",
		"consumed_totals",
		"excreted_cnp",
		"carcass_to_soil_cnp",
		"initial_cnp",
		"deaths",
		"decision_checks"
	]


# gdlint: disable=max-returns
func restore(state: Dictionary) -> bool:
	# Old worlds retain their original cohorts and IDs (including offspring).
	# Only an exact legacy catalog/valid population can take this path; a new
	# forest still starts with riparian founders, and rollback can switch back.
	var previous := definitions
	if _default_stream_catalog:
		var conf: Variant = state.get("configuration")
		var roster: Variant = conf.get("definitions") if conf is Dictionary else null
		if roster is Array and roster.size() == default_catalog(false).size():
			definitions = default_catalog(false)
		elif definitions.size() != default_catalog(true).size():
			definitions = default_catalog(true)
	if _restore_checked(state):
		return true
	definitions = previous
	return false


func _restore_checked(state: Dictionary) -> bool:
	# Full validation first: bad save never partly mutates animals or soil.
	if state.get("version") == 8:
		state = _migrate_v8(state)
	if (
		state.get("version", 0) != 9
		or state.get("configuration", {}) != _configuration()
		or not state.get("rng_state") is int
	):
		return false
	for field in _state_fields():
		if not state.has(field) or typeof(state[field]) != typeof(get(field)):
			return false
	var count: int = state.species.size()
	if not _valid_population(state):
		return false
	for field in [
		"home_positions",
		"food_memories",
		"danger_until_s",
		"home_changes",
		"known_food_sites",
		"positions",
		"previous_positions",
		"yaw",
		"age_years",
		"energy_kj",
		"biomass_c",
		"biomass_n",
		"biomass_p",
		"alive",
		"actions",
		"alarm_remaining",
		"heard_alarm_until_s",
		"next_alarm_call_s",
		"danger_positions",
		"targets",
		"wander_yaw",
		"routines",
		"routine_time",
		"fatigue",
		"excursion_targets",
		"histories",
		"life_records",
		"path_history"
	]:
		if state[field].size() != count:
			return false
	for field in [
		"elapsed_s",
		"ticks",
		"revision",
		"total_distance_m",
		"respired_c_kg",
		"deaths",
		"decision_checks"
	]:
		if not is_finite(state[field]) or state[field] < 0:
			return false
	if state.alarm_serial < 0 or state.alarm_events.size() > ALARM_LIMIT:
		return false
	var previous_alarm := 0
	for call in state.alarm_events:
		if not valid_alarm_event(call, count, state.elapsed_s, land.settings.extent):
			return false
		if call.serial <= previous_alarm or call.serial > state.alarm_serial:
			return false
		previous_alarm = call.serial
	if state.consumed_totals.size() != 3:
		return false
	for amount in state.consumed_totals:
		if not is_finite(amount) or amount < 0:
			return false
	for field in ["excreted_cnp", "carcass_to_soil_cnp", "initial_cnp"]:
		if not _valid_elements(state[field]):
			return false
	var recorded_distance := 0.0
	var recorded_food := 0.0
	for id in count:
		if not state.known_food_sites[id] is Array or state.known_food_sites[id].size() > 4:
			return false
		for memory in state.known_food_sites[id]:
			if (
				not memory is Dictionary
				or memory.get("kind") not in ["plant", "carcass", "insects"]
				or not memory.get("source") is int
				or memory.source < 0
			):
				return false
			if (
				(memory.kind == "plant" and memory.source >= plants.species.size())
				or (memory.kind == "carcass" and memory.source >= count)
				or (
					memory.kind == "insects"
					and (habitat == null or memory.source >= habitat.insect_sites.size())
				)
			):
				return false
			if (
				not memory.get("position") is Vector3
				or not memory.position.is_finite()
				or memory.position.x < 0
				or memory.position.z < 0
				or memory.position.x >= land.settings.extent
				or memory.position.z >= land.settings.extent
			):
				return false
			for key in ["seen_s", "empty_until_s"]:
				if not memory.get(key) is float or not is_finite(memory[key]) or memory[key] < 0:
					return false
		if (
			not is_finite(state.danger_until_s[id])
			or state.danger_until_s[id] < 0
			or state.home_changes[id] < 0
		):
			return false
		if state.food_memories[id] < -1 or state.food_memories[id] >= plants.positions.size():
			return false
		if state.routines[id] not in ["forage", "explore", "survey", "recover", "branch_work"]:
			return false
		if not is_finite(state.routine_time[id]) or state.routine_time[id] < 0:
			return false
		if not is_finite(state.fatigue[id]) or state.fatigue[id] < 0 or state.fatigue[id] > 1:
			return false
		if state.species[id] < 0 or state.species[id] >= definitions.size() or state.alive[id] > 1:
			return false
		if (
			not is_finite(state.alarm_remaining[id])
			or state.alarm_remaining[id] < 0
			or state.alarm_remaining[id] > definitions[state.species[id]].alarm_memory_s
		):
			return false
		for field in ["heard_alarm_until_s", "next_alarm_call_s"]:
			var horizon: float = (
				definitions[state.species[id]].alarm_attention_s
				if field == "heard_alarm_until_s"
				else definitions[state.species[id]].alarm_call_cooldown_s
			)
			if (
				not is_finite(state[field][id])
				or state[field][id] < 0
				or state[field][id] > state.elapsed_s + horizon + 1e-6
			):
				return false
		for field in ["age_years", "energy_kj", "biomass_c", "biomass_n", "biomass_p"]:
			if not is_finite(state[field][id]) or state[field][id] < 0:
				return false
		for field in ["yaw", "wander_yaw"]:
			if not is_finite(state[field][id]):
				return false
		for field in [
			"positions",
			"previous_positions",
			"excursion_targets",
			"danger_positions",
			"home_positions"
		]:
			var point: Vector3 = state[field][id]
			if (
				not point.is_finite()
				or point.x < 0
				or point.z < 0
				or point.x > land.settings.extent
				or point.z > land.settings.extent
			):
				return false
		if not (
			state.actions[id]
			in [
				"rest",
				"sleep",
				"eat",
				"root",
				"seek_flow",
				"place_branch",
				"shelter",
				"seek_food",
				"seek_cover",
				"explore",
				"survey",
				"blocked",
				"flee",
				"hunt",
				"search_prey",
				"dead"
			]
		):
			return false
		var definition: ForestAnimalDefinition = definitions[state.species[id]]
		if (
			definition.branch_work_interval_s <= 0
			and (state.routines[id] == "branch_work" or state.actions[id] in ["seek_flow", "place_branch"])
		):
			return false
		if state.routines[id] == "branch_work" and state.routine_time[id] >= definition.branch_work_interval_s:
			return false
		if not _valid_life_record(
			state.life_records[id],
			state.elapsed_s,
			INF if definition.trophic_role == &"predator" else definition.intake_carbon_kg_day
		):
			return false
		recorded_distance += state.life_records[id].distance_m
		recorded_food += state.life_records[id].consumed_c_kg
		var expected_energy := (
			maxf(
				0,
				(
					state.biomass_c[id]
					- (
						definition.minimum_body_carbon_kg
						* _age_fraction(definition, state.age_years[id])
					)
				)
			)
			* definition.carbon_energy_kj_kg
		)
		if (
			absf(state.energy_kj[id] - expected_energy) > 1e-6
			or (
				state.biomass_c[id]
				> (
					(
						definition.maximum_body_carbon_kg
						* _age_fraction(definition, state.age_years[id])
					)
					+ 1e-6
				)
			)
		):
			return false
		if (
			not state.alive[id]
			and (
				state.biomass_c[id] != 0
				or state.biomass_n[id] != 0
				or state.biomass_p[id] != 0
				or state.actions[id] != "dead"
			)
		):
			return false
		if state.targets[id] < -1 or state.targets[id] >= plants.positions.size():
			return false
		if not state.histories[id] is Array or state.histories[id].size() > HISTORY_LIMIT:
			return false
		for event in state.histories[id]:
			if (
				not event is Dictionary
				or not event.get("time_s") is float
				or not is_finite(event.time_s)
				or event.time_s < 0
				or not event.get("action") is String
				or not event.get("detail") is String
			):
				return false
		var path: Variant = state.path_history[id]
		if (
			not path is Dictionary
			or not path.get("times") is PackedFloat64Array
			or not path.get("points") is PackedVector3Array
			or path.times.size() != path.points.size()
			or path.times.is_empty()
			or path.times[0] != 0
		):
			return false
		for p in path.times.size():
			var point: Vector3 = path.points[p]
			if (
				not is_finite(path.times[p])
				or path.times[p] < 0
				or not point.is_finite()
				or point.x < 0
				or point.z < 0
				or point.x > land.settings.extent
				or point.z > land.settings.extent
			):
				return false
			if p > 0 and path.times[p] <= path.times[p - 1]:
				return false
			if p > 0:
				var offset: Vector3 = point - path.points[p - 1]
				if Vector2(offset.x, offset.z).length() > definition.maximum_segment_m + 5e-5:
					return false
		if path.points[-1] != state.positions[id] or path.points[0] != state.previous_positions[id]:
			return false
	if recorded_distance > state.total_distance_m + 1e-8 * maxf(1, state.total_distance_m):
		return false
	if recorded_food > state.consumed_totals[0] + 1e-8 * maxf(1, state.consumed_totals[0]):
		return false
	for field in _state_fields():
		var value: Variant = state[field]
		set(
			field,
			(
				value.duplicate(true)
				if value is Array or value is Dictionary
				else (
					value.duplicate()
					if (
						typeof(value)
						in [
							TYPE_PACKED_INT32_ARRAY,
							TYPE_PACKED_FLOAT64_ARRAY,
							TYPE_PACKED_VECTOR3_ARRAY,
							TYPE_PACKED_BYTE_ARRAY,
							TYPE_PACKED_STRING_ARRAY
						]
					)
					else value
				)
			)
		)
	rng.state = state.rng_state
	_rebuild_bins()
	return true


func _valid_elements(amount: Vector3) -> bool:
	return amount.is_finite() and amount.x >= 0 and amount.y >= 0 and amount.z >= 0


func _valid_life_record(
	value: Variant, maximum_lived_s: float, intake_carbon_kg_day: float
) -> bool:
	if not value is Dictionary or value.size() != _empty_life_record().size():
		return false
	for key in _empty_life_record():
		if not value.get(key) is float or not is_finite(value[key]) or value[key] < 0:
			return false
	var intake_limit: float = (
		INF
		if is_inf(intake_carbon_kg_day)
		else value.lived_s / ForestClimate.DAY_S * intake_carbon_kg_day
	)
	return (
		value.lived_s <= maximum_lived_s + 1e-5
		and value.rested_s <= value.lived_s + 1e-5
		and value.consumed_c_kg <= intake_limit + 1e-6 * maxf(1, intake_limit)
	)


func _food_carbon(id: int, definition: ForestAnimalDefinition) -> float:
	if definition.fruit_diet:
		var fruit: float = (
			plants.fruit_c[id]
			if id >= 0 and id < plants.species.size() and plants.alive[id]
			else 0.0
		)
		if fruit >= definition.minimum_edible_carbon_kg or not definition.vegetation_fallback:
			return fruit
	return _edible_carbon(id)


func _nearby_fruit(id: int, d: ForestAnimalDefinition) -> bool:
	if not d.fruit_diet or habitat == null:
		return false
	for plant in _nearby(positions[id], d.sense_radius_m):
		if (
			_edible(plant, d)
			and plants.positions[plant].distance_to(home_positions[id]) <= d.home_range_m
			and _dry(plants.positions[plant], d)
		):
			return true
	return false


func _scavenge(id: int, dt: float, event_time: float, d: ForestAnimalDefinition) -> bool:
	var target := -1
	var nearest := d.sense_radius_m
	var point := Vector3.ZERO
	for body in habitat.carcasses:
		if (
			body.c < d.minimum_edible_carbon_kg
			or _remembered_empty(id, "carcass", body.source, event_time)
		):
			continue
		var distance: float = positions[id].distance_to(body.position)
		if (
			distance < nearest
			and body.position.distance_to(home_positions[id]) <= d.home_range_m
			and (_dry(body.position, d) or d.can_swim)
		):
			target = body.source
			point = body.position
			nearest = distance
	if target < 0:
		return _seek_remembered_food(id, dt, event_time, d, "carcass")
	if nearest <= d.bite_reach_m:
		var request := minf(
			d.intake_carbon_kg_day * dt / ForestClimate.DAY_S,
			maxf(0, _maximum_carbon(id) - biomass_c[id]) / d.assimilation_fraction
		)
		var meal: Vector3 = habitat.harvest_carcass(target, request)
		_assimilate_meal(id, meal)
		_remember_food(
			id,
			"carcass",
			target,
			point,
			event_time,
			habitat.carcass_carbon(target) < d.minimum_edible_carbon_kg
		)
		_set_action(id, "eat", event_time)
		return meal.x > 0
	var direction := point - positions[id]
	direction.y = 0
	var moved := _move(
		id, direction.normalized(), minf(direction.length(), d.movement_m_biological_s * dt)
	)
	_set_action(id, "seek_food" if moved else "blocked", event_time)
	return moved


func _remember_food(
	id: int, kind: String, source: int, point: Vector3, time: float, empty := false
) -> void:
	var memories: Array = known_food_sites[id]
	for i in range(memories.size() - 1, -1, -1):
		if memories[i].kind == kind and memories[i].source == source:
			memories.remove_at(i)
	memories.append(
		{
			"kind": kind,
			"source": source,
			"position": point,
			"seen_s": time,
			"empty_until_s": time + 2 * ForestClimate.DAY_S if empty else 0.0
		}
	)
	while memories.size() > 4:
		memories.pop_front()
	known_food_sites[id] = memories


func _remembered_empty(id: int, kind: String, source: int, time: float) -> bool:
	for memory in known_food_sites[id]:
		if memory.kind == kind and memory.source == source and memory.empty_until_s > time:
			return true
	return false


func _seek_remembered_food(
	id: int, dt: float, time: float, d: ForestAnimalDefinition, only_kind := ""
) -> bool:
	for memory in known_food_sites[id].duplicate():
		if (
			(not only_kind.is_empty() and memory.kind != only_kind)
			or memory.empty_until_s > time
			or time - memory.seen_s > 30 * ForestClimate.DAY_S
		):
			continue
		var point: Vector3 = memory.position
		if point.distance_to(home_positions[id]) > d.home_range_m:
			continue
		var direction := point - positions[id]
		direction.y = 0
		if direction.length() <= d.bite_reach_m:
			# Only arrival updates a remembered remote patch's availability.
			_remember_food(id, memory.kind, memory.source, point, time, true)
			continue
		var moved := _move(
			id, direction.normalized(), minf(direction.length(), d.movement_m_biological_s * dt)
		)
		_set_action(id, "seek_food" if moved else "blocked", time)
		return moved
	return false


func _seek_insects(id: int, dt: float, event_time: float, d: ForestAnimalDefinition) -> bool:
	var target := Vector3(INF, INF, INF)
	var nearest := d.sense_radius_m
	var current_cell: int = habitat.cell(positions[id])
	for k in _nearby_insect_sites(positions[id], d.sense_radius_m):
		var site: int = habitat.insect_sites[k]
		if habitat.insect_carbon_in_cell(k) < d.minimum_edible_carbon_kg:
			continue
		var point: Vector3 = plants.positions[site] if site >= 0 else habitat.center(k)
		var distance := positions[id].distance_to(point)
		if current_cell == k or point.distance_to(home_positions[id]) > d.home_range_m:
			continue
		if distance < nearest and _dry(point, d):
			nearest = distance
			target = point
	if not target.is_finite():
		return false
	var direction := target - positions[id]
	direction.y = 0
	var moved := _move(
		id, direction.normalized(), minf(direction.length(), d.movement_m_biological_s * dt)
	)
	_set_action(id, "seek_food" if moved else "blocked", event_time)
	return moved


func _rebuild_insect_index() -> void:
	_insect_index_active = false
	_insect_bin_heads.resize(_bin_width * _bin_width)
	_insect_bin_heads.fill(-1)
	if habitat == null:
		return
	_insect_bin_next.resize(habitat.insect_sites.size())
	# Sites/plant positions stay fixed during our step; finite food pools do not.
	# Index actual feeding points, not habitat-cell centres: a site can be off-centre.
	for k in range(habitat.insect_sites.size() - 1, -1, -1):
		var site: int = habitat.insect_sites[k]
		var point: Vector3 = plants.positions[site] if site >= 0 else habitat.center(k)
		var key := _bin(point)
		var index := key.y * _bin_width + key.x
		_insect_bin_next[k] = _insect_bin_heads[index]
		_insect_bin_heads[index] = k
	_insect_index_active = true


func _nearby_insect_sites(point: Vector3, radius: float) -> Array:
	# Public/direct decisions outside a coupled step see fresh data without a cache.
	if not _insect_index_active:
		return range(habitat.insect_sites.size())
	var result := []
	var center := _bin(point)
	var count := ceili(radius / BIN_M)
	for z in range(maxi(0, center.y - count), mini(_bin_width - 1, center.y + count) + 1):
		for x in range(maxi(0, center.x - count), mini(_bin_width - 1, center.x + count) + 1):
			var k := _insect_bin_heads[z * _bin_width + x]
			while k >= 0:
				result.append(k)
				k = _insect_bin_next[k]
	# The reference scans habitat IDs ascending; retain its exact equal-score tie.
	result.sort()
	return result


func _ground_feeding(id: int, dt: float, event_time: float, eaten: float, requested: float) -> void:
	var d: ForestAnimalDefinition = definitions[species[id]]
	var rooted := false
	if habitat != null and d.rooting_pressure_day > 0 and eaten > 0:
		rooted = habitat.root_at(
			positions[id],
			(
				d.rooting_pressure_day
				* dt
				/ ForestClimate.DAY_S
				* minf(1, eaten / maxf(requested, 1e-12))
			)
		)
	_set_action(id, "root" if rooted else "eat", event_time)


func _assimilate_meal(id: int, food: Vector3) -> void:
	var d: ForestAnimalDefinition = definitions[species[id]]
	var assimilated := food * d.assimilation_fraction
	biomass_c[id] += assimilated.x
	biomass_n[id] += assimilated.y
	biomass_p[id] += assimilated.z
	_record_consumed(food)
	life_records[id].consumed_c_kg += food.x
	_deposit(id, food - assimilated)


func establish_homes() -> void:
	for id in species.size():
		home_positions[id] = _find_home(id)


func _find_home(id: int) -> Vector3:
	var d: ForestAnimalDefinition = definitions[species[id]]
	var best := positions[id]
	var score := INF
	for p in _nearby(positions[id], d.sense_radius_m):
		var plant_trait: ForestPlantDefinition = land.settings.plants[plants.species[p]]
		if (
			not (
				plants.alive[p]
				and plant_trait.reference_height_m * plants.size[p] >= d.cover_minimum_height_m
			)
			and not (plants.fallen[p] and plants.dead_c[p] > .01)
		):
			continue
		var offset := maxf(
			.6, plant_trait.crown_radius_m * plants.size[p] * .7 + d.shelter_radius_m * .6
		)
		if plants.fallen[p]:
			offset = minf(offset, 1.5)
		var point: Vector3 = plants.positions[p] + Vector3(.832, 0, .555) * offset
		point.x = clampf(point.x, 1, land.settings.extent - 1)
		point.z = clampf(point.z, 1, land.settings.extent - 1)
		point.y = land.height_at(point.x, point.z)
		var cover := (
			1.0
			if plants.fallen[p]
			else clampf(plant_trait.crown_radius_m * plants.size[p] / 1.5, .15, 1)
		)
		if plant_trait.growth_form in [&"shrub", &"dwarf_shrub"]:
			cover = minf(1, cover * 1.6)
		var distance: float = point.distance_to(positions[id]) / (.2 + cover)
		if _dry(point, d) and distance < score:
			best = point
			score = distance
	return best


func _home_action(id: int, dt: float, event_time: float, d: ForestAnimalDefinition) -> void:
	var direction := home_positions[id] - positions[id]
	direction.y = 0
	if direction.length() > d.bite_reach_m:
		var moved := _move(
			id, direction.normalized(), minf(direction.length(), d.movement_m_biological_s * dt)
		)
		_set_action(id, "seek_cover" if moved else "blocked", event_time)
	else:
		_set_action(id, "shelter", event_time)
		life_records[id].rested_s += dt
		fatigue[id] = maxf(0, fatigue[id] - dt / d.resting_bout_s)


func _home_has_cover(id: int) -> bool:
	if not use_home_cover_witness:
		return home_quality(id) >= .08
	var d: ForestAnimalDefinition = definitions[species[id]]
	var point := home_positions[id]
	if not _dry(point, d):
		return false
	if _home_cover_step and _home_cover_witnesses.has(id):
		var cached: Dictionary = _home_cover_witnesses[id]
		var p: int = cached.plant
		if cached.home == point and cached.position == plants.positions[p]:
			if _cover_qualifies(p, point, d):
				return true
	for p in _nearby(point, 6.0):
		if _cover_qualifies(p, point, d):
			if _home_cover_step:
				_home_cover_witnesses[id] = {"home": point, "plant": p, "position": plants.positions[p]}
			return true
	_home_cover_witnesses.erase(id)
	return false


func _cover_qualifies(p: int, point: Vector3, d: ForestAnimalDefinition) -> bool:
	var plant_trait: ForestPlantDefinition = land.settings.plants[plants.species[p]]
	var distance := Vector2(point.x, point.z).distance_to(Vector2(plants.positions[p].x, plants.positions[p].z))
	if plants.fallen[p] and plants.dead_c[p] > .01 and distance < 2.5:
		return .9 * (1 - distance / 5) >= .08
	if plants.alive[p] and plant_trait.reference_height_m * plants.size[p] >= d.cover_minimum_height_m:
		var radius := maxf(1, plant_trait.crown_radius_m * plants.size[p])
		return distance < radius + 1 and clampf(1 - distance / (radius + 1.5), 0, 1) >= .08
	return false


func home_quality(id: int) -> float:
	var d: ForestAnimalDefinition = definitions[species[id]]
	var point := home_positions[id]
	if not _dry(point, d):
		return 0.0
	var quality := 0.0
	for p in _nearby(point, 6.0):
		var plant_trait: ForestPlantDefinition = land.settings.plants[plants.species[p]]
		var distance := Vector2(point.x, point.z).distance_to(
			Vector2(plants.positions[p].x, plants.positions[p].z)
		)
		if plants.fallen[p] and plants.dead_c[p] > .01 and distance < 2.5:
			quality = maxf(quality, .9 * (1 - distance / 5))
		elif (
			plants.alive[p]
			and plant_trait.reference_height_m * plants.size[p] >= d.cover_minimum_height_m
		):
			var radius := maxf(1, plant_trait.crown_radius_m * plants.size[p])
			if distance < radius + 1:
				quality = maxf(quality, clampf(1 - distance / (radius + 1.5), 0, 1))
	return quality


func needs_weather_shelter(id: int) -> bool:
	if habitat == null:
		return false
	var d: ForestAnimalDefinition = definitions[species[id]]
	if use_native_queries:
		var local: PackedFloat64Array = habitat.weather_clouds.native.behavior_at(
			habitat.weather, positions[id], land.settings.extent
		)
		if local.size() == 2:
			return local[0] > d.shelter_wind_m_s or local[1] > d.shelter_rain_fraction
	var local: Dictionary = habitat.climate_at(positions[id])
	return (
		local.get("wind_m_s", 0.0) > d.shelter_wind_m_s
		or local.get("rain_fraction", 0.0) > d.shelter_rain_fraction
	)
