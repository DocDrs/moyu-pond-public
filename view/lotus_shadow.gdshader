shader_type canvas_item;
render_mode unshaded;
uniform vec4 sprite_region=vec4(0,0,1,1);
uniform bool contact_shadow=false;
uniform sampler2D leaf_atlas : filter_linear_mipmap, repeat_disable;
uniform float leaf_height=2.0;
uniform vec3 light_direction=vec3(-0.48,-0.62,0.82);
uniform float direct_light=1.0;
uniform vec4 ambient_light : source_color=vec4(0.58,0.65,0.70,1);
uniform vec4 sun_color : source_color=vec4(1);
uniform vec2 water_size=vec2(1280,720);
uniform vec2 water_origin=vec2(0);
uniform sampler2D coast : filter_linear, repeat_disable;
varying vec2 pond_uv;
#include "res://view/pond_light.gdshaderinc"
float leaf_alpha(vec2 at) {
	vec2 inside=step(sprite_region.xy,at)*step(at,sprite_region.xy+sprite_region.zw);
	return texture(leaf_atlas,clamp(at,sprite_region.xy,sprite_region.xy+sprite_region.zw)).a*inside.x*inside.y;
}
void vertex() {
	// Padding prevents a soft shadow from being clipped by the tight atlas crop.
	VERTEX*=1.22;
	UV=sprite_region.xy+sprite_region.zw*0.5+(UV-sprite_region.xy-sprite_region.zw*0.5)*1.22;
	vec3 direction=light_direction*direct_light+moon_direction*moon_light;
	float height=contact_shadow ? 1.0+leaf_height*1.4 : 20.0+leaf_height;
	vec2 offset=-direction.xy/max(direction.z,0.35)*height;
	offset=clamp(offset,vec2(-28),vec2(28));
	VERTEX+=(inverse(MODEL_MATRIX)*vec4(offset,0,0)).xy;
	pond_uv=((MODEL_MATRIX*vec4(VERTEX,0,1)).xy-water_origin)/water_size;
}
void fragment() {
	// Screen-space taps have equal softness in ordinary and desktop views.
	float radius=contact_shadow ? 1.2+leaf_height*0.55 : 4.5;
	vec2 dx=dFdx(UV)*radius;
	vec2 dy=dFdy(UV)*radius;
	float alpha=leaf_alpha(UV)*0.25;
	alpha+=(leaf_alpha(UV-dx)+leaf_alpha(UV+dx)
		+leaf_alpha(UV-dy)+leaf_alpha(UV+dy))*0.125;
	alpha+=(leaf_alpha(UV-dx-dy)+leaf_alpha(UV+dx-dy)
		+leaf_alpha(UV-dx+dy)+leaf_alpha(UV+dx+dy))*0.0625;
	float sun_visibility=shore_visibility(pond_uv,light_direction);
	float strength=contact_shadow ? 0.09+direct_light*sun_visibility*0.09+moon_light*0.03
		: direct_light*sun_visibility*0.19+moon_light*0.045;
	if (!contact_shadow) alpha*=texture(coast,pond_uv).r;
	COLOR=vec4(vec3(0.075,0.17,0.145),alpha*strength);
}
