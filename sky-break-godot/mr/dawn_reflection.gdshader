shader_type sky;

// The backdrop is geometry. This stationary HDR sky is used only to filter
// image-based lighting for metal, paint and glass. No per-eye sky pass.
// The bright breaks in the overcast and lower turquoise hemisphere are
// picked up by different facets as the aircraft roll.
uniform sampler2D marine : filter_linear_mipmap, repeat_enable;
uniform sampler2D cloud_field : filter_linear_mipmap, repeat_disable;

void sky() {
	vec3 ray = normalize(EYEDIR);
	vec2 uv = ray.xz / max(abs(ray.y) + .11, .12);
	vec4 wind = textureLod(marine, uv * vec2(.112, .22), 1.);
	vec3 surface = mix(vec3(.009, .043, .085), vec3(.066, .209, .254), wind.b);
	vec3 blue = mix(vec3(.57, .756, .91), vec3(.109, .287, .562), smoothstep(.0, .82, ray.y));
	vec3 silver = vec3(1.0, .857, .696);
	float layer = smoothstep(.48, .78, wind.b * .65 + wind.a * .35);
	float seam = smoothstep(.09, .27, ray.y);
	blue = mix(blue, silver * .75, layer * .64 * seam);
	vec2 delta = (ray.xy * (77. / max(.10, -ray.z)) + vec2(40., 5.5)) / vec2(80., 30.);
	vec3 clouds = textureLod(cloud_field, delta, 0.).rgb;
	float front = smoothstep(.76, .94, -ray.z) * (1. - smoothstep(.22, .32, ray.y));
	float light = max(0., dot(ray, normalize(vec3(-11., 2.4, -77.))));
	vec3 horizon = mix(vec3(.74, .47, .247), vec3(.34, .34, .390), clouds.r);
	blue = mix(blue, horizon + silver * (.46 * clouds.g + .13 * clouds.b), front);
	float sky_mask = smoothstep(-.018, .027, ray.y + .017 * (wind.g - .5));
	vec3 reflected = mix(surface, blue, sky_mask);
	// Sky radiance is linear and deliberately extends above display white.
	reflected += vec3(1., .665, .332) * (.86 * pow(light, 33.) + 13.0 * pow(light, 1850.));
	reflected += vec3(1., .797, .629) * pow(max(0., dot(ray, normalize(vec3(-.72, .64, -.4)))), 21.) * 1.24;
	COLOR = reflected;
}
