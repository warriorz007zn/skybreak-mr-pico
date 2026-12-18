shader_type spatial;
render_mode unshaded, fog_disabled, shadows_disabled, cull_disabled, depth_draw_never;

// Narrow lamp glass and light spilled across wet concrete. Ticks belong to
// the level clock. Nothing flashes or floats free of the real fixtures.
uniform float seconds;
varying float distance_z;

void vertex() {
	distance_z = -(MODEL_MATRIX * vec4(VERTEX, 1.0)).z;
}

void fragment() {
	vec2 p = abs(UV);
	float kind = UV2.x;
	float phase = UV2.y;
	vec3 tint = vec3(0.98, 0.78, 0.52);
	float coverage;
	if (kind < 0.5) {
		float spread = max(0.0, 1.0 - length(p));
		// A short, grazing reflection on the side facing the approach.
		float reflected = max(0.0, 1.0 - length(vec2(p.x * 3.6, (UV.y - 0.35) * 1.7)));
		float glass = 1.0 - smoothstep(0.09, 0.24, max(1.04 * p.x, 0.76 * p.y));
		float beam = 0.84 + 0.12 * sin(seconds * 1.28 + phase * 0.79);
		coverage = beam * (0.55 * glass + 0.25 * spread * spread + 0.17 * reflected);
		tint = mix(vec3(0.74, 0.49, 0.25), vec3(1.08, 0.91, 0.68), glass);
	} else {
		float housing = 1.0 - smoothstep(0.72, 1.0, p.x);
		float strip = 1.0 - smoothstep(0.04, 0.38, p.y);
		float lattice = smoothstep(0.04, 0.13, p.x);
		coverage = housing * (lattice * 0.57 * strip + 0.12 * (1.0 - p.y));
		if (kind > 1.5) {
			float sweep = 0.5 + 0.5 * cos(seconds * 1.95 + phase + UV.x * 0.39);
			coverage = (1.0 - smoothstep(0.6, 1.0, p.y)) * (0.11 + 0.78 * pow(sweep, 7.0));
		}
	}
	ALBEDO = OUTPUT_IS_SRGB ? tint : tint * tint;
	ALPHA = coverage * (1.0 - smoothstep(9.0, 21.0, distance_z));
}
