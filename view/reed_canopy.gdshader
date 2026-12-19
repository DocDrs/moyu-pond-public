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
uniform float motion_time=0.0;
uniform float motion_active=1.0;
uniform float motion_phase=0.0;
uniform vec2 wind_force=vec2(0);
uniform float plant_angle=0.0;
varying vec4 vertex_tint;
#include "res://view/pond_light.gdshaderinc"

void vertex() {
	vertex_tint=COLOR;
}

void fragment() {
	vec2 local=(UV-sprite_region.xy)/sprite_region.zw;
	vec2 radial=local-vec2(0.5);
	float radius=length(radial);
	float flex=smoothstep(0.055,0.38,radius);
	float strength=clamp(length(wind_force)/7.0,0.0,1.6)*motion_active;
	vec2 direction=wind_force/max(length(wind_force),0.001);
	// A passing gust bends the whole stand in world wind direction. Root centres
	// remain fixed; the outer stems and pale plumes travel several visible pixels.
	vec2 local_wind=vec2(direction.x*cos(plant_angle)+direction.y*sin(plant_angle),
		-direction.x*sin(plant_angle)+direction.y*cos(plant_angle));
	vec2 crosswind=vec2(-local_wind.y,local_wind.x);
	float wave=motion_time*1.12-motion_phase;
	float gust=0.55*sin(wave)+0.25*sin(wave*1.61+0.7)+0.20*sin(wave*0.43-0.4);
	float feather=sin(wave*3.1+dot(radial,vec2(7.1,5.3)));
	vec2 bend=local_wind*(0.025+gust*0.055)+crosswind*feather*0.007;
	vec2 sample_local=local-bend*strength*flex;
	vec2 sample_uv=sprite_region.xy+clamp(sample_local,vec2(0.002),vec2(0.998))*sprite_region.zw;
	vec4 pigment=texture(TEXTURE,sample_uv)*vertex_tint;
	// Do not stretch atlas edge pixels over a bent silhouette's transparent gap.
	float inside=step(0.0,sample_local.x)*step(sample_local.x,1.0)*step(0.0,sample_local.y)*step(sample_local.y,1.0);
	pigment.a*=inside;
	float root=1.0-smoothstep(0.02,0.16,radius);
	if (shallow) pigment.rgb*=mix(vec3(1.0),vec3(0.78,0.88,0.81),root*0.35);
	vec3 illumination=ambient_light.rgb+sun_color.rgb*direct_light*0.42+moon_color.rgb*moon_light*0.40;
	COLOR=vec4(pigment.rgb*illumination,pigment.a);
}
