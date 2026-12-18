shader_type spatial;
render_mode unshaded, fog_disabled, shadows_disabled, depth_test_disabled, depth_draw_never, cull_back;

#include "res://mr/filmic_signal.gdshaderinc"
uniform vec3 gold;
uniform vec3 light;
uniform vec3 dark;
uniform vec3 ink;
uniform bool trail;

float inside(float d) {
	float ramp = max(.005, .4 * fwidth(d));
	return 1. - smoothstep(-ramp, ramp, d);
}

void fragment() {
	vec3 tint = gold;
	if (!trail) {
		// The three original golds. A polished ridge takes a little
		// of the light above the left shoulder as the chip tilts.
		vec3 n = normalize(NORMAL);
		vec3 key = normalize(vec3(-.74, .58, .49));
		float side = dot(n, key);
		float glint = pow(clamp(dot(n, normalize(VIEW + key)), .0, 1.), 31.);
		float face = inside(abs(UV.x) / 4.7 + abs(UV.y) / 6.3 - 1.);
		float bevel = 1. - inside(abs(UV.x) / 3.9 + abs(UV.y) / 5.5 - 1.);
		float ridge = 1. - smoothstep(.12, 1.1, abs(UV.x));
		float cut = inside(max(-UV.x / 3.9, UV.x / 3.9 + max(UV.y / 5.5, -UV.y / 4.9) - 1.));
		float notch = inside(max(abs(UV.x) - .6, abs(UV.y + .1) - 1.6));
		float fleck = inside(max(.8 - UV.y, max(-UV.x - 4.678 + .972 * UV.y, UV.x + 3.333 - .667 * UV.y)));
		tint = mix(gold, dark, .085 * (1. - side));
		tint = mix(tint, dark, cut * (.93 - .10 * side));
		float rim = clamp(-.11 * UV.x + .08 * UV.y, -.5, .5);
		tint = mix(tint, dark, bevel * max(.0, -rim));
		float sheen = fleck + glint * .45 + .30 * ridge + bevel * max(.0, rim);
		tint = mix(tint, light, min(sheen, 1.));
		tint = mix(ink, tint, face * (1. - notch));
	}
	ALBEDO = filmic_signal(tint);
	ALPHA = trail ? .22 : 1.;
}
