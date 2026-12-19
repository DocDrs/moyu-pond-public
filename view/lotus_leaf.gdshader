shader_type canvas_item;
render_mode unshaded;
uniform vec4 sprite_region=vec4(0,0,1,1);
uniform bool lotus_leaf=true;
uniform vec3 light_direction=vec3(-0.48,-0.62,0.82);
uniform float direct_light=1.0;
uniform vec4 ambient_light : source_color=vec4(0.58,0.65,0.70,1);
uniform vec4 sun_color : source_color=vec4(1);
uniform vec2 water_size=vec2(1280,720);
uniform vec2 water_origin=vec2(0);
uniform sampler2D coast : filter_linear, repeat_disable;
uniform sampler2D leaf_atlas : source_color, filter_linear_mipmap, repeat_disable;
varying vec2 pond_uv;
varying vec2 world_x;
varying vec2 world_y;
varying vec4 vertex_tint;
#include "res://view/pond_light.gdshaderinc"
#include "res://view/pond_palette.gdshaderinc"

vec4 leaf_sample(vec2 at, float lod) {
	vec2 inside=step(sprite_region.xy,at)*step(at,sprite_region.xy+sprite_region.zw);
	vec4 sample_color=textureLod(leaf_atlas,clamp(at,sprite_region.xy,sprite_region.xy+sprite_region.zw),lod);
	sample_color.a*=inside.x*inside.y;
	return sample_color;
}
void vertex() {
	vertex_tint=COLOR;
	pond_uv=((MODEL_MATRIX*vec4(VERTEX,0,1)).xy-water_origin)/water_size;
	world_x=normalize(MODEL_MATRIX[0].xy);
	world_y=normalize(MODEL_MATRIX[1].xy);
}
void fragment() {
	// Edge recovery changes sample coordinates, not the texture footprint.
	// Explicit LOD prevents their alpha gradient from blurring intact tissue.
	vec2 atlas_size=vec2(textureSize(leaf_atlas,0));
	float lod=max(0.0,log2(max(length(dFdx(UV)*atlas_size),length(dFdy(UV)*atlas_size))));
	vec4 pigment=leaf_sample(UV,lod);
	// Premultiplied edge neighbours avoid pulling transparent atlas RGB into
	// a solid leaf; the opaque interior and its fine veins remain unfiltered.
	vec2 dx=dFdx(UV)*0.85;
	vec2 dy=dFdy(UV)*0.85;
	vec4 a=leaf_sample(UV-dx,lod);
	vec4 b=leaf_sample(UV+dx,lod);
	vec4 c=leaf_sample(UV-dy,lod);
	vec4 d=leaf_sample(UV+dy,lod);
	float edge=1.0-min(min(a.a,b.a),min(c.a,d.a));
	float neighbours=a.a+b.a+c.a+d.a;
	vec3 nearby=(a.rgb*a.a+b.rgb*b.a+c.rgb*c.a+d.rgb*d.a)/max(neighbours,0.001);
	pigment.rgb=mix(pigment.rgb,nearby,edge*0.65);
	pigment.a=mix(pigment.a,pigment.a*0.5+neighbours*0.125,0.80);
	// The art's dark cutout stroke extends slightly inside its alpha edge.
	// Recover adjacent interior pigment only in this narrow contact band.
	vec4 left=leaf_sample(UV-dx*2.8,lod);
	vec4 right=leaf_sample(UV+dx*2.8,lod);
	vec4 top=leaf_sample(UV-dy*2.8,lod);
	vec4 bottom=leaf_sample(UV+dy*2.8,lod);
	vec2 inward=vec2(right.a-left.a,bottom.a-top.a);
	float border=clamp(length(inward),0.0,1.0);
	inward/=max(length(inward),0.001);
	vec4 inner=leaf_sample(UV+(dx*inward.x+dy*inward.y)*2.8,lod);
	float aged_edge=smoothstep(0.0,0.08,inner.r-inner.g);
	pigment.rgb=mix(pigment.rgb,inner.rgb,border*inner.a*(lotus_leaf ? 0.80-aged_edge*0.30 : 0.25));
	if (lotus_leaf) pigment.rgb=pond_lotus_pigment(pigment.rgb);
	else pigment.rgb=pond_lotus_flower_pigment(pigment.rgb);
	vec2 radial=((UV-sprite_region.xy)/sprite_region.zw-vec2(0.5));
	vec2 slope=(world_x*radial.x+world_y*radial.y)*0.16;
	vec3 normal=normalize(vec3(slope,1));
	float sun_visibility=shore_visibility(pond_uv,light_direction);
	float moon_visibility=shore_visibility(pond_uv,moon_direction);
	float sun_shape=clamp(0.84+0.16*dot(normal,light_direction)/max(light_direction.z,0.35),0.78,1.08);
	// Share local shore illumination with water/fish and retain aged pigment.
	vec3 illumination=ambient_light.rgb*vec3(0.96,1.0,0.98)
		+sun_color.rgb*direct_light*0.37*sun_visibility*sun_shape
		+moon_color.rgb*moon_light*0.36*moon_visibility;
	COLOR=vec4(pigment.rgb*illumination,pigment.a)*vertex_tint;
}
