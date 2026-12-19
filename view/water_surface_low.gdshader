// 省电档：透明水面明暗，没有屏幕采样、折射与焦散循环。
shader_type canvas_item;
render_mode unshaded;
uniform sampler2D wave_map : filter_linear, repeat_disable;
uniform sampler2D coast : filter_linear, repeat_disable;
uniform vec2 wave_texel;
uniform float sunlight = 1.0;
uniform float day_light = 1.0;
uniform float reflection_strength = 0.14;
uniform float quality = 1.0;
uniform bool has_terrain_depth = false;
uniform sampler2D terrain_depth : filter_linear, repeat_disable;
uniform sampler2D normal_noise : repeat_enable, filter_linear;
uniform vec2 flow_offset = vec2(0);
uniform vec3 light_direction = vec3(-0.62,-0.78,1.35);
uniform float direct_light = 1.0;
uniform vec4 ambient_light : source_color = vec4(0.74,0.83,0.88,1.0);
uniform vec4 sun_color : source_color = vec4(1.0,0.95,0.83,1.0);
uniform vec4 sky_color : source_color = vec4(0.53,0.70,0.78,1.0);
uniform vec2 water_size = vec2(1280,720);
#include "res://view/pond_light.gdshaderinc"
float height(vec2 uv) {
    vec2 v=texture(wave_map,uv).rg;
    return ((v.x*256.0+v.y)*255.0-32768.0)/8192.0;
}
void fragment() {
    vec2 slope=vec2(height(UV+vec2(wave_texel.x,0))-height(UV-vec2(wave_texel.x,0)),
        height(UV+vec2(0,wave_texel.y))-height(UV-vec2(0,wave_texel.y)));
    vec3 active_dir=normalize(light_direction*direct_light+moon_direction*(1.0-direct_light));
    float light=clamp(dot(-slope,normalize(active_dir.xy))*3.8,-0.45,0.45);
    vec3 color=light>0.0 ? sky_color.rgb : vec3(0.04,0.14,0.16)*ambient_light.rgb;
    float alpha=abs(light)*0.30*mix(0.50,1.0,direct_light)+reflection_strength*0.025;
	float scattering=sunlight_entry(UV)*0.16*mix(0.6,1.0,quality);
	vec3 combined=(color*alpha+sun_color.rgb*scattering)/max(alpha+scattering,0.00001);
    float total_alpha=alpha+scattering;
    if (has_terrain_depth) {
        float ground_depth=texture(terrain_depth,UV).r;
        float wet=smoothstep(0.005,0.045,ground_depth)*(1.0-smoothstep(0.25,0.75,ground_depth));
        float moving=texture(normal_noise,(UV*water_size-flow_offset)/310.0).r;
        float film=wet*(0.07+0.06*smoothstep(0.42,0.72,moving));
        vec3 film_color=sky_color.rgb*vec3(0.75,0.98,0.95);
        combined=(combined*total_alpha+film_color*film)/max(total_alpha+film,0.00001);
        total_alpha+=film;
    }
    COLOR=vec4(combined,total_alpha*texture(coast,UV).r);
}
