extends Control

const SCENARIOS := ["valley", "wasteland", "floodplain"]

var choice: OptionButton
var description: Label
var start_button: Button
var continue_button: Button
var scenario := "wasteland"
var loading := false


func _ready() -> void:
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
	var background := TextureRect.new()
	var source: Texture2D = load("res://art/menu/valley.png")
	var backdrop := AtlasTexture.new()
	backdrop.atlas = source
	# Keep the landscape portion of the reference capture, outside its baked HUD.
	backdrop.region = Rect2(
		0, source.get_height() * .15, source.get_width(), source.get_height() * .7
	)
	background.texture = backdrop
	background.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	background.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(background)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var shade := ColorRect.new()
	shade.color = Color(.025, .055, .04, .83)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := VBoxContainer.new()
	panel.custom_minimum_size.x = 480
	panel.add_theme_constant_override("separation", 18)
	center.add_child(panel)
	var title := Label.new()
	title.text = "Лесная обсерватория"
	title.add_theme_font_size_override("font_size", 34)
	panel.add_child(title)
	var subtitle := Label.new()
	subtitle.text = "Вода, земля и время"
	subtitle.modulate = Color(.78, .85, .70)
	panel.add_child(subtitle)
	var gap := Control.new()
	gap.custom_minimum_size.y = 20
	panel.add_child(gap)
	for id in SCENARIOS:
		choice.add_item(ForestScenarios.title(id))
	scenario = get_tree().get_meta(&"forest_last_scenario", "wasteland")
	choice.select(maxi(0, SCENARIOS.find(scenario)))
	choice.custom_minimum_size.y = 44
	choice.item_selected.connect(
		func(index: int):
			scenario = SCENARIOS[index]
			_refresh()
	)
	panel.add_child(choice)
	description.custom_minimum_size = Vector2(480, 78)
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	description.modulate = Color(.84, .88, .79)
	panel.add_child(description)
	start_button.text = "Новая игра"
	start_button.custom_minimum_size.y = 44
	start_button.pressed.connect(func(): begin(false))
	panel.add_child(start_button)
	continue_button.text = "Продолжить"
	continue_button.custom_minimum_size.y = 44
	continue_button.pressed.connect(func(): begin(true))
	panel.add_child(continue_button)
	var exit_button := Button.new()
	exit_button.text = "Выйти"
	exit_button.custom_minimum_size.y = 40
	exit_button.pressed.connect(func(): get_tree().quit())
	panel.add_child(exit_button)
	_refresh()
	for arg in OS.get_cmdline_user_args():
		if (
			arg.begins_with("--scenario=")
			and arg.trim_prefix("--scenario=") in SCENARIOS
		):
			scenario = arg.trim_prefix("--scenario=")
			begin.call_deferred(false)


func _refresh() -> void:
	description.text = (
		"Обеднённая долина с редкими островками жизни. Помоги растениям закрепиться, задержи воду и наблюдай за восстановлением."
		if scenario == "wasteland"
		else "Знакомый лес, ручей, ключ и заболоченная низина. Исследуй связи экосистемы и пробуй небольшие вмешательства."
	)
	if scenario == "floodplain":
		description.text = "Низкий лесистый берег. Оставь ручей бобрам и посмотри, куда доберётся вода."
	continue_button.disabled = not FileAccess.file_exists(ForestScenarios.save_path(scenario))


func begin(resume: bool) -> void:
	if loading:
		return
	loading = true
	get_tree().set_meta(&"forest_last_scenario", scenario)
	get_tree().set_meta(&"forest_scenario", scenario)
	get_tree().set_meta(&"forest_resume", resume)
	start_button.text = "Создаём долину…"
	start_button.disabled = true
	continue_button.disabled = true
	await get_tree().process_frame
	get_tree().change_scene_to_file("res://main.tscn")
