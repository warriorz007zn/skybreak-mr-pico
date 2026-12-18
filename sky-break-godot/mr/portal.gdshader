shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled;

uniform sampler2D left_image : source_color, filter_linear, repeat_disable;
uniform sampler2D right_image : source_color, filter_linear, repeat_disable;
uniform bool stereo = false;
uniform vec2 cursor_px = vec2(-100.0);
uniform bool pressed = false;

void fragment() {
	vec3 pixel;
	// GL_OVR_multiview2 drivers may expose a signed view ID. Index 1 is the right eye.
	if (stereo && int(VIEW_INDEX) == 1) {
		pixel = texture(right_image, UV).rgb;
	} else {
		pixel = texture(left_image, UV).rgb;
	}
	// The input bridge hides the menu cursor during play. Skip its full
	// fragment cost in both eyes when the uniform contains the hidden sentinel.
	if (cursor_px.x > -16.0) {
		vec2 px = UV * vec2(540.0, 960.0);
		float d = length(px - cursor_px);
		float radius = pressed ? 7.0 : 11.0;
		float ring = abs(d - radius);
		vec3 ink = pressed ? vec3(1.0, 0.76, 0.21) : vec3(0.28, 0.98, 1.0);
		pixel = mix(pixel, vec3(0.015, 0.05, 0.08), (1.0 - smoothstep(2.2, 3.7, ring)) * 0.95);
		pixel = mix(pixel, ink, 1.0 - smoothstep(0.7, 1.7, ring));
		pixel = mix(pixel, vec3(1.0), 1.0 - smoothstep(1.2, 2.5, d));
	}
	ALBEDO = pixel;
}
