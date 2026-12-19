shader_type canvas_item;
render_mode unshaded;
uniform vec3 light_direction = vec3(-0.48,-0.62,0.82);
uniform float direct_light = 1.0;
uniform vec4 ambient_light : source_color = vec4(0.58,0.65,0.70,1.0);
uniform vec4 sun_color : source_color = vec4(1.0,0.95,0.83,1.0);
uniform vec2 water_size = vec2(1280,624);
uniform vec2 water_origin = vec2(0,96);
uniform sampler2D coast : filter_linear, repeat_disable;
uniform sampler2D bank_texture : filter_linear_mipmap, repeat_enable;
varying vec2 pond_uv;
varying vec4 vertex_tint;
#include "res://view/pond_light.gdshaderinc"
#include "res://view/pond_palette.gdshaderinc"
float bank_hash(vec2 p) {
	return fract(sin(dot(p,vec2(127.1,311.7)))*43758.5453);
}
float bank_noise(vec2 p) {
	vec2 cell=floor(p);
	vec2 f=fract(p);
	f=f*f*(3.0-2.0*f);
	return mix(mix(bank_hash(cell),bank_hash(cell+vec2(1,0)),f.x),mix(bank_hash(cell+vec2(0,1)),bank_hash(cell+vec2(1,1)),f.x),f.y);
}
void vertex() {
	vertex_tint=COLOR;
	pond_uv=((MODEL_MATRIX*vec4(VERTEX,0,1)).xy-water_origin)/water_size;
}
void fragment() {
	vec4 tex=texture(TEXTURE,UV)*vertex_tint;
	if (vertex_tint.r<0.95) {
		vec2 p=pond_uv*water_size;
		float wash=bank_noise(p*.045)*.65+bank_noise(p*.17)*.25+bank_noise(p*.7)*.10;
		// Reuse the theme's authored sand/gravel pigment rather than a flat dark fill.
		vec3 grains=texture(bank_texture,p/850.0).rgb;
		tex.rgb=mix(vertex_tint.rgb,grains*0.96,0.68)*(.95+wash*.10);
	}
	// Preserve the authored rock/foliage shading until real normal assets exist.
	vec3 illumination=ambient_light.rgb+sun_color.rgb*direct_light*0.42+moon_color.rgb*moon_light*0.40;
	vec3 edge=texture(coast,pond_uv).rgb;
	// The small overscan permits a soft wet contact instead of exposing the
	// straight polygon cut. Its outer pixels remain transparent over water.
	if (vertex_tint.r<0.95) {
		float grit=bank_noise(pond_uv*water_size*.31+vec2(13.0,47.0))-.5;
		float contact_edge=clamp(edge.r+grit*.65*4.0*edge.r*(1.0-edge.r),0.0,1.0);
		tex.a*=1.0-smoothstep(0.05,0.95,contact_edge);
	}
	// Cluster accents conform to the continuous bank instead of turning every
	// root or stone edge into a separate physical obstacle. Ordinary shore art
	// has vertex alpha 1; the accent draw carries the .99 clip marker.
	if (vertex_tint.a>0.985 && vertex_tint.a<0.995) tex.a*=1.0-edge.r;
	// A wet ink wash extends a short way inland; the upper bank retains its dry pigment.
	float wet_bank=(1.0-smoothstep(0.08,0.92,edge.b))*(1.0-edge.r);
	vec3 dry=pond_bank_pigment(tex.rgb);
	vec3 pigment=mix(dry,pond_submerged_pigment(dry)*0.87,wet_bank*0.65);
	// Feather the contact edge into the shallow water without a bright outline.
	float contact=smoothstep(0.0,0.24,edge.b);
	float alpha=tex.a*mix(0.74,1.0,max(edge.r,contact));
	COLOR=vec4(pigment*illumination,alpha);
}
