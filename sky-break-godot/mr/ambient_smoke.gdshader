shader_type spatial;
render_mode unshaded, fog_disabled, shadows_disabled, cull_back, depth_draw_never;

// The mesh is a tapered, wind-sheared volume, never a camera-facing sprite.
// Integrate density along each eye's ray, including oblique orthographic rays.
// No billboarding, screen sampling, camera noise, free-running timers or RNG.
uniform sampler3D density_field : repeat_enable, filter_linear;
uniform float seconds;
uniform float fade_end;
uniform float age = -1.0; // Normalized age of a brief ground impact, or continuous.
varying float distance_z;

void vertex() {
	distance_z = -(MODEL_MATRIX * vec4(VERTEX, 1.0)).z;
}

void fragment() {
	vec3 ray = PROJECTION_MATRIX[3][3] > 0.5 ? -INV_VIEW_MATRIX[2].xyz : -(mat3(INV_VIEW_MATRIX) * VIEW);
	// Undo the shear applied to the proxy corners.
	vec3 d = vec3(ray.x - 0.66 * ray.y, ray.y, ray.z - 0.37 * ray.y);
	vec3 q = vec3(UV2.x, COLOR.g, UV2.y);
	// Clip the ray to the four sloping side planes and the far cap.
	float width = 0.25 + 0.25 * q.y;
	vec4 facing = vec4(d.xz, -d.xz) - 0.25 * d.y;
	vec4 spans = (width - vec4(q.xz, -q.xz)) / max(vec4(0.0001), facing);
	spans = mix(vec4(10.0), spans, step(vec4(0.0001), facing));
	float cap = abs(step(0.0, d.y) - q.y) / max(0.0001, abs(d.y));
	float length_inside = min(cap, min(min(spans.x, spans.y), min(spans.z, spans.w)));
	float ds = length_inside / 14.0;
	vec3 step_q = d * ds;
	q += 0.5 * step_q;
	float soot = UV.y;
	float t = seconds + 4.73 * UV.x + max(age, 0.0) * 1.8;
	vec2 drift = vec2(0.071 * sin(t * 1.68), 0.048 * cos(t));
	float heat = smoothstep(0.69, 0.98, soot) * (1.0 - smoothstep(0.08, 0.46, age));
	float pulse = 0.89 + 0.06 * sin(9.3 * t) + 0.05 * cos(15.6 * t);
	float body = 1.0 - smoothstep(0.35, 1.0, age);
	vec3 color_sum = vec3(0.0);
	float transmit = 1.0;
	for (int i = 0; i < 14; i++) {
		float y = q.y;
		vec2 r = q.xz;
		float edge = max(abs(r.x), abs(r.y)) / (0.25 + 0.25 * y);
		// Hot gas rises vertically first, then curls over in the sea breeze.
		r += vec2(0.41, 0.19) * y * (1.0 - y) - y * drift;
		// A slower eddy steers the column. Smaller, faster curls erode the
		// edge. Both advect in world space, so the two eyes see one field.
		vec3 coarse = vec3(r.x + 0.027 * t, 1.13 * y + UV.x - t * 0.38, r.y + 0.016 * t);
		float curl = textureLod(density_field, coarse, 0.0).r - 0.5;
		float breadth = 0.047 + 0.29 * y + 0.065 * soot;
		r += vec2(1.1, -0.95) * curl * breadth;
		vec3 fine = vec3(2.6 * r.x - 0.08 * t, 2.1 * y - t * 0.83, 2.6 * r.y + UV.x);
		float breakup = textureLod(density_field, fine, 0.0).r - 0.5;
		float radius = length(r) / breadth;
		float density = clamp(1.43 + 2.37 * curl + 1.65 * breakup - 1.32 * radius, 0.0, 1.0);
		density *= (1.0 - smoothstep(0.38, 1.0, y)) * smoothstep(0.0, 0.043, y);
		density *= 1.0 - smoothstep(0.76, 1.0, edge);
		if (age >= 0.0) {
			density *= smoothstep(age * 0.43, age * 0.43 + 0.10, y) * (1.0 - smoothstep(0.23 + age, 0.52 + age, y));
		}
		float backlight = clamp(-dot(r, vec2(0.86, 0.48)) / breadth + 0.60 + breakup, 0.0, 1.0);
		vec3 tint = mix(vec3(0.56, 0.64, 0.70), vec3(0.10, 0.10, 0.13), soot);
		tint += vec3(0.41, 0.30, 0.19) * backlight * (1.0 - 0.68 * density);
		float flame = y + radius * 0.17 - curl * 0.20 - breakup * 0.19;
		float ember = (1.0 - smoothstep(0.08, 0.36, flame)) * heat;
		vec3 source = mix(vec3(1.72, 0.38, 0.07), vec3(2.96, 1.50, 0.53), ember * ember * ember);
		tint = mix(tint, source * pulse, ember);
		float opacity = 1.0 - exp2(-density * ds * (4.6 + 3.9 * soot));
		color_sum += transmit * opacity * tint;
		transmit *= 1.0 - opacity;
		q += step_q;
	}
	vec3 tint = color_sum / max(0.0001, 1.0 - transmit);
	ALBEDO = OUTPUT_IS_SRGB ? tint : tint * tint;
	ALPHA = (1.0 - transmit) * body * (1.0 - smoothstep(10.0, fade_end, distance_z));
}
