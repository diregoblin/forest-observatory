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
	# Separate starting landscape; climate remains temperate and permits forest.
	if config.scenario_id == "wasteland":
		config.seed = 41873
		config.initial_fallen_fraction = 0
	config.plants.append(load("res://data/plants/tussock_sedge.tres"))
	config.plants.append(load("res://data/plants/common_reed.tres"))
	return config


static func title(id: String) -> String:
	return "Запустение" if id == "wasteland" else "Тихая долина"


static func save_path(id: String) -> String:
	return "user://restoration-%s-v1.bin" % id
