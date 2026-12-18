shader_type spatial;
render_mode cull_disabled;
uniform sampler2D shelter_clearance : filter_linear, repeat_disable;
uniform bool geometric_blades = true;
uniform sampler2D understory_current : filter_linear, repeat_disable;
uniform sampler2D understory_previous : filter_linear, repeat_disable;
uniform sampler2D tuft : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D ecology_current : filter_linear, repeat_disable;
uniform sampler2D ecology_previous : filter_linear, repeat_disable;
uniform sampler2D habitat_map : filter_linear, repeat_disable;
uniform sampler2D traffic_map : filter_linear, repeat_disable;
uniform sampler2D rooting_map : filter_linear, repeat_disable;
uniform sampler2D depth_map : filter_linear, repeat_disable;
uniform sampler2D previous_depth_map : filter_linear, repeat_disable;
uniform float display_alpha = 1.0;
uniform float ecology_blend = 1.0;
uniform float ecology_extent = 512.0;
uniform float ground_greenness = .85;
uniform float snow_water_m = 0.0;
#include "res://shaders/forest_wind.gdshaderinc"
uniform int presentation_style = 0;
uniform float view_distance = 36.0;
uniform float mid_distance = 20.0;
uniform float far_distance = 28.0;
uniform bool plane_lod_enabled = true;
uniform float root_lighting_strength = 1.0;
varying vec3 grass_light_origin;
varying float grass_detail;
varying float grass_wetness;
varying float grass_height_fraction;
varying float grass_senescent;

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	grass_light_origin = (VIEW_MATRIX * vec4(origin + vec3(0,.06,0),1)).xyz;
	vec2 uv = origin.xz / ecology_extent;
	vec4 site = textureLod(habitat_map, uv, 0.0);
	vec4 eco = mix(textureLod(ecology_previous, uv, 0.0), textureLod(ecology_current, uv, 0.0), ecology_blend);
	float cover = 1.0 - exp(-max(0.0,eco.g) * 7.0);
	float turf = max(cover, dot(site.rgb,vec3(.48,.92,.98)) * ground_greenness) * (1.0-site.a);
	turf *= 1.0 - smoothstep(.025,.35,textureLod(traffic_map,uv,0.0).r);
	turf *= 1.0 - textureLod(shelter_clearance,uv,0.0).r;
	turf *= 1.0 - smoothstep(.01,.4,textureLod(rooting_map,uv,0.0).r);
	turf *= 1.0 - smoothstep(.0001,.004,snow_water_m);
	float depth = mix(textureLod(previous_depth_map,uv,0.0).r, textureLod(depth_map,uv,0.0).r, display_alpha);
	turf *= 1.0 - smoothstep(.01,.04,depth);
	// Alpha scissor cannot fade a tuft: it kills all blades at a common
	// opacity threshold. Instead, lower each anchored tuft into the surface
	// across a broad band, with a stable, per-tuft end distance.
	float rank = fract(sin(dot(origin.xz,vec2(12.9898,78.233))) * 43758.5453);
	float fade_end = mix(view_distance * .47, view_distance, rank);
	float fade_start = max(view_distance * .40, fade_end - view_distance * .18);
	float distance_to_eye = length(MAIN_CAM_INV_VIEW_MATRIX[3].xyz-origin);
	grass_detail = 1.0 - smoothstep(fade_start, fade_end, distance_to_eye);
	// Lower the departing plane before the patch swaps its shared mesh.
	// The CPU uses nearest tile XZ distance, so no visible plane is dropped.
	if (plane_lod_enabled && UV2.x > .5) {
		float plane_end = UV2.x > 1.5 ? mid_distance : far_distance;
		grass_detail = min(grass_detail, 1.0-smoothstep(plane_end-5.0,plane_end,distance_to_eye));
	}
	grass_wetness = smoothstep(.4,.95,eco.b);
	if (geometric_blades) {
		vec4 structure = mix(textureLod(understory_previous,uv,0.0),textureLod(understory_current,uv,0.0),ecology_blend);
		float clump = .5 + .5 * sin(origin.x*.23 + sin(origin.z*.17)*2.0) * cos(origin.z*.21);
		float open_site = clamp(site.g+site.b,0.0,1.0);
		float height_m = mix(.19,structure.r,open_site);
		float bunch = .5 + .5*sin(origin.x*1.35 + 1.3*sin(origin.z*.89))
			*cos(origin.z*1.84 - .6*sin(origin.x*1.17));
		height_m *= mix(.32,1.25,smoothstep(.12,.74,clump*.68+bunch*.32));
		height_m = min(height_m,max(.16,structure.a));
		height_m *= mix(.25,1.0,ground_greenness);
		VERTEX.y *= height_m / .4;
		VERTEX.xz *= mix(1.2,2.0,open_site);
		turf = min(1.0, turf * mix(.46,1.78,smoothstep(.08,.79,clump*.45 + bunch*.55)));
	}
	grass_height_fraction = 1.0-UV.y;
	grass_senescent = smoothstep(.68,.98,rank);
	VERTEX *= step(INSTANCE_CUSTOM.r, turf) * (1.0 - INSTANCE_CUSTOM.g);
	VERTEX.y = VERTEX.y * grass_detail - .06 * (1.0 - grass_detail);
	NORMAL = normalize(mix(vec3(0,1,0),NORMAL,grass_detail));
	VERTEX = forest_wind_vertex(VERTEX, MODEL_MATRIX, .12, 1.0);
}

void fragment() {
	// Lighting position is independent of the rasterized card and picking.
	// Keep nearby volume; distant tufts converge to the ground below them.
	float root_weight = root_lighting_strength * mix(geometric_blades ? .20 : .55,1.0,1.0-grass_detail);
	LIGHT_VERTEX = mix(VERTEX,grass_light_origin,root_weight);
	vec3 ground_normal = normalize((VIEW_MATRIX * vec4(0,1,0,0)).xyz);
	NORMAL = normalize(mix(NORMAL,ground_normal,root_weight));
	vec4 blade = texture(tuft,UV);
	if (geometric_blades) {
		vec3 green = mix(vec3(.038,.085,.026),vec3(.34,.47,.114),grass_height_fraction);
		green = mix(green,vec3(.34,.29,.12),grass_senescent*.7);
		blade = vec4(green,1.0);
	}
	ALBEDO = blade.rgb * COLOR.rgb * mix(vec3(.82,.76,.55),vec3(1.0),ground_greenness);
	ALBEDO *= mix(1.0,.64,grass_wetness);
	ALPHA = blade.a;
	ALPHA_SCISSOR_THRESHOLD = .4;
	ROUGHNESS = mix(.94,.52,grass_wetness);
	BACKLIGHT = ALBEDO * .18 * grass_detail;
	if (presentation_style > 0) { EMISSION = ALBEDO * vec3(.012,.022,.036) * grass_detail; }
}

void light() {
	float ndl = dot(NORMAL,LIGHT) * .70 + .30;
	float feather = max(fwidth(ndl),.025);
	float bands = presentation_style == 0 ? max(0.0,dot(NORMAL,LIGHT))
		: .20 + .40*smoothstep(.24-feather,.24+feather,ndl) + .40*smoothstep(.72-feather,.72+feather,ndl);
	// The last short blades converge to the ground's diffuse response, not
	// a differently lit circular carpet. Near grass retains its volume.
	bands = mix(max(0.0,dot(NORMAL,LIGHT)),bands,grass_detail);
	DIFFUSE_LIGHT += bands * ATTENUATION * LIGHT_COLOR / PI;
}
