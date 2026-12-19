// 池底/水下渲染：深浅渐变和水质染色；焦散统一在水面合成。
// 水面涟漪在 water_surface.gdshader，绘制在鱼群上方。
shader_type canvas_item;

uniform vec4 shallow_color : source_color = vec4(0.42, 0.72, 0.68, 1.0);
uniform vec4 deep_color : source_color = vec4(0.09, 0.32, 0.40, 1.0);
uniform vec4 murky_color : source_color = vec4(0.45, 0.42, 0.24, 1.0); // 水质低时的浑浊色
uniform float quality = 1.0;      // 0~1，view 每半秒同步一次
uniform vec3 light_direction = vec3(-0.48,-0.62,0.82);
uniform float direct_light = 1.0;
uniform vec4 ambient_light : source_color = vec4(0.74,0.83,0.88,1.0);
uniform vec4 sun_color : source_color = vec4(1.0,0.95,0.83,1.0);
uniform sampler2D coast : filter_linear, repeat_disable;
uniform float shadow_extent = 48.0;
uniform bool has_terrain_depth = false;
uniform sampler2D terrain_depth : filter_linear, repeat_disable;

uniform bool has_bed = false;
uniform sampler2D bed_texture : source_color, filter_linear_mipmap, repeat_disable;
uniform vec2 water_size = vec2(1040.0, 545.0);
uniform vec2 bed_uv_scale = vec2(1.0);

uniform float drift_strength = 0.0007;
uniform float veil_strength = 0.10;
uniform vec4 veil_color : source_color = vec4(0.055,0.17,0.16,1.0);
uniform float bed_grade_strength = 1.0;
uniform sampler2D normal_noise : repeat_enable, filter_linear_mipmap;
uniform vec2 flow_offset = vec2(0.0);
#include "res://view/pond_light.gdshaderinc"
#include "res://view/pond_palette.gdshaderinc"

void fragment() {
	vec4 base = mix(deep_color, shallow_color, UV.y * 0.85 + 0.1);
	if (has_bed) {
		vec2 p = (UV*water_size-flow_offset)/310.0;
		vec2 drift = (vec2(texture(normal_noise,p).r,texture(normal_noise,p+vec2(0.21,0.47)).r)-0.5)*drift_strength;
		vec2 bed_uv=(UV+drift-0.5)*bed_uv_scale+0.5;
		vec3 pigment=texture(bed_texture,bed_uv).rgb;
		vec3 bed=mix(pigment,pond_submerged_pigment(pigment),bed_grade_strength);
		// A broad off-centre basin: edge gravel is legible, the centre recedes.
		float basin = 1.0 - smoothstep(0.10, 0.68, length((UV - vec2(0.54, 0.49)) * vec2(0.85, 1.0)));
		float cloud = sin(UV.x * 11.0 + UV.y * 5.0) * sin(UV.y * 8.0 - UV.x * 3.0) * 0.025;
		// The authored bed already contains depth; only a light water veil is needed.
		base.rgb = mix(bed, veil_color.rgb, 0.08 + basin * veil_strength + cloud);
	}
	vec3 shoreline=texture(coast,UV).rgb;
	float shallows=(1.0-smoothstep(0.12,1.0,shoreline.g))*shoreline.r;
	// Muted gravel/turquoise wash, followed by a narrow submerged contact shadow.
	base.rgb=mix(base.rgb,base.rgb*vec3(1.10,1.10,1.03)+vec3(0.014,0.021,0.016),shallows*0.45);
	base.rgb*=1.0-(1.0-smoothstep(0.0,0.30,shoreline.g))*shoreline.r*0.12;
	if (has_terrain_depth) {
		float ground_depth=texture(terrain_depth,UV).r;
		float wet=smoothstep(0.005,0.045,ground_depth)*(1.0-smoothstep(0.25,0.75,ground_depth))*shoreline.r;
		// A clear blue-green water film over legible sand/stone, not dry gravel.
		base.rgb=mix(base.rgb,base.rgb*vec3(0.87,1.02,1.06)+vec3(0.025,0.060,0.065),wet*0.65);
	}
	// 水质浑浊染色：quality 1 → 零浑浊
	base = mix(base, murky_color, (1.0 - quality) * 0.55);
	// 深水比浅滩更少接收直射；低角度光在水下被折射，避免傍晚全塘失光。
	float depth = 1.0-smoothstep(0.10,0.68,length((UV-vec2(0.54,0.49))*vec2(0.85,1.0)));
	float penetration = mix(0.46,0.38,depth);
	// 岸线投影遮住直射光；复用水波岸线纹理，不新增阴影贴图或绘制通道。
	// Authored bed has baked lighting; do not relight it as an invented bowl.
	float sun=shore_visibility(UV,light_direction);
	float moon=shore_visibility(UV,moon_direction);
	vec3 illumination=ambient_light.rgb+sun_color.rgb*direct_light*penetration*sun+moon_color.rgb*moon_light*0.40*moon;
	float beam=sunlight_shaft(UV)*mix(0.85,0.55,depth)*mix(0.30,1.0,quality);
	// The bed receives the terminal footprint; water strata carry the visible path.
	illumination+=sun_color.rgb*beam*0.72;
	COLOR = vec4(base.rgb*illumination, 1.0);
}

