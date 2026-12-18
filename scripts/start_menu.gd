extends Control

const SCENARIOS := ["valley", "wasteland", "floodplain"]
const Language := preload("res://scripts/forest_language.gd")

var language_button: Button
var title: Label
var exit_button: Button
var background: TextureRect
var choice: OptionButton
var description: Label
var start_button: Button
var continue_button: Button
var scenario := "wasteland"
var loading := false


func _ready() -> void:
	Language.initialise()
	# Keep established numerical/capture fixtures on their original composition.
	var args := OS.get_cmdline_user_args()
	var scenario_arg := false
	var capture_arg := false
	for arg in args:
		scenario_arg = scenario_arg or arg.begins_with("--scenario=")
		capture_arg = capture_arg or arg.begins_with("--capture=")
	if (
		not scenario_arg
		and (DisplayServer.get_name() == "headless" or capture_arg)
		and not get_tree().has_meta(&"forest_menu_fixture")
	):
		get_tree().change_scene_to_file.call_deferred("res://main.tscn")
		return
	choice = OptionButton.new()
	description = Label.new()
	start_button = Button.new()
	continue_button = Button.new()
	Engine.max_fps = 30
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	background = TextureRect.new()
	var shade := ShaderMaterial.new()
	shade.shader = preload("res://shaders/menu_landscape.gdshader")
	background.material = shade
	background.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	background.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	background.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(background)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := VBoxContainer.new()
	panel.custom_minimum_size.x = 436
	panel.add_theme_constant_override("separation", 16)
	add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT)
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	panel.position.x = 96
	title = Label.new()
	title.add_theme_font_size_override("font_size", 56)
	title.add_theme_constant_override("line_spacing", -12)
	title.add_theme_color_override("font_color", Color("fff4d9"))
	panel.add_child(title)
	var gap := Control.new()
	gap.custom_minimum_size.y = 20
	panel.add_child(gap)
	for id in SCENARIOS:
		choice.add_item(tr(ForestScenarios.title(id)))
	scenario = get_tree().get_meta(&"forest_last_scenario", "wasteland")
	choice.select(maxi(0, SCENARIOS.find(scenario)))
	choice.custom_minimum_size.y = 54
	_style(choice, false)
	choice.add_theme_font_size_override("font_size", 23)
	choice.item_selected.connect(
		func(index: int):
			scenario = SCENARIOS[index]
			_refresh()
	)
	panel.add_child(choice)
	description.custom_minimum_size = Vector2(436, 88)
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	description.add_theme_font_size_override("font_size", 18)
	description.modulate = Color("e3e7d5")
	panel.add_child(description)
	start_button.custom_minimum_size.y = 50
	_style(start_button, true)
	start_button.pressed.connect(func(): begin(false))
	panel.add_child(start_button)
	continue_button.custom_minimum_size.y = 50
	_style(continue_button, false)
	continue_button.pressed.connect(func(): begin(true))
	panel.add_child(continue_button)
	exit_button = Button.new()
	exit_button.custom_minimum_size.y = 42
	exit_button.flat = true
	exit_button.add_theme_font_size_override("font_size", 18)
	exit_button.pressed.connect(func(): get_tree().quit())
	panel.add_child(exit_button)
	language_button = Button.new()
	_style(language_button, false)
	add_child(language_button)
	language_button.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	language_button.offset_left = -186
	language_button.offset_right = -44
	language_button.offset_top = 36
	language_button.offset_bottom = 82
	language_button.pressed.connect(_switch_language)
	_refresh_labels()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--scenario=") and arg.trim_prefix("--scenario=") in SCENARIOS:
			scenario = arg.trim_prefix("--scenario=")
			begin.call_deferred(false)


func _switch_language() -> void:
	Language.select("ru" if Language.current == "en" else "en", true)
	_refresh_labels()


func _refresh_labels() -> void:
	# Changing project application/name would also move the user's saves.
	get_window().title = tr("Лесная\nобсерватория").replace("\n", " ")
	language_button.text = "Русский" if Language.current == "en" else "English"
	title.text = tr("Лесная\nобсерватория")
	start_button.text = tr("Новая игра")
	continue_button.text = tr("Продолжить")
	exit_button.text = tr("Выйти")
	for i in SCENARIOS.size():
		choice.set_item_text(i, tr(ForestScenarios.title(SCENARIOS[i])))
	_refresh()


static func _style(button: Button, primary: bool) -> void:
	var base := StyleBoxFlat.new()
	base.bg_color = Color("e3dfa6") if primary else Color("203c35dd")
	base.set_corner_radius_all(5)
	base.content_margin_left = 18
	base.content_margin_right = 18
	var hover := base.duplicate()
	hover.bg_color = Color("fff2bd") if primary else Color("385849")
	var pressed := base.duplicate()
	pressed.bg_color = Color("c2c993") if primary else Color("142c25")
	var disabled := base.duplicate()
	disabled.bg_color = Color("19312c99")
	button.add_theme_stylebox_override("normal", base)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", pressed)
	button.add_theme_stylebox_override("disabled", disabled)
	button.add_theme_font_size_override("font_size", 19)
	for key in [
		"font_color",
		"font_hover_color",
		"font_pressed_color",
		"font_focus_color",
		"font_hover_pressed_color"
	]:
		button.add_theme_color_override(key, Color("172c25") if primary else Color("fff9e7"))


func _refresh() -> void:
	background.texture = load("res://art/menu/%s.png" % scenario)
	description.text = tr(
		{
			"wasteland":
			"На открытых склонах почти не осталось леса. Задержи воду и помоги первым растениям прижиться.",
			"valley":
			"Пройдись от ключа в овраге до низинного болота. Посмотри, как меняется лес в разные сезоны.",
			"floodplain":
			"На низком берегу поселилась семья бобров. Проследи, куда пойдёт вода, когда они перегородят ручей.",
		}[scenario]
	)
	continue_button.disabled = not FileAccess.file_exists(ForestScenarios.save_path(scenario))


func begin(resume: bool) -> void:
	if loading:
		return
	loading = true
	choice.disabled = true
	language_button.disabled = true
	get_tree().set_meta(&"forest_last_scenario", scenario)
	get_tree().set_meta(&"forest_scenario", scenario)
	get_tree().set_meta(&"forest_resume", resume)
	start_button.text = tr("Создаём долину…")
	start_button.disabled = true
	continue_button.disabled = true
	await get_tree().process_frame
	get_tree().change_scene_to_file("res://main.tscn")
