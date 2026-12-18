// Shared art direction: restrained, object-anchored microvariation. Derivative
// fading makes fine detail disappear rather than sparkle in distant LoDs.
vec3 forest_surface(vec3 tint, vec3 p, bool plant, float leaf, float up) {
	float fade = 1.0 - smoothstep(.025, .14, length(fwidth(p)));
	float grain = sin(p.x*37.0 + sin(p.z*19.0)) * sin(p.y*31.0 + p.z*23.0);
	if (!plant) {
		// Mottled granite, dark fissures, pale lichens on upward faces.
		vec3 q = p * vec3(1.0, .7, .9);
		float seams = sin(dot(q,vec3(8,14,-6)) + 1.7*sin(q.z*7.0+q.y*9.0));
		float facets = sin(p.x*7.0 + p.y*4.0) * sin(p.z*8.0 - p.y*5.0);
		float rough = grain + .65 * sin(p.x*95.0-p.y*58.0)*sin(p.z*71.0+p.y*67.0);
		float stain = facets + .22*seams + rough*.42*fade;
		float lichen = smoothstep(.52,.67,stain) * smoothstep(.06,.7,up);
		vec3 mineral = mix(vec3(.61,.59,.65),vec3(1.18,1.13,1.12),smoothstep(-.75,.35,facets));
		mineral *= 1.0 - .23*smoothstep(.92,.98,seams) + .18*rough*fade;
		mineral *= .68+.32*smoothstep(.0,.6,p.y);
		return tint * mix(mineral, vec3(1.16,1.28,.59) * (1.0 + .29*grain*fade), lichen);
	}
	float grooves = pow(.5 + .5*sin(p.x*47.0 + p.z*39.0 + sin(p.y*4.0)), 5.0);
	float woody = 1.0 - .18*grooves*fade + .035*grain*fade;
	float leafy = 1.0 + .075*grain*fade;
	return tint * mix(woody,leafy,leaf);
}
