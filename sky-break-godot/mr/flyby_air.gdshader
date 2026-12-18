shader_type spatial;
render_mode unshaded, fog_disabled, shadows_disabled, cull_back, depth_draw_never;
uniform sampler3D density_field : repeat_enable, filter_linear;
uniform float travel;
varying vec3 shell;
varying vec3 ray;
varying float phase;
varying float opacity;

void vertex() {
	shell = VERTEX;
	float width = INSTANCE_CUSTOM.x;
	phase = INSTANCE_CUSTOM.z;
	float cloud = step(.14, width);
	vec3 radii = vec3(width * (.58 - .27 * cloud), width * (.43 - .26 * cloud), INSTANCE_CUSTOM.y * (3.0 + 4.6 * cloud));
	float z = mod(phase * 70.0 + travel, 70.0) - 50.0;
	VERTEX = VERTEX * radii + vec3(0., 0., z);
	ray = VERTEX + MODEL_MATRIX[3].xyz - CAMERA_POSITION_WORLD;
	ray /= radii;
	float edge = smoothstep(-50., -38., z) * (1. - smoothstep(-13., -6., z));
	opacity = edge * mix(.61, .39, cloud);
}

void fragment() {
	vec3 d = normalize(ray);
	vec3 middle = shell - d * dot(d, shell);
	float r2 = dot(middle, middle);
	float h = sqrt(max(0.0, 1.0 - r2));
	float density = 0.0;
	for (int i = 0; i < 6; i++) {
		vec3 p = middle + d * h * ((float(i) - 2.5) / 3.0);
		float curl = textureLod(density_field, p * vec3(.17, .21, .60) + vec3(phase, .56, travel * .0012), 0.).r;
		vec2 radial = p.xy + vec2(.214, -.37) * (curl - .50);
		float body = 1.0 - smoothstep(.03, .79, dot(radial, radial) + .55 * p.z * p.z);
		density += body * (.27 + smoothstep(.26, .71, curl)) / 6.0;
	}
	vec3 tint = mix(vec3(.74, .85, .89), vec3(1.11, .97, .85), density);
	ALBEDO = OUTPUT_IS_SRGB ? tint : tint * tint;
	ALPHA = opacity * density * (1.0 - smoothstep(.45, .76, r2));
}
