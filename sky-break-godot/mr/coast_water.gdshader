shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled;
uniform sampler2D weather : repeat_enable, filter_linear_mipmap;
#include "res://mr/ocean_haze.gdshaderinc"
#include "res://mr/flight_shadow.gdshaderinc"

// World-space ocean. No screen/depth copies, transparent pass, wall clock
// or per-eye simulation. Colour math is perceptual for the GLES target.
uniform sampler2D wind : repeat_enable, filter_linear_mipmap;
uniform sampler2D capillary : repeat_enable, filter_linear_mipmap;
uniform sampler2D littoral : repeat_disable, filter_linear_mipmap;
uniform sampler2D cloud : repeat_disable, filter_linear_mipmap;
uniform float scroll;
uniform float sea_time;
varying vec3 world;
varying flat vec3 stage_eye;
varying vec2 slope;

void vertex() {
	// The flyby has a fixed camera and moves this entire vista instead.
	// Keep elevation and eye in the same frame for the sea mist.
	stage_eye = CAMERA_POSITION_WORLD - MODEL_MATRIX[3].xyz;
	vec2 p = VERTEX.xz - vec2(0.0, scroll);
	// Three crossing swells. The maximum displacement is 0.03 world units,
	// below the quay top and the arena lip. Never move the shore itself.
	vec2 k0 = vec2(.88, 2.17);
	vec2 k1 = vec2(2.74, -1.09);
	vec2 k2 = vec2(-1.52, 3.71);
	vec3 phases = vec3(dot(p, k0), dot(p, k1), dot(p, k2)) - sea_time * vec3(1.62, 1.93, 2.27);
	vec3 amplitudes = vec3(.014, .009, .007) * (1.0 - smoothstep(11., 36., -VERTEX.z));
	VERTEX.y += dot(amplitudes, sin(phases));
	vec3 d = cos(phases) * amplitudes;
	slope = k0 * d.x + k1 * d.y + k2 * d.z;
	world = mat3(MODEL_MATRIX) * VERTEX;
}

vec2 coast_uv(vec2 p) {
	return (p + vec2(12.0, 240.0)) / vec2(24.0, 256.0);
}

float wake(vec2 p, float radius, float gust) {
	// The two authored hulls displace a thin V of disturbed water astern.
	float across = abs(p.x) - radius - .145 * p.y + .24 * gust;
	float arms = 1.0 - smoothstep(.015, .28 + .024 * clamp(p.y, .0, 7.), abs(across));
	float keel = 1.0 - smoothstep(.0, radius * 1.15, abs(p.x));
	return (.74 * arms + .38 * keel) * smoothstep(-.2, .4, p.y) * (1.0 - smoothstep(.5, 6.8, p.y));
}

float headland(vec2 ray, float distance, float slot) {
	// A reflected ray meets one strip of the island visibility field.
	vec2 hit = world.xy + ray * max(0., distance);
	vec2 uv = (vec2(hit.x, clamp(hit.y, -1.3, 7.7)) + vec2(40., 2. + slot)) / vec2(80., 30.);
	float mask = textureLod(cloud, uv, 1.).a;
	return mask * (1. - smoothstep(6.9, 7.65, hit.y)) * smoothstep(0., 2., distance);
}

// Project the octagonal harbour beacon and the two lamps on each quay
// in ambient.gd through the moving facets below the actual fixtures.
float harbour_glow(vec2 chart, vec3 view, vec2 distortion) {
	if (chart.x > -2.6 || chart.y > -47. || chart.y < -142.) {
		return 0.;
	}
	vec2 ray = view.xz / max(.18, view.y);
	float z = -58.5;
	float height = 1.194;
	float power = .030;
	if (chart.y > -79.) {
		float sweep = .5 + .5 * cos(1.95 * sea_time + atan(view.x, view.z));
		power += .208 * pow(sweep, 7.);
	} else {
		height = 1.47;
		float projected = chart.y - height * ray.y;
		float centre = -99. - 18. * clamp(round((-projected - 99.) / 18.), .0, 2.);
		z = centre + (projected > centre ? 3.518 : -3.382);
		power = .108;
	}
	vec2 offset = chart - vec2(-5.65, z) - height * (ray - distortion);
	vec2 spot = offset * vec2(5.2, 3.8 / (1. + max(.0, ray.y)));
	return power / (1. + dot(spot, spot));
}

void fragment() {
	vec2 chart = world.xz - vec2(0., scroll);
	float far_z = -world.z;
	float orthogonal = PROJECTION_MATRIX[3][3];
	vec3 view = normalize(mix(stage_eye - world, vec3(0., 23., 15.), orthogonal));
	// Independent advection of two rotated scales of wind sea. Use a third,
	// slower swell to break regularity and modulate surface roughness.
	vec4 broad = texture(wind, chart * vec2(.021, .029) - vec2(.002, .004) * sea_time);
	vec4 waves = texture(wind, chart * vec2(.076, .118) - vec2(.019, .043) * sea_time + .048 * broad.rg);
	vec4 ripple = texture(wind, vec2(.295 * chart.y, -.217 * chart.x) + vec2(-.060, .012) * sea_time);
	// Distort the moving light paths but filter against their physical
	// footprint. Differentiating the warp smears foam into painted streaks.
	vec2 short_uv = chart * vec2(.201, .296);
	vec4 short_sea = textureGrad(capillary, short_uv - vec2(.014, .048) * sea_time + .009 * waves.rb,
		dFdx(short_uv), dFdy(short_uv));
	vec2 fine_uv = mat2(vec2(.52, -.36), vec2(.36, .52)) * chart;
	vec4 films = textureGrad(capillary, fine_uv + vec2(.054, -.048) * sea_time + .005 * short_sea.rg,
		dFdx(fine_uv), dFdy(fine_uv));
	vec2 grad = slope + (waves.rg - .5) * vec2(.21, .29) + vec2(.5 - ripple.g, ripple.r - .5) * .143;
	grad += (short_sea.rg - .5) * vec2(.089, .131);
	grad += (films.rg - .5) * vec2(.047, .059);
	vec3 n = normalize(vec3(-grad.x, 1., -grad.y));
	float ndv = clamp(dot(n, view), 0., 1.);
	vec3 reflected = reflect(-view, n);
	vec3 bent = refract(-view, n, .75188);

	// The real coastline, pillars, decks and arena create a shallow-water
	// channel and projected occlusion. Bend light into this data directly.
	vec4 coast = texture(littoral, coast_uv(chart));
	float d = 4.0 * coast.r * coast.r;
	float water_depth = .071 + .085 * d + .17 * broad.a;
	vec2 seabed = chart + water_depth * bent.xz / max(.58, -bent.y);
	float sand = texture(littoral, coast_uv(seabed)).r;
	float lowland = 1.0 - smoothstep(.12, .74, sand + .27 * (broad.b - .5));
	float reach = 1.0 - smoothstep(9., 25., far_z);
	float refracted = lowland * reach;
	float silt = broad.a * .64 + broad.b * .36;
	vec3 body = mix(vec3(.014, .117, .184), vec3(.047, .272, .375), silt);
	float caustic = smoothstep(.22, .85, short_sea.b * .84 + films.b * .16);
	body = mix(body, vec3(.035, .256, .302) + vec3(.096, .160, .080) * (caustic * .56 + silt), refracted);
	body += vec3(.041, .098, .125) * (waves.b - .5);
	body += vec3(.021, .027, .031) * ((ripple.b - .5) + .22 * (short_sea.g - .5));
	float fresnel = .027 + .973 * pow(1.0 - ndv, 5.0);
	vec3 sky = mix(vec3(.932, .679, .464), vec3(.208, .43, .624), smoothstep(.06, .48, reflected.y));
	if (orthogonal < .5 && far_z > .0) {
		// Reflected rays sample the same drifting cloud volume as the dome.
		// Prefilter the rough specular cone to tame high-frequency glints.
		float distance = max(.0, 77. + world.z - stage_eye.z);
		vec2 hit = world.xy - stage_eye.xy + vec2(.0, 6.5);
		hit += reflected.xy * distance / max(.1, -reflected.z);
		vec2 uv = (hit + vec2(40., 4.)) / vec2(80., 30.);
		uv.x -= .17 * sin(.0027 * sea_time);
		vec2 extinction = textureLod(cloud, uv, 3.4).rg;
		float cone = smoothstep(.0, 7., far_z) * (1. - smoothstep(16., 24., hit.y));
		vec3 reflected_cloud = mix(vec3(.605, .414, .345), vec3(.231, .300, .417), smoothstep(3., 15., hit.y));
		sky += ((reflected_cloud - sky) * extinction.r + vec3(.67, .49, .35) * extinction.g) * cone * .77;
	}
	// A low facet looking below the horizon sees adjacent blue water.
	float masking = smoothstep(-.12, .076, reflected.y);
	sky = mix(vec3(.154, .292, .361), sky, .45 + .55 * masking);
	vec3 tint = mix(body, sky, fresnel);
	tint += vec3(.143, .20, .248) * (.65 - ndv) * .42;

	// Two projected slopes give the short top-down and trailing low-angle
	// reflections, both sampled through the same moving normals.
	vec2 distortion = n.xz * vec2(1.52, 2.61) + .13 * (waves.ba - .5);
	vec4 mirrored = texture(littoral, coast_uv(chart + distortion));
	float hull = mix(mirrored.a, mirrored.b, orthogonal);
	tint = mix(tint, vec3(.050, .125, .169), hull * (.71 + .27 * fresnel) * reach);
	tint *= 1.0 - .38 * coast.g * reach;

	float surf = d + (waves.b - .5) * .27 + (ripple.b - .5) * .17 + .068 * (short_sea.b - .5);
	float spray = 1.0 - smoothstep(.015, .18, abs(surf - .109));
	float lap = .38 + .18 * sin(2.26 * sea_time + 4.1 * broad.b + 2.05 * waves.r);
	spray += (1.0 - smoothstep(.01, .12, abs(surf - lap))) * .57;
	float disturbance = wake(chart - vec2(-4., -166.1), .50, waves.r - .5)
		+ wake(chart - vec2(4.5, -184.), .86, waves.r - .5);
	// Fresher, aerated fingers within the broader wash. Both layers
	// converge smoothly to the average with increasing distance.
	float bubbles = smoothstep(.32, .72, waves.b * .18 + ripple.b * .21 + short_sea.a * .42 + films.a * .19);
	float lace = 1. - smoothstep(.016, .14, abs(.426 - short_sea.b * .52 - films.b * .48));
	bubbles *= .78 + .29 * lace + 1.13 * (films.a - .5);
	float surge = smoothstep(.71, .88, waves.b) * smoothstep(.66, .81, short_sea.a);
	float foam = clamp((spray + disturbance) * bubbles + .087 * surge, 0., 1.);
	tint = mix(tint, vec3(.676, .807, .779), foam * .80 * reach);
	tint *= flight_shadow_tint(world);
	tint += vec3(1., .674, .307) * harbour_glow(chart, view, distortion);

	// Curved facets catch the low-angle sun. The broad, dim strip on the
	// left also survives the steep orthographic angle of the miniature.
	float band = world.x + 4.37 - world.z * .108 + (broad.r - .5) * 1.45;
	float ribbon = 1.0 / (1.0 + band * band * .88);
	float glint = smoothstep(.019, .147, grad.y + .045 * (waves.a - .5));
	float scatter = ribbon * (.055 + glint * (.16 + .34 * glint)) * (.68 + .58 * broad.a);
	float reflection = scatter;
	if (orthogonal < .5) {
		vec3 light = normalize(stage_eye + vec3(-11., -2.85, -77.) - world);
		float half_dot = clamp(dot(n, normalize(light + view)), 0., 1.);
		reflection = .165 * pow(half_dot, 119.) + .52 * pow(half_dot, 645.) + .16 * scatter;
	}
	reflection *= 1. - .78 * coast.g;
	float ridge = .0;
	if (far_z > 9. && orthogonal < .5) {
		vec3 r = mix(vec3(-view.x, view.y, -view.z), reflected, .49);
		vec2 ray = r.xy / max(.06, -r.z);
		ridge = max(headland(ray, 47. - far_z, .0),
			max(.78 * headland(ray, 60. - far_z, 10.), .32 * headland(ray, 76. - far_z, 20.)));
		ridge *= smoothstep(9., 21., far_z);
	}
	// Aerial perspective stays continuous across moving district boundaries.
	if (far_z > 9.) {
		// Project quay and pier height into mist as well as their ground
		// contacts. A wider filter stops distant posts cutting hard shapes
		// into the sun path as that part of the coast moves into view.
		vec2 bank = chart + .659 * view.xz / max(.09, view.y);
		float hills = textureLod(littoral, coast_uv(bank), 5.08).r;
		float open_sea = min(smoothstep(.23, .97, coast.r), smoothstep(.35, .928, hills));
		float haze = mix(1. - reach, smoothstep(10.8, 50., far_z) * .84, open_sea);
		tint = mix(tint, vec3(.153, .247, .304), ridge * .68);
		tint = mix(tint, ocean_mist(world, stage_eye), haze);
		reflection *= (1. - .86 * ridge) * mix(reach, 1. - .65 * haze, open_sea);
	}
	tint += vec3(1.0, .68, .362) * reflection;
	ALBEDO = OUTPUT_IS_SRGB ? tint : tint * tint;
}
