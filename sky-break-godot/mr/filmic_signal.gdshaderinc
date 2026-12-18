// The gameplay environment applies its filmic curve to 3D geometry, while
// the original HUD used display RGB directly. Match those authored colors
// for luminous cues only. Fit to 1,024 Compatibility swatches at stage
// exposure 1.06 and white 6.0; leave the linear renderer's path unchanged.
vec3 filmic_signal(vec3 tint) {
	vec3 x = clamp(tint, vec3(0.), vec3(1.));
	vec3 signal_rgb = (.032231 + x * (.812630 + x * (-.829614 + x * .209933))) / (1. - .886 * x);
	return OUTPUT_IS_SRGB ? signal_rgb : x * x;
}
