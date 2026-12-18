shader_type canvas_item;
render_mode unshaded;

// Keep the landscape in its original colours to the right of the controls.
void fragment() {
	vec3 land = texture(TEXTURE, UV).rgb;
	float shade = 1.0 - smoothstep(.12, .71, SCREEN_UV.x);
	COLOR = vec4(mix(land, vec3(.036,.089,.081), .92 * shade), 1.0);
}
