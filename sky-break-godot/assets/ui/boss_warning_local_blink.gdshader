shader_type canvas_item;
render_mode unshaded;
uniform float whole_opacity : hint_range(0.0, 1.0) = 1.0;
void fragment() {
	vec4 source = texture(TEXTURE, UV);
	// Key only at draw time: the source PNG remains byte-for-byte unchanged.
	float lightness = dot(source.rgb, vec3(0.2126, 0.7152, 0.0722));
	float coverage = smoothstep(0.115, 0.34, lightness);
	// Remove the full-width source background's top rail, keeping the apex.
	vec2 p = UV / TEXTURE_PIXEL_SIZE;
	float top_rail_mask = max(smoothstep(6.0, 8.0, p.y), 1.0 - smoothstep(12.0, 17.0, abs(p.x - 258.0)));
	coverage *= top_rail_mask;
	// Unmatte soft edges, avoiding a navy halo against bright ground/snow.
	vec3 matte = vec3(0.0039, 0.0863, 0.1451);
	vec3 clean = clamp((source.rgb - matte * (1.0 - coverage)) / max(coverage, 0.001), vec3(0.0), vec3(1.0));
	COLOR = vec4(clean, source.a * coverage * whole_opacity);
}
