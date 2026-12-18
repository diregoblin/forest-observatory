// Positive bilinear weights preserve a flat lake and cannot overshoot wet stages.
// Dry cell beds never pull the free surface up a bank. This is reconstruction,
// not additional physical resolution or additional water in the solver ledger.
vec2 shore_stage(vec2 uv_world, sampler2D old_stage_depth, sampler2D new_stage_depth, sampler2D stage_bottom, float stage_blend) {
	vec2 size = vec2(textureSize(new_stage_depth, 0));
	vec2 q = uv_world * size - 0.5;
	vec2 cell = floor(q);
	vec2 f = fract(q);
	float stage = 0.0;
	float support = 0.0;
	for (int j = 0; j < 2; j++) {
		for (int i = 0; i < 2; i++) {
			vec2 uv = (cell + vec2(float(i), float(j)) + 0.5) / size;
			float d = mix(textureLod(old_stage_depth, uv, 0.0).r,
				textureLod(new_stage_depth, uv, 0.0).r, stage_blend);
			float w = (i == 0 ? 1.0-f.x : f.x) * (j == 0 ? 1.0-f.y : f.y);
			w *= step(0.001, d);
			stage += w * (textureLod(stage_bottom, uv, 0.0).r + d);
			support += w;
		}
	}
	return vec2(stage / max(support, 0.000001), support);
}
