shader_type spatial;
render_mode unshaded, fog_disabled, shadows_disabled, depth_test_disabled, depth_draw_never, cull_back;

// A closed crystal, extruded along the real path. UV stores small, fixed
// pixel offsets. Correct the stations for perspective once in the common
// camera, leaving the resulting 3D surface to each eye's normal projection.
#include "res://mr/filmic_signal.gdshaderinc"
uniform vec3 bright_delta;

void vertex() {
	float width = INSTANCE_CUSTOM.x;
	// A far, foreshortened trail may be shorter than its 7 px bevel.
	// Compress the accents before they cross. The endpoints stay fixed.
	float span = max(10., INSTANCE_CUSTOM.y);
	float depth_ratio = INSTANCE_CUSTOM.z;
	float fade = INSTANCE_CUSTOM.w;
	float along = VERTEX.y - UV.y / span;
	float scale = depth_ratio / max(0.05, mix(depth_ratio, 1.0, along));
	float radial = UV2.x;
	VERTEX = vec3((VERTEX.x * width + UV.x) * scale, -along * scale / depth_ratio,
			(VERTEX.z * width + radial) * scale);
	// A negative opacity selects the brighter state. Only that state
	// carries the amber chevrons (negative dye). Keep their shape fixed.
	if (fade < 0.) COLOR.rgb = clamp(COLOR.rgb + bright_delta * max(UV2.y, 0.), 0., 1.);
	else if (UV2.y < -0.5) COLOR.a = 0.;
	COLOR.a *= abs(fade);
}

void fragment() {
	ALBEDO = filmic_signal(COLOR.rgb);
	ALPHA = COLOR.a;
}
