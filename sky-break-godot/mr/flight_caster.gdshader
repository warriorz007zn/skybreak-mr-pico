shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled, shadows_disabled, world_vertex_coords;

// Dawn light comes from (-.72, .64, -.4). Keep Y for the depth test, so
// only the topmost caster at each light-space coordinate is written.
varying float altitude;

void vertex() {
	VERTEX.xz += VERTEX.y * vec2(1.125, .625);
	altitude = VERTEX.y;
}

void fragment() {
	ALBEDO = vec3(1., clamp((altitude + 1.) / 8., 0., 1.), 0.);
}
