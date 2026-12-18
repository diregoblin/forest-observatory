class_name ForestTerrainView
extends Terrain3D

var original_ground := PackedFloat64Array()
var ground_image: Image
var shelter_clearance: ImageTexture
var traffic_texture: ImageTexture
var rooting_texture: ImageTexture
var understory_previous: ImageTexture
var understory_current: ImageTexture
var ecology_previous: ImageTexture
var ecology_current: ImageTexture
var ecology_display_s := 1.0
var ground_greenness := -1.0
var bank_relief_enabled := false
var bank_water_view: ForestWaterView
const BANK_MAX_OFFSET_M := .04


func configure_bank_display(water_view: ForestWaterView) -> void:
	# Read submitted display textures only, including while the model worker runs.
	bank_water_view = water_view
	var display := water_view.material_override
	material.set_shader_param("bank_water_current", water_view.depth_texture)
	material.set_shader_param("bank_water_previous", water_view.previous_texture)
	material.set_shader_param("bank_bed", display.get_shader_parameter("bed_map"))
	material.set_shader_param("shore_enabled", true)
	sync_bank_water()


func set_bank_relief_enabled(enabled: bool) -> void:
	if bank_relief_enabled == enabled:
		return
	bank_relief_enabled = enabled
	material.set_shader_param("bank_relief_enabled", enabled)
	# Native tessellation is global even though displacement is masked. Keep this
	# an explicit quality option, never rebuild clipmaps when crossing a sand patch.
	tessellation_level = 2 if enabled else 0
	displacement_scale = BANK_MAX_OFFSET_M
	if enabled:
		sync_bank_water()
		# Buffer uniforms/shaders alone do not invalidate a stationary native cache.
		snap()


func sync_bank_water() -> void:
	if bank_water_view == null:
		return
	var display := bank_water_view.material_override
	material.set_shader_param("bank_water_blend", display.get_shader_parameter("display_alpha"))


func set_surface_season(climate: Dictionary) -> void:
	var greenness := clampf((float(climate.get("temperature_c", 12)) + 4.0) / 18.0, 0, 1)
	if not is_equal_approx(greenness, ground_greenness):
		ground_greenness = greenness
		material.set_shader_param("ground_greenness", greenness)


func configure(land: ForestLandscape, camera: Camera3D) -> void:
	var settings := land.settings
	var terrain := self
	terrain.name = "Terrain3D"
	terrain.region_size = 256
	terrain.vertex_spacing = settings.extent / settings.terrain_resolution
	terrain.mesh_size = 32
	terrain.mesh_lods = 6
	# The optional bank-quality setting enables only near native tessellation.
	terrain.tessellation_level = 0
	terrain.collision_mode = 0
	# A heightfield represents solid earth, not a one-sided sheet at grazing light.
	terrain.cast_shadows = RenderingServer.SHADOW_CASTING_SETTING_DOUBLE_SIDED
	terrain.set_camera(camera)
	var h := Image.create(
		settings.terrain_resolution, settings.terrain_resolution, false, Image.FORMAT_RF
	)
	original_ground.resize(settings.terrain_resolution * settings.terrain_resolution)
	var color := Image.create(
		settings.terrain_resolution, settings.terrain_resolution, false, Image.FORMAT_RGBA8
	)
	for z in settings.terrain_resolution:
		for x in settings.terrain_resolution:
			original_ground[z * settings.terrain_resolution + x] = land.height_at(
				x * terrain.vertex_spacing, z * terrain.vertex_spacing
			)
			h.set_pixel(
				x,
				z,
				Color(land.height_at(x * terrain.vertex_spacing, z * terrain.vertex_spacing), 0, 0)
			)
			color.set_pixel(
				x, z, land.ground_color(x * terrain.vertex_spacing, z * terrain.vertex_spacing)
			)
	var banks := Image.create(
		settings.terrain_resolution, settings.terrain_resolution, false, Image.FORMAT_RF
	)
	for z in settings.terrain_resolution:
		for x in settings.terrain_resolution:
			banks.set_pixel(
				x,
				z,
				Color(
					land.bank_exposure(x * terrain.vertex_spacing, z * terrain.vertex_spacing), 0, 0
				)
			)
	var texture := Terrain3DTextureAsset.new()
	texture.set_asset_name("Лесная почва")
	var tex := Image.create(128, 128, true, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 47
	for y in 128:
		for x in 128:
			var value := rng.randf_range(.7, 1.0)
			tex.set_pixel(x, y, Color(value, value, value, .5))
	tex.generate_mipmaps()
	texture.albedo_texture = ImageTexture.create_from_image(tex)
	var normals := Image.create(4, 4, false, Image.FORMAT_RGBA8)
	normals.fill(Color(.5, .5, 1.0, .9))
	normals.generate_mipmaps()
	texture.normal_texture = ImageTexture.create_from_image(normals)
	texture.uv_scale = .25
	terrain.assets.set_texture_asset(0, texture)
	terrain.data.import_images([h, null, color], Vector3.ZERO, 0.0, 1.0)
	terrain.material.world_background = 0
	terrain.material.shader_override = load("res://shaders/soil_ecology.gdshader")
	terrain.material.shader_override_enabled = true
	terrain.material.buffer_shader_override = load("res://shaders/bank_buffer.gdshader")
	terrain.material.buffer_shader_override_enabled = true
	terrain.material.set_shader_param("ecology_extent", settings.extent)
	terrain.material.set_shader_param("bank_exposure_map", ImageTexture.create_from_image(banks))
	# Shared, CPU-baked micro-turf: two mipmapped maps, no grass mesh instances
	# or authoritative ecology changes. The mask remains in the terrain shader.
	terrain.material.set_shader_param(
		"turf_albedo_height", load("res://art/ground-turf/albedo-height.png")
	)
	terrain.material.set_shader_param(
		"turf_normal_roughness_ao", load("res://art/ground-turf/normal-roughness-ao.png")
	)
	terrain.material.set_shader_param("turf_enabled", true)
	# Static site/substrate mask shared with initial plant communities. This is
	# visual substrate, not a new hydrological soil-texture constitutive model.
	var n := settings.water_resolution
	var mask := Image.create(n, n, false, Image.FORMAT_RGBAF)
	for z in n:
		for x in n:
			var site := land.habitat_at(
				(x + .5) * settings.extent / n, (z + .5) * settings.extent / n
			)
			mask.set_pixel(x, z, Color(site.x, site.y, site.z, site.w))
	terrain.material.set_shader_param("habitat_map", ImageTexture.create_from_image(mask))
	# This scene has one terrain texture; never blend with an unassigned layer.
	terrain.material.set_shader_param("auto_overlay_texture", 0)


func refresh_ecology(soil: ForestSoil, water: ForestWatershed, cover: ForestGroundcover) -> void:
	var structure := Image.create_from_data(
		cover.STRUCTURE_N,
		cover.STRUCTURE_N,
		false,
		Image.FORMAT_RGBAF,
		cover.structure.to_byte_array()
	)
	if understory_current == null:
		understory_current = ImageTexture.create_from_image(structure)
		understory_previous = ImageTexture.create_from_image(structure)
	else:
		var spare := understory_previous
		understory_previous = understory_current
		understory_current = spare
		understory_current.update(structure)
	var values: PackedFloat64Array = soil.native.surface_fields(water.soil, cover.biomass)
	var image := ForestFieldTexture.rgba_image(values, water.resolution)
	if ecology_current == null:
		ecology_current = ImageTexture.create_from_image(image)
		ecology_previous = ImageTexture.create_from_image(image)
	else:
		var spare := ecology_previous
		ecology_previous = ecology_current
		ecology_current = spare
		ecology_current.update(image)
	ecology_display_s = 0
	material.set_shader_param("ecology_previous", ecology_previous)
	material.set_shader_param("ecology_current", ecology_current)
	material.set_shader_param("ecology_enabled", true)
	material.set_shader_param("ecology_blend", 0.0)


func advance_ecology_display(dt: float) -> void:
	sync_bank_water()
	ecology_display_s = minf(1, ecology_display_s + dt)
	material.set_shader_param("ecology_blend", ecology_display_s)


func set_soil_layer(texture: ImageTexture, enabled: bool) -> void:
	if texture != null:
		material.set_shader_param("soil_layer_map", texture)
	material.set_shader_param("soil_layer_enabled", enabled)


func refresh_traffic(habitat: ForestHabitat) -> void:
	# Fine presentation-only clearance around committed home sites. This removes
	# decorative turf from the entrance; plant stocks and terrain remain intact.
	const N := 1024
	var clearance := Image.create(N, N, false, Image.FORMAT_RF)
	var pixel_m := habitat.plants.land.settings.extent / N
	for id in habitat.animals.species.size():
		var d: ForestAnimalDefinition = habitat.animals.definitions[habitat.animals.species[id]]
		var home := habitat.animals.home_positions[id]
		if (
			not habitat.animals.alive[id]
			or d.flight_height_m > 0
			or not habitat.animals._dry(home, d)
		):
			continue
		var radius := d.shelter_radius_m * 1.6 + .35
		var center := Vector2(home.x, home.z) / pixel_m
		var span := ceili((radius + .5) / pixel_m)
		for z in range(maxi(0, int(center.y) - span), mini(N, int(center.y) + span + 1)):
			for x in range(maxi(0, int(center.x) - span), mini(N, int(center.x) + span + 1)):
				var distance := (Vector2(x + .5, z + .5) - center).length() * pixel_m
				var value := 1.0 - smoothstep(radius * .7, radius + .3, distance)
				clearance.set_pixel(x, z, Color(maxf(value, clearance.get_pixel(x, z).r), 0, 0))
	if shelter_clearance == null:
		shelter_clearance = ImageTexture.create_from_image(clearance)
	else:
		shelter_clearance.update(clearance)
	var image := ForestFieldTexture.image(habitat.traffic, habitat.water.resolution)
	if traffic_texture == null:
		traffic_texture = ImageTexture.create_from_image(image)
	else:
		traffic_texture.update(image)
	material.set_shader_param("traffic_map", traffic_texture)
	material.set_shader_param("traffic_enabled", true)
	var rooted := ForestFieldTexture.image(habitat.rooting, habitat.water.resolution)
	if rooting_texture == null:
		rooting_texture = ImageTexture.create_from_image(rooted)
	else:
		rooting_texture.update(rooted)
	material.set_shader_param("rooting_map", rooting_texture)


func refresh_ground(land: ForestLandscape) -> void:
	if land.surface_delta.is_empty():
		return
	var heights := ForestHydroNative.resample_ground(
		original_ground,
		land.surface_delta,
		land.settings.water_resolution,
		land.settings.terrain_resolution
	)
	ground_image = ForestFieldTexture.image(heights, land.settings.terrain_resolution)
	data.import_images([ground_image, null, null], Vector3.ZERO, 0.0, 1.0)
