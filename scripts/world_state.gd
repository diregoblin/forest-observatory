class_name ForestWorldState
extends RefCounted

## Versioned whole-world snapshots. Model registries share one transactional path.
const VERSION := 1


static func capture(models: Dictionary, configuration: Dictionary, scene: Dictionary) -> Dictionary:
	var snapshots := {}
	for key in models:
		snapshots[key] = models[key].snapshot()
	return {"version": VERSION, "configuration": configuration.duplicate(true),
		"models": snapshots, "scene": scene.duplicate(true)}


static func restore(models: Dictionary, configuration: Dictionary, state: Dictionary) -> bool:
	if state.get("version") != VERSION or state.get("configuration") != configuration:
		return false
	if not state.get("models") is Dictionary or not state.get("scene") is Dictionary:
		return false
	if state.models.size() != models.size():
		return false
	for key in models:
		if not state.models.get(key) is Dictionary:
			return false
	var previous := {}
	for key in models:
		previous[key] = models[key].snapshot()
	for key in models:
		if not models[key].restore(state.models[key]):
			# Some earlier models may have accepted. Restore every participant,
			# in the original dependency order, before reporting a failed load.
			for restore_key in models:
				var restored: bool = models[restore_key].restore(previous[restore_key])
				assert(restored, "Internal rollback of a valid snapshot must succeed")
			return false
	return true
