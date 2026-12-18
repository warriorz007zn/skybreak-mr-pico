// Project the real actor silhouette onto sloping decks, roofs and moving
// waves in world space. Both eyes share exactly one light-space map.
// Red is fractional coverage, green is covered height, encoded by the caster.
uniform sampler2D flight_shadow : hint_default_black, filter_linear, repeat_disable;
uniform bool flight_shadow_active = false;

vec3 flight_shadow_tint(vec3 world) {
	if (!flight_shadow_active) { return vec3(1.); }
	vec2 uv = (world.xz + world.y * vec2(1.125, .625)) / vec2(20., 30.) + .5;
	vec2 border = abs(uv - .5);
	float fade = 1. - smoothstep(.45, .499, max(border.x, border.y));
	if (fade < .001) { return vec3(1.); }
	vec2 dx = vec2(.79, .36) / vec2(512., 768.);
	vec2 dy = vec2(-.36, .79) / vec2(512., 768.);
	vec2 mask = .25 * (texture(flight_shadow, uv + dx).rg + texture(flight_shadow, uv - dx).rg
		+ texture(flight_shadow, uv + dy).rg + texture(flight_shadow, uv - dy).rg);
	float height = mask.g * 8. / max(mask.r, .001) - 1.;
	float strength = fade * mask.r * smoothstep(.025, .145, height - world.y);
	return vec3(1.) - vec3(.46, .36, .25) * strength;
}
