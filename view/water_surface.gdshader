// 单次水下画面采样：共享风驱动的法线、折射与反射，无平行亮条纹。
// 焦散参数/合成参考 Touch Fish，源码对照及许可证见 docs/19 与 docs/third-party。
shader_type canvas_item;
render_mode unshaded;
uniform sampler2D screen_image : hint_screen_texture, repeat_disable, filter_linear;
uniform sampler2D normal_noise : repeat_enable, filter_linear_mipmap;
uniform vec2 water_size = vec2(1280.0, 624.0);
uniform vec2 flow_offset = vec2(0.0);
uniform vec2 wind_velocity = vec2(8.0, 2.0);
uniform vec2 water_velocity = vec2(2.0, 0.5);
uniform float flow_time = 0.0;
uniform sampler2D wave_map : filter_linear, repeat_disable;
uniform sampler2D coast : filter_linear, repeat_disable;
uniform vec2 wave_texel = vec2(0.00390625,0.008);
uniform float reflection_strength = 0.14;
uniform float quality = 1.0;
uniform bool has_terrain_depth = false;
uniform sampler2D terrain_depth : filter_linear, repeat_disable;

uniform float sunlight = 1.0;
uniform vec4 rain_events[16]; // xy impact, z age (-1 inactive), w drop size
uniform bool caustic_high_detail = true;
uniform float day_light = 1.0;
uniform vec3 light_direction = vec3(-0.62,-0.78,1.35);
uniform float direct_light = 1.0;
uniform float shadow_extent = 48.0;
uniform vec4 ambient_light : source_color = vec4(0.74,0.83,0.88,1.0);
uniform vec4 sun_color : source_color = vec4(1.0,0.95,0.83,1.0);
uniform vec4 sky_color : source_color = vec4(0.53,0.70,0.78,1.0);
#include "res://view/pond_light.gdshaderinc"

// 同一光场同时落在池底与鱼身，避免两层彼此脱离。
// Independent lens projection from the curvature of travelling waves.
vec3 wave_curvature(vec2 uv, vec2 direction, float frequency, float speed, float phase, float time) {
	float c = cos(dot(uv,direction)*frequency + speed*time + phase);
	return vec3(direction.x*direction.x,direction.x*direction.y,direction.y*direction.y)*c;
}
float caustic(vec2 uv, float time, float depth) {
	vec3 h = .41*wave_curvature(uv,vec2(.936,.352),47.,.57,.28,time);
	h += .36*wave_curvature(uv,vec2(-.486,.874),59.,-.71,2.06,time);
	h += .24*wave_curvature(uv,vec2(.752,-.659),76.,.46,3.30,time);
	if (caustic_high_detail) {
		h += .12*wave_curvature(uv,vec2(.174,-.985),101.,-.39,4.11,time);
	}
	h *= mix(.77,1.0,clamp(depth,0.0,1.0));
	float projected_area = (1.0-h.x)*(1.0-h.z)-h.y*h.y;
	return smoothstep(.42,.82,1.0-projected_area)*.68;
}

float height_at(vec2 p) {
    return texture(normal_noise,p).r*0.65+texture(normal_noise,p*2.13+vec2(0.31,0.17)+flow_time*vec2(-0.006,0.004)).r*0.35;
}
float wave_height(vec2 uv) {
    vec2 v=texture(wave_map,uv).rg;
    return ((v.x*256.0+v.y)*255.0-32768.0)/8192.0;
}
vec2 rain_slope(vec2 point) {
    vec2 slope=vec2(0);
    for (int i=0;i<16;i++) {
        vec4 event=rain_events[i];
        if (event.z<0.0) continue;
        float size=clamp((event.w-0.4)/0.9,0.0,1.0);
        float life=mix(0.75,1.65,size);
        vec2 delta=point-event.xy;
        float distance=length(delta);
        float speed=mix(18.0,34.0,size);
        if (distance>speed*life+5.0) continue;
        float fade=pow(max(0.0,1.0-event.z/life),1.5);
        float spacing=mix(4.0,7.0,size);
        float width=mix(1.1,1.7,size);
        float profile=0.0;
        for (int ring=0;ring<3;ring++) {
            if (ring==2 && size<0.5) continue;
            float radius=event.z*speed-float(ring)*spacing;
            if (radius<1.0) continue;
            float q=(distance-radius)/width;
            if (abs(q)>3.0) continue;
            profile+=q*exp(-q*q)*pow(0.68,float(ring))*smoothstep(1.0,4.0,radius);
        }
        slope+=delta/max(distance,0.001)*profile*fade*mix(0.30,0.65,size);
    }
    return slope;
}
void fragment() {
    vec2 point = UV*water_size;
    vec2 p = (point-flow_offset)/310.0;
    float h = height_at(p);
    vec2 slope = vec2(height_at(p+vec2(0.012,0.0))-h,height_at(p+vec2(0.0,0.012))-h);
    float wind_amount = clamp(length(wind_velocity)/12.0,0.25,1.4);
    vec3 normal = normalize(vec3(-slope*4.5*wind_amount,1.0));
    vec2 wave_slope = vec2(wave_height(UV+vec2(wave_texel.x,0.0))-wave_height(UV-vec2(wave_texel.x,0.0)),
        wave_height(UV+vec2(0.0,wave_texel.y))-wave_height(UV-vec2(0.0,wave_texel.y)));
    wave_slope+=rain_slope(point);
    normal = normalize(normal+vec3(-wave_slope*3.2,0.0));
    // 轻微折射作用于池底和鱼；漂浮物在本层之后绘制。
    vec2 refract_offset = clamp(normal.xy*2.8-wave_slope*5.0,vec2(-1.6),vec2(1.6))*SCREEN_PIXEL_SIZE;
    vec3 underwater = texture(screen_image,SCREEN_UV+refract_offset).rgb;
    float sky = texture(normal_noise,p*0.28+vec2(0.12,0.71)).r;
    // 俯视水面以透射为主，避免均匀白雾掩盖鱼的饱和度。
    float reflection = smoothstep(0.45,0.85,sky)*reflection_strength*0.24;
    vec3 light_dir = normalize(light_direction);
    vec3 half_vector = normalize(light_dir+vec3(0.0,0.0,1.0));
    float specular = pow(max(dot(normal,half_vector),0.0),100.0)*0.08*sunlight*day_light;
    // 低角度太阳的宽而克制的反射，随同一水面法线变化。
    float sun_glint=pow(max(dot(normal,half_vector),0.0),80.0)*0.025*sunlight*direct_light;
    vec3 color = mix(underwater,sky_color.rgb,reflection);
    float ca = caustic(point/max(1.0,water_size.y),flow_time,UV.y);
    float depth_light = mix(0.75,1.0,smoothstep(0.15,0.85,UV.y));
    float visibility=shore_visibility(UV,light_direction);
    float illumination = ca*0.14*quality*sunlight*depth_light*day_light*mix(0.2,1.0,visibility);
    // screen 合成：亮光照到已有颜色，不把白鱼曝光到全白。
    color += (1.0-color)*sun_color.rgb*illumination;
    color += sun_color.rgb*(specular+sun_glint);
	// A small wave-broken opening at the surface, separated from the bed footprint.
	vec2 entry_uv=UV+normal.xy*2.0/water_size;
	float entry=sunlight_entry(entry_uv)*mix(0.72,1.0,h);
	color += (1.0-color)*sun_color.rgb*entry*0.28*mix(0.6,1.0,quality);
    vec3 moon_half=normalize(normalize(moon_direction)+vec3(0,0,1));
    float moon_glint=pow(max(dot(normal,moon_half),0.0),72.0)*moon_light*0.08;
    color+=moon_color.rgb*moon_glint*shore_visibility(UV,moon_direction);
    // 加强观察档：波坡向光的一侧反射天光，背光侧压暗；不是整圈描白。
    vec3 active_dir=normalize(light_direction*direct_light+moon_direction*(1.0-direct_light));
    float wave_light=clamp(dot(-wave_slope,normalize(active_dir.xy))*3.8,-0.45,0.45);
    float wave_environment=mix(0.50,1.0,direct_light)*mix(0.65,1.0,sunlight);
    color += (1.0-color)*sky_color.rgb*max(wave_light,0.0)*0.42*wave_environment;
    color *= 1.0+min(wave_light,0.0)*0.30*wave_environment;
    float diffuse = dot(normal,light_dir)-light_dir.z;
    color *= 1.0+diffuse*0.13*direct_light;
    color *= 1.0-(1.0-smoothstep(0.0,0.50,UV.y))*0.07;
    if (has_terrain_depth) {
        float ground_depth=texture(terrain_depth,UV).r;
        float wet=smoothstep(0.005,0.045,ground_depth)*(1.0-smoothstep(0.25,0.75,ground_depth));
        // Shared wind/flow noise moves the thin film over submerged stones.
        // Broken glints follow the water, without drawing a solid white rim.
        float film=(0.06+0.08*smoothstep(0.42,0.72,h))*wet;
        color=mix(color,sky_color.rgb*vec3(0.75,0.98,0.95),film);
        color+=(1.0-color)*sky_color.rgb*wet*(specular+sun_glint)*1.4;
    }
    COLOR = vec4(color,texture(coast,UV).r);
}
