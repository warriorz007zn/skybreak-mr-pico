shader_type spatial;
render_mode unshaded, fog_disabled, shadows_disabled, cull_back, depth_test_disabled, depth_draw_never;

#include "res://mr/filmic_signal.gdshaderinc"

uniform vec3 paint;
uniform int style;

// Antialias internal bevels at the actual eye resolution. Outer coverage
// comes from the real silhouette, with MSAA where the player selects it.
float band(float threshold, float coordinate) {
	float width = max(.08, fwidth(coordinate) * .42);
	return smoothstep(threshold - width, threshold + width, coordinate);
}

void fragment() {
	bool pearl = style < 4 && style != 2;
	vec3 dome = normalize(NORMAL);
	vec3 facet = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	if (facet.z < 0.) {
		facet = -facet;
	}
	vec3 n = pearl ? dome : normalize(mix(dome, facet, .69));
	vec3 key = normalize(vec3(-.69, .64, .31));
	float light = clamp(dot(n, key), -.71, 1.);
	float grazing = 1. - clamp(dot(n, VIEW), .0, 1.);
	float radius = length(UV);
	float inside = style == 2 ? UV2.x * 23. : radius;
	float core = style == 2 ? 16.4 : (style == 3 ? 6.4 : (style < 4 ? 9.4 : 6.18));
	float pigment = band(1.38, UV2.y);
	if (style < 4) {
		float seam = style == 2 ? 19.8 : (style == 3 ? 9.80 : 12.8);
		pigment = 1. - band(seam, inside);
		if (style == 3) {
			pigment += .30 * (1. - band(.52, abs(radius - 13.5)));
		}
	}

	// The bevel reflects a warm, high key and a little light from below.
	// Bound its luminance so the sole white target always stays central.
	float glint = pow(clamp(dot(n, normalize(key + VIEW * .27)), .0, 1.), 25.);
	float bounce = pow(clamp(dot(n, normalize(vec3(.27, -.87, .48))), .0, 1.), 11.);
	vec3 edge = vec3(.041, .061, .120) + vec3(.047, .052, .087) * (1. + light) * .57;
	vec3 glass = paint * (.84 + .30 * light + .14 * grazing + .17 * bounce);
	glass += vec3(.31, .28, .235) * glint;
	glass += paint * .13 * (1. - smoothstep(.68, 1., UV2.x));
	glass = min(glass, vec3(1.));
	glass *= min(1., .748 / max(.01, dot(glass, vec3(.2126, .7152, .0722))));

	// Smooth normals continue across the facets at the luminous centre.
	float radial = min(1., inside / core);
	float shade = radial * radial * clamp(.75 - 1.12 * dot(dome, key), .0, 1.);
	vec3 centre = mix(vec3(1., .965, .973), mix(paint, vec3(1.), .70), shade);
	float sheen = pow(clamp(dot(dome, normalize(VIEW + vec3(-.32, .34, .0))), .0, 1.), 39.);
	centre += vec3(.068, .125, .116) * sheen;
	vec3 tint = mix(edge, glass, clamp(pigment, .0, 1.));
	tint = mix(centre, tint, band(core, inside));
	ALBEDO = filmic_signal(tint);
	ALPHA = 1.;
}
