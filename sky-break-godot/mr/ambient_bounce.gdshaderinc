// Chart coordinates of the two stationary smoulders in ambient.gd: the
// service van in block 2 and the container roof in block 6. Each district
// has at most one. Do the light and char on the receiver itself.
vec3 coastal_firelight(vec3 charted, vec3 n, vec3 color, float grain, float clock) {
	bool van = charted.z > -60.0;
	vec3 hearth = van ? vec3(4.30, -0.04, -24.27) : vec3(-2.82, 0.157, -101.85);
	vec3 delta = hearth - charted;
	if (dot(delta, delta) > 1.96) { return color; }
	float t = clock + 4.73 * (van ? 3.18 : 1.57);
	float pulse = 0.89 + 0.06 * sin(9.3 * t) + 0.05 * cos(15.6 * t);
	vec3 to_fire = delta + vec3(0.072, 0.23, 0.038);
	float d2 = dot(to_fire, to_fire);
	float cosine = max(dot(n, to_fire) * inversesqrt(0.001 + d2), 0.0);
	float light = (0.040 * cosine + 0.005) / (0.068 + d2);
	float scar = length(delta.xz) + 0.057 * sin(21.0 * delta.x) * cos(16.0 * delta.z) + 0.19 * (grain - 1.0);
	float ash = (1.0 - smoothstep(0.13, 0.34, scar)) * (1.0 - smoothstep(0.05, 0.14, abs(delta.y)));
	color *= 1.0 - 0.84 * ash;
	return color + vec3(1.0, 0.38, 0.085) * light * pulse * (1.0 - smoothstep(0.88, 1.80, d2));
}
