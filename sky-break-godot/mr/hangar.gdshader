shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx, cull_back;

// The Blender bake packs metal and roughness in UV, lamp power and finish in
// UV2. Paint includes short-range occlusion on corners, recesses and trim.
uniform sampler2D wear : repeat_enable, filter_linear_mipmap;
uniform sampler2D microstructure : repeat_enable, filter_linear_mipmap;
uniform sampler2D gate_visibility : repeat_disable, filter_linear_mipmap;
uniform vec2 gate_pose = vec2(0.0, 1.0);
varying vec3 local;
varying vec3 axis_u;
varying vec3 axis_v;
varying vec3 normal_local;

void vertex() {
	local = VERTEX;
	normal_local = NORMAL;
	vec3 u = abs(NORMAL.y) > .65 ? vec3(1., 0., 0.) : normalize(vec3(NORMAL.z, 0., -NORMAL.x));
	axis_u = (MODELVIEW_MATRIX * vec4(u, 0.)).xyz;
	axis_v = (MODELVIEW_MATRIX * vec4(cross(NORMAL, u), 0.)).xyz;
}

void fragment() {
	vec2 p = abs(normal_local.y) > 0.65 ? local.xz : vec2(local.x + local.z, local.y);
	vec2 grain = texture(wear, p * 0.34).rg - vec2(0.5);
	vec4 detail = texture(microstructure, p * .235) - .5;
	float radius = length(local.xz);
	float relief = .075;
	float polish = 0.0;
	float variation = grain.r * 0.15 + grain.g * 0.09;
	float micro = 0.0;
	if (UV2.y > 0.365 && UV2.y < 0.625) {
		// Circular brush direction is independent of the camera and the orbit.
		float rotation = atan(local.x, local.z) / 6.2831853;
		micro = texture(wear, vec2(radius * 1.1, rotation * 2.0)).r - 0.5;
		polish = 0.095 * micro;
		relief = .025;
		// Narrow worn tracks on the circular turntable, with broken edges.
		float track = abs(radius - 1.67 - .026 * detail.g);
		float edge = (1. - smoothstep(.01, .064, track)) * smoothstep(-.22, .08, grain.g);
		variation -= .19 * edge;
		polish -= .10 * edge;
	} else if (UV2.y > 0.115 && UV2.y < 0.365) {
		float contact = smoothstep(2.55, 3.10, radius);
		variation += 0.36 * (contact - 1.0) + grain.g * 0.25;
		float mark = abs(abs(p.x) - .95 + .045 * sin(.8 * p.y) + .044 * detail.g);
		float scuff = (1. - smoothstep(.05, .28, mark)) * smoothstep(2.6, 5.8, radius);
		variation += .109 * detail.r + .15 * detail.g - .28 * scuff;
		polish = grain.g * .16 + .13 * detail.g + .08 * scuff;
		relief = .135;
	} else {
		micro = texture(wear, p * vec2(0.035, 1.38)).r - 0.5;
	}
	float lamp = UV2.x * mix(4.2, 3.8, smoothstep(2.65, 4.6, local.y));
	vec3 coat = COLOR.rgb;
	float peripheral = smoothstep(3.1, 12., radius);
	vec3 pigment = coat * (1.0 + variation + micro * 0.20) * (1.0 - .56 * peripheral);
	// Occlusion of the two softboxes at the feet of the staircases and
	// contact with the floor. The wall slides away during take-off.
	float gate_light = 1.0;
	if (local.y < .005 && normal_local.y > .65) {
		vec2 st = (vec2(abs(local.x), local.z - gate_pose.x) - vec2(.0, 2.)) / vec2(8., 4.);
		vec2 fade = smoothstep(vec2(0.), vec2(.08), vec2(1. - st.x, min(st.y, 1. - st.y)));
		vec3 blocked = texture(gate_visibility, st, .85).rgb * (fade.x * fade.y * gate_pose.y);
		gate_light = 1.0 - dot(blocked, vec3(.53, .095, .175));
		pigment *= gate_light;
	}
	// Falloff from the lift socket. Only the horizontal surface of the dial
	// should darken. Keep the piston itself and the entrance clear.
	float socket = (1.0 - smoothstep(.24, .57, radius)) * (1.0 - step(.429, local.y));
	pigment *= 1.0 - .51 * socket;
	NORMAL = normalize(NORMAL + relief * (detail.b * axis_u + detail.a * axis_v));
	ALBEDO = OUTPUT_IS_SRGB ? pigment : pigment * pigment;
	ROUGHNESS = clamp(UV.y + polish + grain.r * 0.10, 0.12, 0.92);
	METALLIC = UV.x;
	// Use the same world coordinates for the pools of light on brushed epoxy
	// and the louvres. The glow never enters the playfield.
	float cold = exp(-abs(abs(local.x) - 3.63) * 4.9);
	float warm = exp(-abs(local.z - 4.85) * 2.4) * max(normal_local.y, 0.0);
	vec3 spill = vec3(0.016,0.087,0.118) * cold + vec3(0.139,0.076,0.034) * warm;
	if (abs(local.x) > 9.6) {
		// Workshop lights follow the service cabinets around the lift lane.
		float bay = floor(local.z / 4.4 + .5);
		float lateral = abs(local.x) - 13.2;
		vec3 tint = mix(vec3(.155, .110, .068), vec3(.055, .117, .175), step(.5, mod(bay, 3.)));
		float reach = 1.0 / (1.0 + .23 * lateral * lateral + .09 * pow(abs(local.z - bay * 4.4), 2.0));
		spill += tint * reach * smoothstep(9.6, 11.5, abs(local.x)) * max(.0, 1. - .083 * local.y);
	}
	if (local.y < .43 && normal_local.y > .8 && radius < 7.5) {
		// Local light falloff uses the same lamp cadence as the physical
		// channels, alternating cool panels and amber guide lights.
		float row = clamp(floor(local.z / 1.95 + .5), -5., 3.);
		vec2 delta = vec2(abs(local.x) - 3.6, local.z - 1.95 * row);
		float glow = min(1., .025 / (.034 + dot(delta, delta)));
		spill += mix(vec3(.19, .104, .025), vec3(.068, .17, .24), mod(row, 2.)) * glow;
		// Reflections of the six rectangular overhead softboxes from the
		// Cycles rig. Project each view ray onto the ceiling at y=5.9.
		vec3 reflected = mat3(INV_VIEW_MATRIX) * reflect(-VIEW, NORMAL);
		vec2 ceiling = local.xz + reflected.xz * ((5.9 - local.y) / max(.05, reflected.y));
		float x = abs(ceiling.x) - 2.31;
		float strip = min(abs(x), abs(abs(x) - .41));
		float blur = max(.07, ROUGHNESS * ROUGHNESS * 2.6);
		float glint = (1. - smoothstep(.04, .12 + blur, strip)) *
			(1. - smoothstep(4.5 - blur, 4.8 + blur, abs(ceiling.y)));
		spill += vec3(.093, .139, .165) * glint * (1. - smoothstep(.20, .62, ROUGHNESS));
	}
	EMISSION = (coat * lamp + spill * gate_light) * (1.0 - .65 * peripheral);
}
