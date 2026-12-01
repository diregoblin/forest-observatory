class_name ForestSnapshotFile
extends RefCounted

## Binary dictionary storage for whole-world and model checkpoints.
## Same-directory replacement; never deserialize executable objects.
const MAX_FILE_BYTES := 128 * 1024 * 1024


static func write(path: String, state: Dictionary) -> Error:
	var absolute := ProjectSettings.globalize_path(path)
	var staged := absolute + ".tmp"
	var file := FileAccess.open(staged, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_var(state, false)
	file.flush()
	var error := file.get_error()
	if error == OK and file.get_position() > MAX_FILE_BYTES:
		error = ERR_PARAMETER_RANGE_ERROR  # read() must accept any checkpoint we publish.
	file.close()
	if error == OK:
		error = DirAccess.rename_absolute(staged, absolute)
	if error != OK:
		DirAccess.remove_absolute(staged)
	return error


static func read(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() > MAX_FILE_BYTES:
		return {}
	var state: Variant = file.get_var(false)  # Never instantiate objects from a save.
	return state if state is Dictionary else {}
