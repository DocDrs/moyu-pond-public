shader_type canvas_item;
render_mode unshaded;
uniform vec3 light_direction=vec3(-0.48,-0.62,0.82);
uniform float direct_light=1.0;
uniform vec4 ambient_light : source_color=vec4(0.58,0.65,0.70,1.0);
uniform vec4 sun_color : source_color=vec4(1.0,0.95,0.83,1.0);
uniform vec2 water_size=vec2(1280,720);
uniform vec2 water_origin=vec2(0);
uniform sampler2D coast : filter_linear, repeat_disable;
uniform vec4 sprite_region=vec4(0,0,0.333333,0.333333);
uniform bool shallow=false;
uniform bool lotus_leaf=false;
uniform float motion_time=0.0;
uniform float motion_active=1.0;
uniform float motion_phase=0.0;
uniform vec2 wind_force=vec2(0);
uniform float plant_angle=0.0;
varying vec2 pond_uv;
varying vec4 vertex_tint;
#include "res://view/pond_light.gdshaderinc"
#include "res://view/pond_palette.gdshaderinc"
void vertex() {
	vertex_tint=COLOR;
	pond_uv=((MODEL_MATRIX*vec4(VERTEX,0,1)).xy-water_origin)/water_size;
}
void fragment() {
	vec2 local=(UV-sprite_region.xy)/sprite_region.zw;
	vec2 radial=local-vec2(0.5);
	float flex=smoothstep(0.06,0.43,length(radial));
	float strength=clamp(length(wind_force)/9.0,0.0,1.8);
	vec2 direction=wind_force/max(length(wind_force),0.001);
	// Rotate the world breeze into each rotated atlas sprite's local axes.
	vec2 local_wind=vec2(direction.x*cos(plant_angle)+direction.y*sin(plant_angle),
		-direction.x*sin(plant_angle)+direction.y*cos(plant_angle));
	float wave=motion_time*0.85+motion_phase;
	float sway=sin(wave)*0.75+sin(wave*1.73+dot(radial,vec2(3.1,2.4)))*0.25;
	vec2 drift=local_wind*sway*flex*0.022*strength*motion_active;
	vec2 sample_uv=sprite_region.xy+clamp(local+drift,vec2(0.002),vec2(0.998))*sprite_region.zw;
	vec4 pigment=texture(TEXTURE,sample_uv)*vertex_tint;
	if (lotus_leaf) {
		pigment.rgb=pond_lotus_pigment(pigment.rgb);
	}
	// Fine stems and pale plumes bend above a stationary central root.
	float root=1.0-smoothstep(0.02,0.16,length(radial));
	if (shallow) pigment.rgb*=mix(vec3(1.0),vec3(0.78,0.88,0.81),root*0.35);
	vec3 illumination=ambient_light.rgb+sun_color.rgb*direct_light*0.42+moon_color.rgb*moon_light*0.40;
	COLOR=vec4(pigment.rgb*illumination,pigment.a);
}
