// Local pose depends on simulation time only, shared by both eye cameras.
uniform float elapsed;

mat2 coast_rotor(vec2 uv) {
	float angle = elapsed * 1.15 + uv.y;
	float c = cos(angle);
	float s = sin(angle);
	return mat2(vec2(c, s), vec2(-s, c));
}

vec3 coast_wind(vec3 p, vec2 uv, vec2 uv2) {
	if (uv.x == 9.0) {
		p.xy = coast_rotor(uv) * (p.xy - uv2) + uv2;
	} else if (uv.x == 8.0) {
		float gust = elapsed * 2.07 - dot(p.xz, vec2(0.8, 1.3));
		p += vec3(0.028, 0.012, 0.014) * (sin(gust) + 0.36 * sin(2.1 * gust)) * uv.y;
	}
	return p;
}
