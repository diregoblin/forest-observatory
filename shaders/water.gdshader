shader_type spatial;
#include "res://shaders/wind_velocity.gdshaderinc"
uniform vec2 ripple_offset_m = vec2(0);
uniform float ripple_time_s = 0.0;
const int WAKE_COUNT = 12;
uniform vec3 wakes[WAKE_COUNT];
uniform float rainfall = 0.0;
uniform sampler2D rain_mask : filter_linear, repeat_disable;
uniform bool spatial_rain = false;
uniform float weather_time = 0.0;
render_mode cull_disabled;
varying vec3 world_pos;
uniform sampler2D flow_map : filter_linear, repeat_disable;
uniform sampler2D previous_flow_map : filter_linear, repeat_disable;
uniform sampler2D depth_map : filter_linear, repeat_disable;
uniform sampler2D previous_depth_map : filter_linear, repeat_disable;
uniform sampler2D bed_map : filter_linear, repeat_disable;
uniform sampler2D ground_map : filter_linear, repeat_disable;
uniform float display_alpha = 1.0;
uniform float world_extent = 512.0;

// Presentation-only randomness: stable world cells, no frame/model RNG.
vec3 water_hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * vec3(.1031, .1030, .0973));
	q += dot(q, q.yxz + 33.33);
	return fract((q.xxy + q.yzz) * q.zyx);
}
vec3 water_field(vec2 p) {
	vec2 cell = floor(p);
	vec2 f = fract(p);
	vec2 u = f*f*(3.0-2.0*f);
	vec2 du = 6.0*f*(1.0-f);
	float a = water_hash(cell).x;
	float b = water_hash(cell+vec2(1,0)).x;
	float c = water_hash(cell+vec2(0,1)).x;
	float d = water_hash(cell+vec2(1,1)).x;
	return vec3(mix(b-a,d-c,u.y)*du.x, mix(c-a,d-b,u.x)*du.y,
		mix(mix(a,b,u.x),mix(c,d,u.x),u.y));
}

// A birth, growth and fade per hit, independently phased and re-jittered on
// each cycle. Neighbour cells keep expanding rings continuous across borders.
vec3 rain_detail(vec2 p, float footprint) {
	vec2 cell = floor(p / 1.1);
	vec2 slope = vec2(0);
	float rings = 0.0;
	for (int j = -1; j <= 1; j++) {
		for (int i = -1; i <= 1; i++) {
			vec2 id = cell + vec2(float(i),float(j));
			float clock = weather_time * .7 + water_hash(id + 17.3).z;
			float age = fract(clock);
			vec3 hit = water_hash(id + floor(clock) * vec2(17.17,91.71));
			vec2 delta = p - (id + .05 + hit.xy * .9) * 1.1;
			float distance_to_hit = length(delta);
			float radius = .03 + age * .48;
			float x = (distance_to_hit-radius) / max(.035, footprint*.75);
			float envelope = smoothstep(0.0,.08,age) * (1.0-smoothstep(.5,1.0,age));
			envelope *= step(hit.z,.65);
			float ring = exp(-x*x) * envelope;
			rings += ring;
			slope += delta / max(distance_to_hit,.001) * (-x * ring);
		}
	}
	return vec3(slope, rings);
}

#include "res://shaders/shore_stage.gdshaderinc"
vec2 stage_at(vec2 p) {
	return shore_stage(p / world_extent, previous_depth_map, depth_map, bed_map, display_alpha);
}
float ground_at(vec2 p) {
	vec2 size = vec2(textureSize(ground_map, 0));
	return textureLod(ground_map, p / world_extent + 0.5/size, 0.0).r;
}
void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec2 stage = stage_at(world_pos.xz);
	VERTEX.y = (stage.y > 0.00001 ? stage.x : ground_at(world_pos.xz)) + .045;
	world_pos.y = VERTEX.y;
}
// Two half-cycle-offset travel phases. A patch fades out before its UVs
// reset, so the flow never stretches the texture indefinitely on a bend.
vec3 stream_patch(vec2 p, vec2 drift, float phase) {
	vec2 q = p - drift * (phase - .5) * 1.9;
	vec3 a = water_field(q * 2.3);
	vec3 b = water_field(q * 5.4 + a.z * .58);
	return vec3(a.xy * .55 + b.xy * .45, a.z * .52 + b.z * .48);
}

void fragment() {
	vec2 stage = stage_at(world_pos.xz);
	float depth = stage.x - ground_at(world_pos.xz);
	if (stage.y < 0.001 || depth < 0.035) discard;
	vec2 p = world_pos.xz;
	float footprint = max(length(dFdx(p)), length(dFdy(p)));
	// Advected, rotated noise gradients instead of infinite sine wave fronts.
	// Three unequal scales prevent either parallel bands or a square lattice.
	vec2 velocity = forest_spatial_wind_velocity(world_pos,.1);
	float speed = length(velocity);
	vec2 direction = speed > .01 ? velocity/speed : vec2(1,0);
	vec2 across = vec2(-direction.y,direction.x);
	vec2 advected = p-ripple_offset_m*.18;
	// Longer crests across local wind; travelling gusts modulate their strength.
	p = vec2(dot(advected,direction)*1.5,dot(advected,across)*.65);
	float amplitude = .08+.92*smoothstep(.1,8.0,speed);
	mat2 rotation = mat2(vec2(.8,.6),vec2(-.6,.8));
	vec3 coarse = water_field(p*.65 + ripple_time_s*vec2(.17,-.12));
	vec3 medium = water_field(rotation*p*1.31 + vec2(29.4,-13.7)
		+ ripple_time_s*vec2(-.11,.15));
	vec3 fine = water_field(rotation*rotation*p*2.73 + vec2(-7.6,41.3)
		+ ripple_time_s*vec2(.13,.08));
	// Fade frequencies as their cells approach the artistic pixel footprint.
	vec3 resolved = vec3(1.0) - smoothstep(vec3(.25),vec3(.85),footprint*vec3(.65,1.31,2.73));
	vec3 weights = vec3(.5,.32,.18) * resolved;
	float ripple = amplitude*dot(vec3(coarse.z,medium.z,fine.z)*2.0-1.0, weights);
	vec2 wind_slope = (coarse.xy*weights.x + transpose(rotation)*medium.xy*weights.y
		+ transpose(rotation*rotation)*fine.xy*weights.z)*amplitude;
	vec2 slope = direction*wind_slope.x*1.5 + across*wind_slope.y*.65;
	vec3 rain = vec3(0);
	float local_rain = rainfall;
	if (spatial_rain) { local_rain = texture(rain_mask, world_pos.xz / world_extent).r; }
	float rain_visibility = local_rain * (1.0-smoothstep(.035,.14,footprint));
	if (rain_visibility > .001) { rain = rain_detail(world_pos.xz, footprint) * rain_visibility; }
	vec2 uv = world_pos.xz / world_extent;
	vec4 flow = mix(texture(previous_flow_map, uv), texture(flow_map, uv), display_alpha);
	float current = smoothstep(.02, .75, length(flow.xy));
	float energy = smoothstep(.00012, .018, flow.b + flow.a);
	float near = 1.0 - smoothstep(.06, .29, footprint);
	float white = 0.0;
	float gravel = 0.0;
	if (near > .001) {
		float phase = fract(ripple_time_s / 1.9);
		vec3 eddy = mix(stream_patch(world_pos.xz, flow.xy, phase),
			stream_patch(world_pos.xz, flow.xy, fract(phase + .5)), abs(2.0 * phase - 1.0));
		slope += eddy.xy * current * near * .65;
		// Broken ribbons of froth; never light up a stagnant pond.
		float edge = 1.0 - smoothstep(.035, .14, depth);
		white = near * smoothstep(.65, .78, eddy.z) * (energy + current * edge * .55);
		gravel = near * (water_field(world_pos.xz * 6.8).z - .5);
	}
	// Short lived paired wavelets where the observer actually waded.
	if (near > .001 && ripple_time_s - wakes[WAKE_COUNT-1].z < 1.4) {
		for (int i = 0; i < WAKE_COUNT; i++) {
			float age = ripple_time_s - wakes[i].z;
			if (age <= 0.0 || age >= 1.4) continue;
			vec2 v = world_pos.xz - wakes[i].xy - flow.xy * age * .45;
			float r = length(v) + .035 * ripple + .024 * gravel;
			float x = (r - .085 - age * .73) / max(.029, footprint);
			float ring = (exp(-x*x) - .55 * exp(-(x+2.5)*(x+2.5)))
				* near * (1.0 - smoothstep(.1, 1.4, age));
			slope += v / max(length(v),.001) * ring * .71;
			white += .18 * max(0.0, ring);
		}
	}
	// Silt and gravel under a cool absorbing layer. Reflect the actual bank
	// and sky through Forward+ rather than brightening open water at night.
	vec3 shallows = vec3(.205,.178,.094) * (1.0 + gravel * .7);
	vec3 deep = vec3(.008,.047,.042);
	vec3 tint = mix(shallows, deep, 1.0 - exp(-depth * 8.5));
	ALBEDO = mix(tint, vec3(.58,.72,.65), clamp(white + rain.z*.22, 0.0, 1.0));
	ROUGHNESS = .105 + .04*ripple + .17*white + .05*current;
	SPECULAR = .78;
	NORMAL_MAP = vec3(vec2(.5) + slope*.18 + rain.xy*.24, 1.0);
	NORMAL_MAP_DEPTH = .8;
}
