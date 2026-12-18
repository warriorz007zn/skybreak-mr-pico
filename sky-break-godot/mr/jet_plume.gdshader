shader_type spatial;
render_mode unshaded, blend_mix, cull_back, depth_draw_never, fog_disabled, shadows_disabled;

uniform float cycle;
uniform float power;
varying float axial;
varying vec3 axis;

void vertex() {
	// CylinderMesh reserves the lower half of the atlas for caps even
	// when both are disabled. Local -Y is the base of the light volume.
	axial = 1.0 - 2.0 * UV.y;
	axis = normalize((MODELVIEW_MATRIX * vec4(0., 1., 0., 0.)).xyz);
	float flare = sin(3.141593 * axial);
	VERTEX.xz *= 1.0 + flare * (.50 + power * .36 + .062 * sin(axial * 25.0 - cycle * 3.0));
}

void fragment() {
	// The convex shell approximates the luminous distance through a cross
	// section. Feather the limb and reveal the core within the same draw.
	float z = axial;
	float path = clamp(dot(normalize(NORMAL), VIEW), .0, 1.);
	float turbulence = sin(27. * z - 3. * cycle + sin(12.56637 * UV.x + cycle));
	// Looking almost down the axis should still reveal the hot inner volume.
	// Recover the path within a cross section without brightening the rim.
	float along = dot(VIEW, axis);
	vec3 radial = VIEW - axis * along;
	vec3 shell = NORMAL - axis * dot(NORMAL, axis);
	float chord = dot(radial, shell) * inversesqrt(max(.00001, dot(radial, radial) * dot(shell, shell)));
	float line = mix(path, max(chord, path), smoothstep(.58, .93, abs(along)));
	float hot = smoothstep(.52, .95, line) * (1. - smoothstep(.16, .81, z + .045 * turbulence));
	vec3 color = mix(vec3(.06, .46, .97), vec3(.24, .86, 1.), path);
	color = mix(color, vec3(.94, 1., 1.), hot);
	ALBEDO = OUTPUT_IS_SRGB ? color : color * color;
	ALPHA = (.84 + .15 * power + .045 * turbulence) * smoothstep(.01, .73, path)
		* (1. - smoothstep(.17, .98, z));
}
