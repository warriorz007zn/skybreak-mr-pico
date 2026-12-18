shader_type spatial;
render_mode unshaded, fog_disabled, shadows_disabled, depth_draw_never, depth_test_disabled, cull_disabled;
// R26: exact area coverage for a <= half-pixel inner stroke of the visible ID grid.
// No main-depth texture, extra render target or additional texture taps.
uniform sampler2D actor_mask : filter_nearest, repeat_disable;
uniform float width_px=0.5;
uniform vec3 line_color : source_color=vec3(0.025,0.035,0.045);
void vertex() {POSITION=vec4(VERTEX.xy,1.0,1.0);}
float different_id(ivec2 p, ivec2 size, float id) {
 if (any(lessThan(p,ivec2(0))) || any(greaterThanEqual(p,size))) {return 0.0;}
 return round(texelFetch(actor_mask,p,0).r*255.0)!=id ? 1.0 : 0.0;
}
void fragment() {
 ivec2 size=textureSize(actor_mask,0);
 ivec2 p=clamp(ivec2(floor(SCREEN_UV*vec2(size))),ivec2(0),size-ivec2(1));
 vec3 center=texelFetch(actor_mask,p,0).rgb;
 float id=round(center.r*255.0);
 if (id<0.5) {discard;}
 // Cardinal strips. Their union is exact for 0 <= w <= 0.5, including thin rods.
 float l=different_id(p+ivec2(-1,0),size,id);
 float r=different_id(p+ivec2(1,0),size,id);
 float t=different_id(p+ivec2(0,-1),size,id);
 float b=different_id(p+ivec2(0,1),size,id);
 float tl=different_id(p+ivec2(-1,-1),size,id);
 float tr=different_id(p+ivec2(1,-1),size,id);
 float bl=different_id(p+ivec2(-1,1),size,id);
 float br=different_id(p+ivec2(1,1),size,id);
 float w=clamp(width_px,0.0,0.5);
 float coverage=1.0-(1.0-w*(l+r))*(1.0-w*(t+b));
 // A diagonal-only boundary contributes a quarter disk. Adjacent strips already
 // contain that disk, so only isolated corners add area. At w<=0.5 disks do not overlap.
 float corners=tl*(1.0-l)*(1.0-t)+tr*(1.0-r)*(1.0-t)
              +bl*(1.0-l)*(1.0-b)+br*(1.0-r)*(1.0-b);
 coverage=clamp(coverage+corners*0.7853981633974483*w*w,0.0,1.0);
 if (coverage<=0.0) {discard;}
 ALBEDO=line_color;
 ALPHA=0.92*round(center.g*255.0)/255.0*coverage;
}
