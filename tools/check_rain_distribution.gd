extends SceneTree

## Execute the production particle initializer on the GPU, including large
## emission counters, without waiting hours for a real emitter to reach them.
const COUNT := 4096
const COUNTERS := [0, 100000, 1000000, 16777216]
const OUTPUT := "res://artifacts/rain-distribution"
const LEGACY_INITIALIZER := """
float hash(float v) { return fract(sin(v * 127.1 + 311.7) * 43758.5453); }
void start() {
    float id = float(NUMBER) + float(RANDOM_SEED % 10000u);
    TRANSFORM = EMISSION_TRANSFORM;
    TRANSFORM[3].xyz += vec3(hash(id)*44.0-22.0, hash(id+7.0)*24.0-12.0,
        hash(id+19.0)*44.0-22.0);
    VELOCITY = normalize(fall_direction) * fall_speed * mix(.85,1.15,hash(id+29.0));
    CUSTOM.x = hash(id+43.0);
    COLOR = vec4(1);
}
"""


func _initialize() -> void:
	create_timer(30).timeout.connect(func(): quit(1))
	_run.call_deferred()


static func initializer_from(source: String) -> String:
	var begin := source.find("\n", source.find("uniform bool wind_ground_enabled"))
	return source.substr(begin, source.find("void process()") - begin)


func samples(
	rd: RenderingDevice, initializer: String, offset: int, seed: int
) -> PackedFloat32Array:
	var glsl := (
		"""#version 450
layout(local_size_x = 64) in;
layout(set = 0, binding = 0, std430) buffer Results { vec4 values[]; };
layout(push_constant, std430) uniform Params { uint offset; uint seed; } params;
uint NUMBER, RANDOM_SEED;
mat4 TRANSFORM, EMISSION_TRANSFORM;
vec3 VELOCITY;
vec4 CUSTOM, COLOR;
const vec3 fall_direction = vec3(.1, -1, .05);
const float fall_speed = 21.0;
"""
		+ initializer
		+ """
void main() {
    NUMBER = gl_GlobalInvocationID.x + params.offset;
    RANDOM_SEED = params.seed;
    EMISSION_TRANSFORM = mat4(1.0);
    start();
    values[gl_GlobalInvocationID.x * 2u] = vec4(TRANSFORM[3].xyz, CUSTOM.x);
    values[gl_GlobalInvocationID.x * 2u + 1u] = vec4(VELOCITY, 0);
}
"""
	)
	var shader_source := RDShaderSource.new()
	shader_source.source_compute = glsl
	var spirv := rd.shader_compile_spirv_from_source(shader_source)
	assert(spirv.compile_error_compute.is_empty(), spirv.compile_error_compute)
	var shader := rd.shader_create_from_spirv(spirv)
	var pipeline := rd.compute_pipeline_create(shader)
	var buffer := rd.storage_buffer_create(COUNT * 32)
	var uniform := RDUniform.new()
	uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
	uniform.binding = 0
	uniform.add_id(buffer)
	var bindings := rd.uniform_set_create([uniform], shader, 0)
	var list := rd.compute_list_begin()
	rd.compute_list_bind_compute_pipeline(list, pipeline)
	rd.compute_list_bind_uniform_set(list, bindings, 0)
	rd.compute_list_set_push_constant(
		list, PackedInt32Array([offset, seed, 0, 0]).to_byte_array(), 16
	)
	rd.compute_list_dispatch(list, COUNT / 64, 1, 1)
	rd.compute_list_end()
	rd.submit()
	rd.sync()
	var result := rd.buffer_get_data(buffer).to_float32_array()
	for rid in [bindings, buffer, pipeline, shader]:
		rd.free_rid(rid)
	return result


func distribution(values: PackedFloat32Array) -> Dictionary:
	var unique := {}
	var bins := PackedInt32Array()
	bins.resize(32)
	for i in COUNT:
		var point := Vector3(values[8 * i], values[8 * i + 1], values[8 * i + 2])
		unique[point] = true
		var unit := Vector4(
			point.x / 44 + .5, point.y / 24 + .5, point.z / 44 + .5, values[8 * i + 3]
		)
		for axis in 4:
			assert(unit[axis] >= 0 and unit[axis] < 1, "Spawn bounds and thinning stay valid")
			bins[axis * 8 + int(unit[axis] * 8)] += 1
		var speed := Vector3(values[8 * i + 4], values[8 * i + 5], values[8 * i + 6]).length()
		assert(speed >= 21 * .85 - .00001 and speed <= 21 * 1.15 + .00001)
	var max_bin_error := 0.0
	for count in bins:
		max_bin_error = maxf(max_bin_error, absf(float(count) / COUNT - .125))
	return {"unique_positions": unique.size(), "max_bin_fraction_error": max_bin_error}


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(OUTPUT)
	var rd := RenderingServer.create_local_rendering_device()
	assert(rd != null)
	var source := FileAccess.get_file_as_string("res://shaders/precipitation.gdshader")
	var initializer := initializer_from(source)
	var cases := []
	for seed in [0, 2913, 87234123]:
		for offset in COUNTERS:
			var result := distribution(samples(rd, initializer, offset, seed))
			assert(result.unique_positions == COUNT, "Drops must not reuse spawning positions")
			assert(result.max_bin_fraction_error < .035, "Space and thinning must stay distributed")
			result.merge({"seed": seed, "counter": offset})
			cases.append(result)
	var first := samples(rd, initializer, 100000, 2913)
	assert(first == samples(rd, initializer, 100000, 2913), "Fixed seeds reproduce exactly")
	assert(first != samples(rd, initializer, 100000, 2914), "Seed changes affect the sequence")
	var legacy := []
	for offset in [100000, 16777216]:
		var result := distribution(samples(rd, LEGACY_INITIALIZER, offset, 2913))
		result["counter"] = offset
		legacy.append(result)
	assert(legacy[-1].unique_positions < COUNT * .9, "Reject the old float-counter generator")
	var report := {
		"passed": true,
		"gpu": RenderingServer.get_video_adapter_name(),
		"samples_per_case": COUNT,
		"cases": cases,
		"legacy_control": legacy,
		"deterministic": true
	}
	FileAccess.open(OUTPUT.path_join("report.json"), FileAccess.WRITE).store_string(
		JSON.stringify(report, "\t")
	)
	print("RAIN_DISTRIBUTION_GPU ", JSON.stringify(report))
	rd.free()
	quit()
