shader_type spatial;
render_mode cull_disabled;
uniform sampler2D turf_albedo_height : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
varying float matching_form;
varying vec3 local_point;
varying vec3 world_point;
varying float turf_weight;
void vertex() {
	matching_form = 1.0-step(.25,abs(UV2.x-INSTANCE_CUSTOM.r));
	VERTEX *= matching_form;
	local_point = VERTEX;
	world_point = (MODEL_MATRIX * vec4(VERTEX,1.0)).xyz;
	turf_weight = UV2.y * smoothstep(.12,.65,NORMAL.y);
}
void fragment() {
	if (matching_form < .5) { discard; }
	float grain = fract(sin(dot(floor(local_point * 45.0),vec3(12.9898,78.233,37.719)))*43758.5453);
	ALBEDO = COLOR.rgb * mix(.88,1.12,grain);
	vec3 turf = texture(turf_albedo_height,world_point.xz/1.0).rgb;
	ALBEDO = mix(ALBEDO,turf,turf_weight * .92);
	ROUGHNESS = .98;
}
