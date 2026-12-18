shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never;

uniform float flash_alpha : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	// Front-facing surface fill, not an expanded hull or a screen-wide flash.
	// Bright warm gold remains confined to the original aircraft surfaces.
	// Emission is local material radiance, with no glow/light/screen pass.
	ALBEDO = vec3(1.0, 0.86, 0.30);
	EMISSION = vec3(0.70, 0.39, 0.04);
	ALPHA = flash_alpha;
}
