class_name ForestScenarios
extends RefCounted


static func settings() -> ForestSettings:
	var config: ForestSettings = load("res://data/forest.tres").duplicate(true)
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or not tree.has_meta(&"forest_scenario"):
		return config
	config.scenario_id = tree.get_meta(&"forest_scenario")
	config.restoration_enabled = true
	config.wetland_enabled = true
	if config.scenario_id == "floodplain":
		# A small tributary through wooded terraces and resistant narrows.
		# Same solver, source accounting, animals and soil as the valley.
		config.floodplain_terraces = true
		config.wetland_enabled = false
		config.spring_enabled = false
		config.extent = 128.0
		config.terrain_resolution = 256
		config.fungi_resolution = 64  # Keep the three 0.25 m fine-soil plots disjoint.
		config.water_resolution = 64
		config.initial_channel_depth_m = .30
		config.initial_channel_half_width_m = 5.0
		config.headwater_length = 4.0
		config.headwater_width = 4.0
		config.headwater_m3_s = .42
		# Narrow watercourse, so flood-tolerant species can colonize the
		# bank at shorter offsets than in the broad valley; clone scenario
		# traits instead of mutating cached shared plant resources.
		for i in config.plants.size():
			var original: ForestPlantDefinition = config.plants[i]
			if original.flood_depth_m >= .30:
				var riparian: ForestPlantDefinition = original.duplicate()
				riparian.minimum_channel_distance = minf(riparian.minimum_channel_distance, 3.0)
				config.plants[i] = riparian
		config.tree_attempts = 680
		config.grass_attempts = 1600
	# Separate starting landscape; climate remains temperate and permits forest.
	if config.scenario_id == "wasteland":
		config.seed = 41873
		config.initial_fallen_fraction = 0
	config.plants.append(load("res://data/plants/tussock_sedge.tres"))
	config.plants.append(load("res://data/plants/common_reed.tres"))
	return config


static func title(id: String) -> String:
	if id == "floodplain":
		return "Лесная пойма"
	return "Запустение" if id == "wasteland" else "Тихая долина"


static func save_path(id: String) -> String:
	return "user://restoration-%s-v1.bin" % id
