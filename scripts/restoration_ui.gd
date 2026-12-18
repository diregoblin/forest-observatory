class_name ForestRestorationUI
extends CanvasLayer

signal next_season_requested
signal cancel_season_requested
var tool := "observe"
var species := "birch"
var tools := OptionButton.new()
var species_selector := OptionButton.new()
var season_button := Button.new()
var progress := ProgressBar.new()
var progress_label := Label.new()
var cancel_button := Button.new()
var field_bar := HBoxContainer.new()
var time_bar := HBoxContainer.new()
var model: ForestRestoration
var pause_menu_open := false
var in_timelapse := false


func configure(world) -> void:
	model = world.restoration
	layer = 2
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	var margin := MarginContainer.new()
	root.add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	margin.offset_left = 28
	margin.offset_right = -28
	margin.offset_top = -118
	margin.offset_bottom = -78
	var box := VBoxContainer.new()
	margin.add_child(box)
	box.add_child(field_bar)
	field_bar.add_theme_constant_override("separation", 10)
	for title in [
		tr("Наблюдать"),
		tr("Посадить"),
		tr("Укрыть органикой"),
		tr("Собрать опад"),
		tr("Поставить преграду"),
		tr("Убрать преграду")
	]:
		tools.add_item(title)
	tools.custom_minimum_size = Vector2(215, 36)
	tools.item_selected.connect(
		func(index: int):
			tool = ["observe", "plant", "mulch", "collect", "barrier", "remove_barrier"][index]
			refresh()
	)
	tools.tooltip_text = tr("Выбери работу и нажми на землю рядом с собой. ПКМ — осмотреться.")
	field_bar.add_child(tools)
	species_selector.custom_minimum_size = Vector2(280, 36)
	species_selector.item_selected.connect(
		func(index: int): species = species_selector.get_item_metadata(index)
	)
	field_bar.add_child(species_selector)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	field_bar.add_child(spacer)
	season_button.text = tr("До следующего сезона")
	season_button.custom_minimum_size = Vector2(235, 36)
	season_button.pressed.connect(func(): next_season_requested.emit())
	field_bar.add_child(season_button)
	box.add_child(time_bar)
	time_bar.add_theme_constant_override("separation", 16)
	progress_label.custom_minimum_size.x = 210
	time_bar.add_child(progress_label)
	progress.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	time_bar.add_child(progress)
	cancel_button.text = tr("Вернуться к прогулке")
	cancel_button.pressed.connect(func(): cancel_season_requested.emit())
	time_bar.add_child(cancel_button)
	world.hud.options_toggled.connect(
		func(open: bool):
			pause_menu_open = open
			root.visible = not open
	)
	refresh()


func refresh() -> void:
	var selected := species
	species_selector.clear()
	for id in model.supplies:
		var d: ForestPlantDefinition = model.plants.land.settings.plants[model.definition(id)]
		var index := species_selector.item_count
		species_selector.add_item("%s · %d" % [tr(d.display_name), model.supplies[id]])
		species_selector.set_item_metadata(index, id)
		if id == selected:
			species_selector.select(index)
	species_selector.visible = tool == "plant"
	field_bar.visible = not in_timelapse
	time_bar.visible = in_timelapse
	tools.set_item_text(2, tr("Укрыть органикой"))


func set_timelapse(active: bool, completed := 0.0) -> void:
	in_timelapse = active
	progress.value = completed * 100
	progress_label.text = tr("Смена сезона · %d%%") % roundi(completed * 100)
	field_bar.visible = not active
	time_bar.visible = active


func blocks_camera() -> bool:
	return in_timelapse or tools.get_popup().visible or species_selector.get_popup().visible
