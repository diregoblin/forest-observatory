extends Node3D

## Listener mix. Read only submitted images, camera, marker and wind.
## All envelopes use presentation seconds even on slow model ticks.
const STEPS := {
	"litter": [preload("res://art/sound/litter0.wav"), preload("res://art/sound/litter1.wav")],
	"snow": [preload("res://art/sound/snow0.wav"), preload("res://art/sound/snow1.wav")],
	"wade": [preload("res://art/sound/wade0.wav"), preload("res://art/sound/wade1.wav")],
}
var brook := AudioStreamPlayer3D.new()
var speaker := AudioStreamPlayer3D.new()
var rush := AudioStreamPlayer.new()
var rain := AudioStreamPlayer.new()
var leaves := AudioStreamPlayer.new()
var steps: Array[AudioStreamPlayer] = [AudioStreamPlayer.new(), AudioStreamPlayer.new()]
var observer: ForestObserverCamera
var surface: ForestWaterView
var wind: ForestWindField
var step_count := 0
var last_medium := ""
var stride := 0.0
var current := Vector3.ZERO
var sample_in := 0.0
var rain_amount := 0.0
var snow_m := 0.0
var frozen := false
var playback := false


func configure(
	camera: ForestObserverCamera, water: ForestWaterView, field: ForestWindField, audible: bool
) -> void:
	# A headless model check may construct and unload a world without a
	# single audio mix callback. Still calculate the identical listener mix.
	playback = audible
	observer = camera
	surface = water
	wind = field
	observer.walked.connect(_walked)
	observer.walking_changed.connect(func(_walking: bool): stride = 0.0)
	brook.stream = preload("res://art/sound/brook.ogg")
	# Distance falloff was already integrated over the river. Use 3D for pan.
	brook.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
	brook.attenuation_filter_db = 0.0
	speaker.stream = brook.stream
	speaker.unit_size = 4
	speaker.max_distance = ForestWatershed.BEAVER_HEARING_M
	speaker.pitch_scale = 1.09
	speaker.max_db = -9
	rush.stream = preload("res://art/sound/rush.ogg")
	rain.stream = preload("res://art/sound/rain.ogg")
	leaves.stream = preload("res://art/sound/leaves.ogg")
	for voice in [brook, rush, rain, leaves, speaker]:
		add_child(voice)
		voice.volume_db = -80
		if playback:
			voice.play(4.1 if voice == speaker else 0.0)
	for voice in steps:
		add_child(voice)


func reset() -> void:
	current = Vector3.ZERO
	sample_in = 0.0
	stride = 0.0
	last_medium = ""
	for voice in steps:
		voice.stop()
	for voice in [brook, rush, rain, leaves, speaker]:
		voice.volume_db = -80
	surface.clear_wakes()


func _walked(point: Vector3, distance: float, fast: bool) -> void:
	if frozen:
		return
	stride += distance
	var length_m := 1.24 if fast else .79
	if stride < length_m:
		return
	stride -= length_m
	var stage := surface.display_stage_at(point)
	var wet := stage.y > .001 and stage.x - point.y > .035
	last_medium = "wade" if wet else ("snow" if snow_m > .001 else "litter")
	var side := step_count % 2
	var voice := steps[side]
	voice.stream = STEPS[last_medium][side]
	voice.pitch_scale = 1.0 + .055 * sin(float(step_count) * 4.73)
	voice.volume_db = (-16 if fast else -20) + (1 if wet else 0)
	if playback:
		voice.play()
	if wet:
		surface.wake(point)
	step_count += 1


static func _fade(voice: Node, target: float, blend: float) -> void:
	var gain := lerpf(db_to_linear(voice.volume_db), target, blend)
	voice.volume_db = linear_to_db(maxf(.0001, gain))


func update(dt: float, pause: bool, liquid: Image, snow: float, marker: Label3D) -> void:
	if pause != frozen:
		frozen = pause
		for voice in [brook, rush, rain, leaves, speaker, steps[0], steps[1]]:
			voice.stream_paused = frozen
	if frozen:
		return
	snow_m = snow
	var ear := observer.global_position
	var uv := Vector2(ear.x, ear.z) / surface.display_extent
	sample_in -= dt
	if sample_in <= 0:
		current = surface.river.listen(ear, surface.bed_image, surface.current_image)
		sample_in = .075
	var blend := 1.0 - exp(-dt / .24)
	var strength := sqrt(current.y / (.035 + current.y))
	var delta := Vector3(current.x, -1.7, current.z)
	brook.global_position = ear + (brook.global_position - ear).limit_length(12).lerp(delta, blend)
	_fade(brook, .18 * strength, blend)
	_fade(rush, .185 * strength * strength, blend)
	if marker.visible:
		speaker.global_position = marker.global_position
	_fade(speaker, .21 if marker.visible else 0.0, blend)
	rain_amount = clampf(ForestWindField.bilinear(liquid, uv).x, 0.0, 1.0)
	var canopy := ForestWindField.bilinear(wind.shelter, uv)
	var cover := clampf((1.0 - canopy.x) * 1.6, 0.0, 1.0)
	var upper_wind := wind.sample_at(uv * wind.extent, canopy.y).length()
	var ground := observer.ground_at(ear)
	var proximity := 1.0 - smoothstep(3.0, 24.0, ear.y - ground - canopy.y)
	_fade(leaves, .14 * proximity * cover * minf(1, upper_wind / 5.5 + .6 * rain_amount), blend)
	_fade(rain, .19 * sqrt(rain_amount) * (.45 + .55 * proximity), blend)
