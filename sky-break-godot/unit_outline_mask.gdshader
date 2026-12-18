shader_type spatial;
render_mode unshaded, fog_disabled, shadows_disabled;
uniform highp vec4 byte_encoding[64];
float encode_byte(float value) {
 int code=clamp(int(round(value)),0,255);
 return byte_encoding[code/4][code%4];
}
uniform float actor_id=0.0;
uniform float outline_opacity=1.0;
void fragment() {
 ALBEDO=vec3(encode_byte(actor_id),encode_byte(outline_opacity*255.0),0.0);
}
