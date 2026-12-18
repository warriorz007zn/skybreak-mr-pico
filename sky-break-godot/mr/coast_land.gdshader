shader_type spatial;
render_mode unshaded, fog_disabled, cull_back;

#include "res://mr/architecture_wind.gdshaderinc"
#include "res://mr/flight_shadow.gdshaderinc"
#include "res://mr/ambient_bounce.gdshaderinc"

uniform sampler2D weather : repeat_enable, filter_linear_mipmap;
#include "res://mr/ocean_haze.gdshaderinc"
uniform sampler2D materials : repeat_enable, filter_linear_mipmap;
uniform sampler2D ground_shadow : repeat_disable, filter_linear_mipmap;
uniform bool runway;
varying vec3 district;
varying vec3 world;
varying vec3 world_normal;
varying vec2 chart;

void vertex() {
	VERTEX = coast_wind(VERTEX, UV, UV2);
	if (UV.x == 9.0) {
		NORMAL.xy = coast_rotor(UV) * NORMAL.xy;
	}
	district = VERTEX;
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = NORMAL;
	// Anchor variation to the route. Adjacent chunks share the same chart.
	float travel = min(elapsed, 78.0) + 4.0 * (1.0 - exp(-max(0.0, elapsed - 78.0) * 0.25));
	float district_z = round((MODEL_MATRIX[3].z - 9.0 - travel * 2.75) / 18.0);
	chart = district.xz + vec2(0.0, 9.0 + district_z * 18.0);
}

// Analytically antialias all panel seams before the shoulder view minifies them.
float joint(float v, float width) {
	float pixel = max(0.001, fwidth(v));
	return (1.0 - smoothstep(width - pixel * 0.4, width + pixel * 0.65,
			abs(fract(v + 0.5) - 0.5))) * (1.0 - smoothstep(0.24, 0.75, pixel));
}

void fragment() {
	// Each triangle has one of the 16 surfaces from architecture.py.
	int kind = int(UV.x + 0.5);
	vec3 n = normalize(world_normal);
	vec3 a = abs(n);
	vec2 p = a.y > max(a.x, a.z) ? chart : vec2(a.x > a.z ? chart.y : chart.x, district.y);
	vec4 stone = texture(materials, p * 0.13);
	vec3 cloud = texture(weather, p * 0.096).rgb;
	float fine = stone.r - 0.5;
	float stain = stone.g - 0.50;
	float salt = cloud.g - 0.5;
	float rough = 0.70;
	float metal = 0.03;
	float relief = 0.22;
	float contact_scale = 1.0;
	vec3 paint = COLOR.rgb;
	float grain = 1.0 + fine * 0.46 + stain * 0.30 + salt * 0.22;
	float base = 1.0 - smoothstep(-0.187, -0.12, district.y);
	float edge = abs(district.x);
	float wet = 0.0;
	// Wet concrete, runway asphalt and apron slabs have different joint grids.
	if (kind == 0 && UV2.y < -4.5) {
		// Salt streaks follow gravity on the separate limestone courses.
		float runoff = texture(materials, p * vec2(.59,.049)).g;
		float salt_line = 1.0 - smoothstep(-.071,.123,district.y + (runoff-.5)*.079);
		grain = .91 + .57 * fine + .24 * stain + .23 * (runoff-.5);
		grain *= 1.0 - .25 * salt_line;
		rough = .72 - .31 * salt_line;
		relief = .32;
	} else if (kind == 0 || kind == 1 || kind == 11 || kind == 12) {
		vec2 slab = chart * vec2(1.18, 0.83);
		float seam = max(joint(slab.x, 0.013), joint(slab.y, 0.011));
		if (kind == 11) {
			// Paired, stepped rubber striations interrupt the resurfaced patches.
			float track = abs(edge - 0.51 + salt * 0.056);
			float brake = (1.0 - smoothstep(0.028, 0.140, track))
						+ (1.0 - smoothstep(0.016, 0.044, abs(track - 0.164))) * 0.58;
			float tire = texture(materials, chart * vec2(0.52, 0.034)).g;
			seam = max(joint(chart.y * 0.53, 0.008), joint(chart.x / 0.92 + 0.5, 0.009));
			paint = mix(paint, vec3(0.34, 0.384, 0.396), 0.66);
			wet = 1.0 - smoothstep(-0.26, -0.075, stain + salt * 0.47 + fine * 0.19);
			grain *= (1.0 - brake * tire * 0.42) * (1.0 - seam * 0.14 - wet * 0.115);
			grain *= 1.0 - 0.17 * smoothstep(1.18, 1.40, edge);
			rough = mix(0.78, 0.26, wet);
		} else {
			float speck = texture(weather, (floor(slab) + 0.5) * 0.09).r;
			grain *= 1.0 - seam * 0.23 + 0.38 * (speck - 0.5);
			wet = 1.0 - smoothstep(-0.32, -0.14, stain + salt * 0.31 + fine * 0.12);
			rough = clamp(0.59 + stain * 0.70, 0.24, 0.84);
		}
	} else if (kind == 15 && UV2.y < -3.5) {
		// Chipped enamel at the sill and zinc corners of the cargo.
		float sill = clamp(-UV2.y - 4.0, 0.0, 1.0);
		float edge_wear = 1.0 - smoothstep(.012,.143, min(sill,1.0-sill));
		vec2 streak = texture(materials, p * vec2(.43,.046)).rg;
		float oxide = edge_wear * smoothstep(.445,.724,streak.x + .55*fine);
		paint = mix(paint, vec3(.412,.243,.161), oxide*.52);
		paint = mix(paint, vec3(.61,.67,.68), .15*edge_wear*(1.0-oxide));
		grain = .902 + .14*sill + fine*.29 + stain*.33 + (streak.y-.5)*.31;
		rough = .42 + .31*oxide + .13*stain;
		metal = .40 - .28*oxide;
		relief = .107 + .162*oxide;
	} else if (kind == 2 || kind == 15) {
		// Folded zinc and enamel. Narrow ribs are filtered into a broad sheen.
		float ribs = joint(p.y * 8.45, 0.085);
		float fascia = joint(p.x * 3.90, 0.031);
		float wear = kind == 2 ? ribs * 0.16 + fascia * 0.115 : fascia * 0.05;
		float chalk = smoothstep(0.017, 0.33, stain+salt+fine*.19);
		paint = mix(paint, vec3(.68,.68,.63), chalk * 0.143);
		grain = 1.0 + fine * 0.18 + stain * 0.33 + salt * 0.25 - wear;
		rough = 0.43 + wear * 0.29 + stain * 0.23;
		metal = kind == 2 ? 0.48 : 0.24;
		relief = 0.081;
	} else if (kind == 3 || kind == 13) {
		rough = 0.40 + stain * 0.23;
		metal = 0.56;
		relief = 0.11;
		if (kind == 13) {
			float seal = max(joint(p.y * 1.33, 0.017), joint(p.x * 2.04 + 0.5, 0.011));
			grain *= 1.0 - 0.19 * seal;
			wet = 1.0 - smoothstep(-0.25, -.08, stain + salt * .38 + fine * .19);
			rough *= 1.0 - .43 * wet;
		}
	} else if (kind == 4) {
		rough = 0.19;
		metal = 0.24;
		relief = 0.035;
		grain = 1.0 + salt * 0.32;
	} else if (kind == 5 || kind == 8 || kind == 14) {
		vec3 grass = texture(materials, p * 0.365).rgb;
		// Share one sediment gradient across the crest of the riprap,
		// the small sand shelf and the actual turf surface.
		if (kind == 14) {
			paint = vec3(.471,.608,.565);
		}
		paint = mix(paint, vec3(0.44, 0.46, 0.28), 0.12 + 0.51 * smoothstep(0.07, 0.48, stain + salt));
		float dryness = smoothstep(-0.15, 0.43, grass.g - 0.5 + salt + stain);
		paint = mix(paint * vec3(0.78, 0.92, 0.78), vec3(.53,.52,.295), dryness * .47);
		if (runway && kind == 5) {
			float shoulder = 1.0 - smoothstep(1.49,1.79,edge+fine*.184+stain*.44);
			paint = mix(paint, vec3(.44,.395,.33), shoulder*.74);
		}
		grain *= 0.87 + 0.33 * grass.r + (grass.g - 0.5) * 0.18;
		rough = 0.96;
		relief = 0.38;
		if (kind == 8 || UV2.y < -.5) {
			// A softer waxy surface on foliage, leaving the root shaded.
			base = 1.0 - smoothstep(-.301,-.242,district.y);
			float tip = kind == 8 ? UV.y : smoothstep(-.288,-.172,district.y);
			paint *= mix(vec3(.83,.87,.89),vec3(1.102,1.077,.97),tip);
			rough = .757;
			relief = .147;
		} else {
			float bank = district.x - (runway ? -4.0 : 4.0 - district.z * (16.0 / 18.0));
			float margin = bank + .32 * stain + .236 * (grass.g - .5) + .127 * fine + .16 * salt;
			float sand = 1.0 - smoothstep(.036,.274,margin);
			wet = sand * (1.0 - smoothstep(-.267,.145,margin));
			contact_scale -= .235 * sand;
			paint = mix(paint,vec3(.673,.632,.518),sand);
			grain *= 1.0 - .294 * wet + sand * (.38 * fine + .14 * salt);
			rough -= .54 * wet + .11 * sand;
		}
	} else if (kind == 6) {
		// Rough stone faces darken and pick up cool reflected sky at the waterline.
		float high = smoothstep(-0.375, -0.231, district.y + fine * 0.042);
		if (UV2.y < -.5) {
			base = 1.0 - smoothstep(-.328,-.263,district.y);
			contact_scale = .91;
		}
		grain *= 0.72 + high * 0.31 + 0.28 * fine;
		rough = mix(0.35, 0.87, high);
		relief = 0.43;
	} else if (kind == 7) {
		// Distinct plank axes and waterlogged vertical piling. The
		// radial coordinate on a sawn end is interpolated from its hub.
		float cut = -UV2.y;
		bool post = cut >= 3.0;
		bool along_z = cut >= 2.0 && !post;
		bool end_grain = post ? a.y>.79 : (along_z ? a.z>.86 : a.x>.86);
		vec2 board = along_z ? chart.yx : chart;
		if (post) {
			board = vec2(district.y, a.x>a.z ? chart.y : chart.x);
		} else if (a.y < .65) {
			board.y = district.y;
		}
		float seed = post ? .155 : fract(cut);
		vec2 fiber = texture(materials, board * vec2(.096,1.13)+seed).rg;
		vec2 long_fiber = texture(materials, board * vec2(.149,.347) + seed*.759).rg;
		vec2 swirl = fract(board * vec2(.86,2.37) + seed * vec2(6.17,7.131)) - .5;
		float radius = dot(swirl,swirl) * 179.0;
		float knot = post ? 0.0 : (1.0 - smoothstep(.03,2.6,radius));
		float bend = board.y * (32.0+10.0*seed) + .74*fiber.y + 2.25*long_fiber.g + .18*salt;
		bend += knot * (swirl.y*14.0 + swirl.x*2.1);
		if (end_grain) {
			bend = post ? 7.86*(cut-3.0) : bend*1.37;
			bend += .91*stain + .23*fiber.y;
		}
		float visible = 1.0 - smoothstep(.16,.68,fwidth(bend));
		float rings = sin(bend*6.283185) * visible * (.45 + long_fiber.r);
		float patina = smoothstep(.42,.70,fiber.y+.36*stain);
		wet = 1.0 - smoothstep(-.322,-.161,district.y+stain*.048+salt*.052);
		grain = 1.0 + (fiber.r-.5)*.71 + (long_fiber.g-.5)*.33 + rings*(end_grain ? .113 : .076);
		grain *= 1.0 + .25*fine - .26*wet - .19*knot*knot;
		paint = mix(paint,vec3(.55,.516,.45),patina*.29);
		paint = mix(paint,vec3(.25,.313,.226),wet*.33);
		rough = .61 + stain*.17 - wet*.34;
		relief = .21;
		if (cut > .5) {
			base *= 1.0 - smoothstep(-.203,-.159,district.y);
		}
	} else if (kind == 10) {
		paint *= vec3(0.89, 0.93, 0.97);
		grain = 0.96 + fine * 0.52 + stain * 0.29;
	}

	// Tangent directions follow the material, avoiding a screen-space shimmer.
	vec3 bump = a.y > max(a.x, a.z) ? vec3(stone.b - 0.5, 0.0, stone.a - 0.5)
								  : vec3(stone.b - 0.5, stone.a - 0.5, 0.0);
	n = normalize(n + bump * relief * (1.0 - .67 * wet));
	// Ground and exposed elevated surfaces share a lookup but have
	// different visibility. This preserves the shade beneath the bridge.
	vec2 size = vec2(textureSize(ground_shadow, 0));
	vec2 uv = (district.xz / 18.0 + 0.5) * vec2(1.0, size.x / size.y);
	vec2 lightmap = texture(ground_shadow, UV2.y > 0.5 ? vec2(UV.y, UV2.x) : uv).rg;
	base = max(base, step(0.5, UV2.y));
	float occ = mix(UV.y, lightmap.g, base) * contact_scale;
	float sunlight = mix(UV2.x, 1.0 - lightmap.r, base);
	if (kind == 15 && UV2.y < -3.5) {
		// Skylight bounces between adjacent corrugations.
		occ *= .64;
		sunlight = .14 + .83 * sunlight;
	}
	if (kind == 8 || kind == 9) {
		occ = 0.045;
		sunlight = 0.96;
	}
	vec3 key = normalize(vec3(-0.72, 0.64, -0.40));
	vec3 v = normalize(mat3(INV_VIEW_MATRIX) * VIEW);
	vec3 h = normalize(key + v);
	float ndl = max(dot(key, n), 0.0);
	float fresnel = pow(1.0 - clamp(dot(n, v), 0.0, 1.0), 4.0);
	vec3 refl = reflect(-v, n);
	vec3 sky = mix(vec3(0.079, 0.132, 0.15), vec3(0.50, 0.625, 0.74), smoothstep(-0.11, 0.255, refl.y));
	sky += vec3(0.42, 0.26, 0.142) * pow(1.0 - clamp(abs(refl.y), 0., 1.), 6.);
	float dawn = max(dot(refl, normalize(vec3(-.246, .096, -.965))),0.);
	sky += vec3(.75,.496,.28)*pow(dawn,72.);
	float broad = pow(max(dot(h, n), 0.0), 5.0 + 1.35 / (rough * rough * rough));
	float direct = (0.21 + sunlight * 0.79) * ndl;
	float height = smoothstep(-0.27, 0.42, district.y);
	float exposure = mix(0.77, 0.96, height);
	vec3 fill = mix(vec3(0.16, 0.225, 0.306), vec3(0.26, 0.361, 0.456), n.y * 0.5 + 0.5);
	vec3 diffuse = fill + vec3(0.87, 0.628, 0.363) * direct;
	if (kind == 8 || (kind == 5 && UV2.y < -.5)) {
		// Thin leaf tissue transmits light through the lee side of a frond.
		diffuse += vec3(.168,.204,.078) * (1.0 - ndl) * (.52 + .48 * sunlight);
	} else if (kind == 6) {
		diffuse += vec3(.061,.095,.115) * (1.0 - ndl);
	}
	vec3 tint = paint * grain * diffuse * exposure;
	tint += sky * (0.029 + 0.12 * metal + 0.25 * fresnel) * (1.0 - rough);
	tint += vec3(0.96, 0.75, 0.47) * broad * (0.108 + 0.36 * metal) * sunlight * (1.0 - rough);
	tint += sky * wet * sunlight * (.025 + .146 * fresnel);
	if (kind == 4) {
		tint = mix(tint, sky * (.86 + .25 * salt), 0.34 + fresnel * 0.37);
	}
	tint *= 1.0 - vec3(0.56, 0.49, 0.42) * occ;
	tint *= flight_shadow_tint(world);
	tint = coastal_firelight(vec3(chart.x, district.y, chart.y), n, tint, grain, elapsed);
	if (kind == 4 && UV2.y < -5.5) {
		// The fixed inner glass glows behind the eight real sweep panels.
		// Match their clock, facing and falloff from ambient_lamps.gdshader.
		vec2 radial = normalize(district.xz - vec2(-5.65,4.5));
		float angle = elapsed * 1.95;
		float pulse = .5 + .5 * dot(radial, vec2(-sin(angle),cos(angle)));
		float core = 1.0 - smoothstep(.0,.102,abs(district.y-.813));
		float flux = .18 + .28*core + .41*pow(max(pulse,.0),7.0);
		tint += vec3(.92,.66,.35) * flux * (1.0-.44*abs(n.y));
	}
	tint = mix(tint, ocean_mist(world, CAMERA_POSITION_WORLD), smoothstep(7.5, 25.0, -world.z));
	ALBEDO = OUTPUT_IS_SRGB ? tint : tint * tint;
}
