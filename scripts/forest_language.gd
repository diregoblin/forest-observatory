extends RefCounted

## Only the UI selects a language. Direct numerical scripts do not load
## preferences or register translations. Save files keep their original IDs.
const FILE := "user://forest-language.cfg"
const ENGLISH := preload("res://i18n/en.po")
static var current := ""


static func initialise() -> void:
	if not current.is_empty():
		return
	var code := "ru" if OS.get_locale_language() == "ru" else "en"
	var fixture := DisplayServer.get_name() == "headless"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capture="):
			fixture = true
	var config := ConfigFile.new()
	if fixture:
		code = "ru"
	elif config.load(FILE) == OK:
		code = config.get_value("ui", "language", code)
	for arg in OS.get_cmdline_user_args():
		if arg in ["--language=ru", "--language=en"]:
			code = arg.trim_prefix("--language=")
	select(code)


static func select(code: String, remember := false) -> void:
	if current == "en":
		TranslationServer.remove_translation(ENGLISH)
	current = "en" if code == "en" else "ru"
	if current == "en":
		TranslationServer.add_translation(ENGLISH)
	TranslationServer.set_locale(current)
	if remember:
		var config := ConfigFile.new()
		config.set_value("ui", "language", current)
		if config.save(FILE) != OK:
			push_warning("Unable to save the language preference.")
