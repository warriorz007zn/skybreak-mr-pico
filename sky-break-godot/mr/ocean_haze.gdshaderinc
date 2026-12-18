// A bank of marine haze shared by the coast, islands and offshore water.
// Intersect each sightline with the same 3D layer. Its glow is continuous
// from shore to water and parallax follows the camera as it moves.
vec3 ocean_mist(vec3 position, vec3 eye) {
	vec3 ray = position - eye;
	vec2 angle = ray.xy / max(.5, -ray.z);
	vec2 bank = eye.xy + (eye.z + 32.) * angle;
	vec2 haze = textureLod(weather, bank * vec2(.027, .107), 1.16).rg - .5;
	float level = smoothstep(-4.04, 3.28, bank.y + haze.y * 1.74 + haze.x * .37);
	float offset = 77.0 * angle.x + 11.0;
	vec3 marine = mix(vec3(.282, .428, .493), vec3(.709, .626, .582), level);
	marine += vec3(.059, .051, .042) * haze.y;
	return marine + vec3(.164, .098, .053) * (.38 + .62 * level) / (1. + .021 * offset * offset);
}
