shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled;
uniform sampler2D weather : repeat_enable, filter_linear_mipmap;
#include "res://mr/ocean_haze.gdshaderinc"

// Three distant ridges and a circular atmosphere shell. The optical lookup
// stores cloud extinction, scattered sun, cirrus and island reflection masks.
uniform sampler2D cloud : repeat_disable, filter_linear_mipmap;
uniform float sea_time;
varying vec3 world;
varying flat vec3 stage_eye;
varying vec3 ridge;
varying float dome;
varying vec3 facing;

void vertex() {
	// The flyby has a fixed camera and moves this entire vista instead.
	// Keep elevation and eye in the same frame for the sea mist.
	stage_eye = CAMERA_POSITION_WORLD - MODEL_MATRIX[3].xyz;
	facing = NORMAL;
	world = mat3(MODEL_MATRIX) * VERTEX;
	dome = step(105.0, length(world.xz - vec2(0., 12.)));
	float depth = smoothstep(40.0, 83.0, -world.z);
	float sun = max(dot(NORMAL, normalize(vec3(-0.72, 0.64, -0.40))), 0.0);
	float mist = .20 + .66 * depth;
	vec3 cliff = vec3(.107, .177, .220) + vec3(.157, .116, .069) * sun;
	vec3 air = mix(vec3(.375, .503, .549), vec3(.728, .611, .545), depth);
	ridge = mix(cliff, air, mist);
	ridge += vec3(.16, .098, .043) * exp(-.008 * (world.x + 11.0) * (world.x + 11.0));
}

vec3 sky_colour(vec2 p) {
	// Drift only with game time, including in the settled offshore arena.
	vec2 uv = (p + vec2(40., 4.)) / vec2(80., 30.);
	vec2 drift = vec2(.17 * sin(.0027 * sea_time), 0.);
	// Keep the lower cloud bank in register with its reflection. Wind
	// combs the thin upper layer into longer, inclined filaments.
	vec2 air = texture(weather, p * vec2(.029, .078) - drift * .59).rg - .50;
	vec3 clouds = texture(cloud, uv - drift + air * vec2(.0018, .0038)).rgb;
	float shear = smoothstep(14., 22., p.y);
	vec2 high_uv = vec2(.45 + .0105 * p.x + .0032 * (p.y - 27.),
		.226 + .0248 * (p.y - 19.) + .0048 * p.x);
	high_uv.y += .013 * sin(.32 * p.x + .11 * p.y) + .025 * air.x;
	float cirrus = texture(cloud, high_uv - drift * .55).b;
	clouds.rg *= 1. - smoothstep(16., 23., p.y);
	clouds.b = mix(clouds.b, cirrus * (.82 + .45 * air.y), shear);
	clouds.b *= 1. - .58 * smoothstep(28., 44., p.y);
	clouds.r *= 1. + .47 * air.y * (1. - clouds.r);
	vec2 sun = p - vec2(-11., 3.65);
	float r2 = dot(sun, sun);
	float glow = 1.0 / (1.0 + r2 * .022);
	float height = smoothstep(1.5, 19.0, p.y);
	vec3 horizon = vec3(.946, .650, .433);
	vec3 skylight = mix(horizon, vec3(.155, .376, .621), height);
	skylight += vec3(.013, .093, .165) * (1.0 - abs(height * 2.0 - 1.0));
	skylight += glow * vec3(.143, .173, .102);
	skylight += vec3(.123, .113, .098) * clouds.b;
	vec3 shade = mix(vec3(.582, .375, .362), vec3(.222, .297, .409), smoothstep(2., 15., p.y));
	vec3 cloud_light = mix(vec3(.97, .524, .231), vec3(.64, .51, .434), height);
	skylight = mix(skylight, shade, clouds.r) + cloud_light * clouds.g;
	skylight += vec3(.36, .301, .186) * (1.0 - .75 * clouds.r) / (1.0 + .27 * r2);
	skylight = mix(skylight, vec3(.068, .183, .405), .75 * smoothstep(19., 44., p.y));
	// A narrow aureole and warmer solar limb preserve the original disk.
	skylight += vec3(.22, .16, .085) / (1. + .74 * r2 * r2);
	float disc = 1.0 - smoothstep(.80, 1.05, r2);
	float limb = sqrt(max(0., 1. - r2));
	vec3 sunlit = vec3(1.45, 1.24, .89) + vec3(.36, .39, .38) * limb;
	return mix(skylight, sunlit, disc * (1.0 - .86 * clouds.r));
}

void fragment() {
	vec3 tint;
	if (dome > .5) {
		vec3 ray = world - stage_eye;
		tint = sky_colour(ray.xy * (-77.0 / ray.z) + vec2(0., 6.5));
	} else {
		// Banks drift past static rock faces. The fine stone coordinates
		// descend along each 3D slope, independent of the offshore swell.
		vec2 uv = vec2(world.x + world.z * .36, world.y - world.z * .24);
		vec2 stone = texture(weather, uv * vec2(.111, .072)).rg - .50;
		vec2 bank = texture(weather, world.xy * vec2(.016, .068) - vec2(sea_time * .001, .0)).rg - .50;
		float coast = 1. - smoothstep(-.33, 1.33, world.y + 1.48 * bank.y + .32 * bank.x);
		float fog = mix(.78, .69 * coast + .077 * bank.x, smoothstep(-.38, .64, world.y));
		float texture_weight = (1. - fog) * (1. - smoothstep(56., 85., -world.z));
		tint = mix(ridge, ocean_mist(world, stage_eye), fog);
		vec2 detail = texture(weather, vec2(uv.x - .47 * world.z, uv.y) * vec2(.36, .161) + .018 * stone).rg - .50;
		// Talus stays cool on the sheltered slope. Longer grooves descend
		// under gravity, their warm faces peeking through the haze.
		vec3 slope = normalize(facing);
		vec2 drain = vec2(world.x + world.z * .12, world.y - world.z * .39);
		vec2 cuts = texture(weather, drain * vec2(.217, .071) + .08 * slope.xy + .038 * detail).rg - .50;
		vec3 n = normalize(slope + vec3(.52 * cuts.x, .31 * stone.y, .23 * detail.x));
		float sun = dot(n, normalize(vec3(-.73, .52, -.43)));
		float face = smoothstep(-.48, .64, sun + .20 * cuts.y);
		float crown = smoothstep(.26, 1.66, world.y + .4 * stone.x);
		float exposure = (1. - fog) * mix(1., .56, smoothstep(46., 84., -world.z));
		tint += vec3(.091, .082, .066) * texture_weight * (stone.x + .24 * stone.y + .47 * detail.x);
		tint += vec3(.149, .101, .061) * exposure * crown * (face - .19);
		tint -= vec3(.08, .083, .073) * exposure * crown * (1. - face) * (.48 - cuts.x);
	}
	ALBEDO = OUTPUT_IS_SRGB ? tint : tint * tint;
}
