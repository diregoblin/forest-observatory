shader_type particles;
render_mode disable_velocity;
uniform sampler2D rain_mask : filter_linear, repeat_disable;
uniform bool spatial_rain = false;
uniform float world_extent = 512.0;
uniform float fall_speed = 21.0;
uniform vec3 fall_direction = vec3(.1,-1,.05);
#include "res://shaders/forest_wind.gdshaderinc"
uniform sampler2D wind_ground : filter_linear, repeat_disable;
uniform bool wind_ground_enabled = false;
// PCG keeps emission counters integer: sin(float(NUMBER) * ...) loses
// precision on the GPU and collapses later drops into repeated positions.
float drop_random(inout uint state) {
	state = state * 747796405u + 2891336453u;
	uint word = ((state >> ((state >> 28u) + 4u)) ^ state) * 277803737u;
	return float(((word >> 22u) ^ word) >> 8u) * (1.0 / 16777216.0);
}
void start() {
	uint state = NUMBER ^ RANDOM_SEED;
	float x = drop_random(state);
	float y = drop_random(state);
	float z = drop_random(state);
	TRANSFORM = EMISSION_TRANSFORM;
	TRANSFORM[3].xyz += vec3(x*44.0-22.0, y*24.0-12.0, z*44.0-22.0);
	VELOCITY = normalize(fall_direction) * fall_speed * mix(.85,1.15,drop_random(state));
	CUSTOM.x = drop_random(state);
	COLOR = vec4(1);
}
void process() {
	if (spatial_wind_enabled) {
		vec3 p = TRANSFORM[3].xyz;
		float ground = wind_ground_enabled ? textureLod(wind_ground,clamp(p.xz/world_extent,vec2(0),vec2(1)),0.0).r : 0.0;
		vec2 wind = forest_wind_velocity(p,max(0.0,p.y-ground)) * 3.0;
		// Drops approach the local air velocity smoothly. Vertical fall remains
		// prescribed; this does not alter the model's surface precipitation.
		VELOCITY.xz = mix(VELOCITY.xz, wind, 1.0-exp(-DELTA*5.0));
	}
	TRANSFORM[3].xyz += VELOCITY * DELTA;
	vec2 uv = TRANSFORM[3].xz / world_extent;
	float weight = 1.0;
	if (spatial_rain) {
		weight = texture(rain_mask, clamp(uv,vec2(0),vec2(1))).r;
		weight *= float(all(greaterThanEqual(uv,vec2(0))) && all(lessThanEqual(uv,vec2(1))));
	}
	// Stable per-drop thinning displays the submitted model intensity.
	COLOR.a = step(CUSTOM.x, weight) * step(.0001,weight);
}
