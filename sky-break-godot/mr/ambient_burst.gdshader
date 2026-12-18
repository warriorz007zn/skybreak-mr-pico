shader_type spatial;
render_mode unshaded, fog_disabled, shadows_disabled, blend_premul_alpha, cull_back, depth_draw_never;

// One bounded volume per short burst, sampled independently by the two eyes.
// Local rays keep the field fixed through camera moves and the airspace lift.
uniform sampler3D density_field : repeat_enable, filter_linear;
uniform float age = 0.0;
uniform float amplitude = 1.0;
uniform float phase = 0.0;
varying vec3 shell;
varying vec3 ray;

void vertex() {
	shell = VERTEX;
	vec3 direction = PROJECTION_MATRIX[3][3] > 0.5 ? vec3(0.0, 0.0, -1.0) : (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// Both the effect and the airspace transform are uniformly scaled.
	ray = transpose(mat3(MODELVIEW_MATRIX)) * direction;
}

void fragment() {
	// Integrate along the analytic sphere chord, independent of tessellation.
	vec3 d = normalize(ray);
	vec3 nearest = shell - d * dot(shell, d);
	float r2 = dot(nearest, nearest);
	float half_length = sqrt(max(0.0, 1.0 - r2));
	float ds = 0.25 * half_length;
	vec3 q = nearest - d * (half_length - 0.5 * ds);
	vec3 shift = vec3(0.31, 0.67, 0.92) * phase - vec3(0.043, 0.31, 0.026) * age;
	vec3 light = vec3(0.0);
	float through = 1.0;
	for (int i = 0; i < 8; i++) {
		vec3 p = q - vec3(0.045, 0.20, 0.024) * age;
		p.y *= 1.0 - age * 0.15;
		float swirl = textureLod(density_field, p * 0.61 + shift, 0.0).r - 0.5;
		float inside = 0.142 + 0.057 * age + 0.72 * swirl - dot(p, p);
		float hot = smoothstep(-0.04, 0.245, inside - age * 0.18);
		float opacity = smoothstep(-0.14, 0.10, inside) * ds * 2.28;
		vec3 radiance = mix(vec3(1.00, 0.115, 0.016), vec3(1.64, 1.30, 0.66), hot);
		light += through * opacity * radiance;
		through *= 1.0 - opacity;
		q += d * ds;
	}
	// Keep the soft edge local. No depth sampling or screen-space glow pass.
	vec3 haze = vec3(0.53, 0.32, 0.13) * exp2(-6.25 * r2);
	float energy = (1.0 - age) * (1.0 - 0.51 * age) * amplitude * (1.0 - smoothstep(0.59, 0.88, r2));
	vec3 tint = (light * 1.26 + haze) * energy;
	ALBEDO = OUTPUT_IS_SRGB ? tint : tint * tint;
	ALPHA = 0.79 * (1.0 - through) * energy;
}
