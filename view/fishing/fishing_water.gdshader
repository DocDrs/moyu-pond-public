// 钓鱼场景水面（04 §2.1 岸上 45° 视角）—— 从 view/water_surface.gdshader 派生重写，
// 只读借鉴（波高解码 / 风纹法线 / 方向高光思路），禁改源 shader。
// 与塘俯视合成的差异：本层直接渲染水体本身（后方无水下画布），
// 承担天色/对岸反射、日光泳道、纵深雾、水下光束与雨天压暗；波场由共享 PondWaveField 驱动。
shader_type canvas_item;
render_mode unshaded;
uniform sampler2D shore_texture : filter_linear, repeat_disable;
uniform sampler2D normal_noise : repeat_enable, filter_linear_mipmap;
uniform sampler2D wave_map : filter_linear, repeat_disable;
uniform sampler2D coast : filter_linear, repeat_disable;
uniform vec2 wave_texel = vec2(0.00390625, 0.008);
uniform vec2 water_size = vec2(1280.0, 420.0);
uniform float flow_time = 0.0;
uniform vec2 wind_velocity = vec2(6.0, 1.0);
uniform vec4 sky_top : source_color = vec4(0.56, 0.75, 0.72, 1.0);
uniform vec4 sky_bottom : source_color = vec4(0.9, 0.89, 0.8, 1.0);
uniform vec4 water_far : source_color = vec4(0.66, 0.78, 0.7, 1.0);
uniform vec4 water_near : source_color = vec4(0.17, 0.35, 0.32, 1.0);
uniform vec4 sun_color : source_color = vec4(1.0, 0.95, 0.83, 1.0);
uniform vec4 ambient_light : source_color = vec4(0.78, 0.84, 0.8, 1.0);
uniform vec3 light_direction = vec3(-0.45, -0.45, 0.82);
uniform vec2 sun_uv = vec2(0.74, 0.16);       // 太阳屏幕位置（0..1，y 为全屏比例）
uniform float sun_glow = 0.4;
uniform vec4 shore_color : source_color = vec4(0.24, 0.32, 0.28, 1.0);
uniform float shore_reflect = 0.35;
uniform float mist = 0.3;
uniform float veil = 0.35;
uniform float shafts = 0.0;
uniform float rain_amount = 0.0;
uniform float quality = 1.0;

// --- 45° 岸上视角透视（docs/18 §钓鱼场景透视映射）---
// 波物理住在更深的"世界平面"（persp_world_depth × 水面屏高），屏幕只是它的透视投影。
// 世界深度(u) = persp_far_gain·(1/u − 1) + (persp_rate_near − persp_far_gain)·(1 − u)，u = 屏幕 UV.y（0=远岸 1=近岸）。
// 近岸纵向压缩 = 1/persp_rate_near ≈ sin(俯角)；远处压缩剧增，透视强度由 persp_far_gain 调。
uniform float persp_rate_near : hint_range(1.0, 4.0) = 1.35;
uniform float persp_far_gain : hint_range(0.0, 2.0) = 0.35;
uniform float persp_world_depth : hint_range(1.0, 6.0) = 2.5;

float persp_v(float sy) {
	float depth = persp_far_gain * (1.0 / max(sy, 0.001) - 1.0)
		+ (persp_rate_near - persp_far_gain) * (1.0 - sy);
	return 1.0 - clamp(depth / persp_world_depth, 0.0, 1.0);
}

// 波高解码与塘同源（RGBA8 双 16 位有符号高度的编码约定，见 docs/18）。
float wave_height(vec2 uv) {
	vec2 v = texture(wave_map, uv).rg;
	return ((v.x * 256.0 + v.y) * 255.0 - 32768.0) / 8192.0;
}

float height_at(vec2 p) {
	return texture(normal_noise, p).r * 0.65
		+ texture(normal_noise, p * 2.13 + vec2(0.31, 0.17) + flow_time * vec2(-0.006, 0.004)).r * 0.35;
}

void fragment() {
	vec2 p = vec2(UV.x * 3.2 + flow_time * 0.013, UV.y * 8.0 - flow_time * 0.009);
	float h = height_at(p);
	// Projected capillary waves: tightly packed in the distance, broader nearby.
	// Two directions and a slowly varying wind envelope avoid repeating stripes.
	float perspective = log(1.0 + UV.y * 5.0);
	float wind_patch = height_at(vec2(UV.x * 2.0 + flow_time * 0.018, UV.y * 1.3));
	float phase_a = perspective * 78.0 + UV.x * 9.0 + h * 4.0 - flow_time * 1.05;
	float phase_b = perspective * 123.0 - UV.x * 17.0 + h * 2.5 - flow_time * 1.6;
	vec2 capillary = vec2(cos(phase_a) * 0.012 - cos(phase_b) * 0.009,
		cos(phase_a) * 0.037 + cos(phase_b) * 0.018);
	capillary *= (0.45 + wind_patch * 0.7) * (0.65 + UV.y * 0.35);
	vec2 wind_slope = vec2(height_at(p + vec2(0.012, 0.0)) - h,
		height_at(p + vec2(0.0, 0.012)) - h);
	float wind_amount = clamp(length(wind_velocity) / 12.0, 0.25, 1.2);
	vec3 normal = normalize(vec3((-wind_slope * 2.2 + capillary) * wind_amount, 1.0));
	// 共享波场梯度：涟漪/雨点/咬钩注入的真实传播波。
	// 透视采样：屏幕 UV.y 先映到世界平面 v（圆形波 → 近大远小的扁椭圆）；
	// y 向差分步长按"世界步长 = x 向步长"折算回屏幕，保证两轴坡度量纲一致（同塘俯视口径）。
	// 远处 v(u±dstep) 跨更多世界行 → 屏幕坡度天然增强、涟漪几何变扁，无需另调法线增益。
	float u = clamp(UV.y, 0.001, 1.0);
	float world_rate = persp_far_gain / (u * u) + (persp_rate_near - persp_far_gain);
	float dstep = (water_size.x * wave_texel.x) / max(water_size.y * world_rate, 1.0);
	float v0 = persp_v(u);
	vec2 wave_slope = vec2(
		wave_height(vec2(UV.x + wave_texel.x, v0)) - wave_height(vec2(UV.x - wave_texel.x, v0)),
		wave_height(vec2(UV.x, persp_v(u + dstep))) - wave_height(vec2(UV.x, persp_v(u - dstep))));
	normal = normalize(normal + vec3(-wave_slope * 1.4, 0.0));

	// 水体基色：远处（UV.y=0）映天光偏亮，近处见水底偏深
	float depth = smoothstep(0.0, 1.0, UV.y);
	vec3 color = mix(water_far.rgb, water_near.rgb, depth);

	// 天色反射：掠射角随远处增强，波面破碎
	// Broad reflected sky patches move gently as small facets tilt.
	float sky_angle = clamp(0.18 + UV.y * 0.35 + normal.y * 1.6, 0.0, 1.0);
	vec3 sky_ref = mix(sky_bottom.rgb, sky_top.rgb, sky_angle);
	float cloud = height_at(vec2(UV.x * 2.0 + flow_time * 0.004, UV.y * 1.2));
	sky_ref = mix(sky_ref, sky_bottom.rgb, smoothstep(0.45, 0.7, cloud) * 0.22);
	float far_factor = smoothstep(0.55, 0.0, UV.y);
	float facet = clamp(dot(-wave_slope, normalize(vec2(0.4, -1.0))) * 1.2, -0.2, 0.2);
	float fresnel = mix(0.14, 0.62, far_factor) + facet * 0.35 + normal.y * 0.65;
	color = mix(color, sky_ref, clamp(fresnel, 0.0, 0.85));

	// Mirror the actual woodland, stretched and broken by perspective ripples.
	float ripple_warp = sin(UV.y * 150.0 - flow_time * 1.3 + h * 7.0);
	vec2 reflected_uv = vec2(clamp(UV.x + ripple_warp * (0.001 + UV.y * 0.005) + normal.x * 0.07 + wave_slope.x * 0.015, 0.0, 1.0),
		clamp(1.0 - UV.y * 1.65 + normal.y * 0.08, 0.0, 1.0));
	vec4 reflected = texture(shore_texture, reflected_uv);
	float reflection_fade = (1.0 - smoothstep(0.06, 0.42, UV.y));
	float reflection_break = 0.8 + 0.16 * sin(phase_a) + 0.04 * sin(phase_b);
	color = mix(color, reflected.rgb, reflected.a * reflection_fade * reflection_break * (0.32 + shore_reflect * 0.65));

	// Uneven green depth and a faint silty bed near the bank: still pond water.
	float broad = height_at(vec2(UV.x * 1.8, UV.y * 2.2));
	vec3 bed = mix(water_near.rgb * 0.68, water_far.rgb * 0.68, broad);
	color = mix(color, bed, smoothstep(0.55, 1.0, UV.y) * 0.2);
	color *= 0.96 + broad * 0.08;
	float side_shade = pow(abs(UV.x - 0.5) * 2.0, 5.0) * smoothstep(0.3, 0.95, UV.y);
	color = mix(color, shore_color.rgb * 0.65, side_shade * 0.18);

	// Broken sunlight follows the tiny wind facets, rather than uniform glitter.
	vec3 light_dir = normalize(light_direction);
	float sun_path = exp(-pow((UV.x - sun_uv.x + normal.x * 0.06) / (0.03 + UV.y * 0.17), 2.0));
	float crest = pow(clamp(0.5 + 0.5 * sin(phase_a + sin(phase_b) * 0.35), 0.0, 1.0), 24.0);
	float broken = smoothstep(0.46, 0.7, height_at(vec2(UV.x * 9.0 + flow_time * 0.012, UV.y * 3.0)));
	color += sun_color.rgb * crest * broken * sun_path * (0.09 + 0.32 * sun_glow) * (1.0 - 0.85 * rain_amount);
	// Soft paired dark/bright facets make the surface undulate outside the sun path.
	float small_waves = sin(phase_a) * 0.65 + sin(phase_b) * 0.35;
	color *= 1.0 + small_waves * (0.018 + depth * 0.025) * (0.5 + wind_patch);
	color += sky_bottom.rgb * pow(max(normal.y, 0.0) * 12.0, 2.0) * 0.014;

	// Shallow silt and subdued refracted light just inside the irregular near bank.
	float bank_y = (643.0 + sin(UV.x * 1280.0 * 0.006 - 0.8) * 12.0
		+ sin(UV.x * 1280.0 * 0.023) * 2.0 - 300.0) / water_size.y;
	float bank_distance = max(bank_y - UV.y, 0.0);
	float shallows = exp(-bank_distance * 16.0) * (0.45 + broad * 0.45);
	vec3 silt = mix(water_near.rgb, vec3(0.37, 0.36, 0.27), 0.35);
	color = mix(color, silt, shallows * 0.35);
	float bed_grain = texture(normal_noise, vec2(UV.x * 12.0, UV.y * 15.0) + normal.xy * 0.04).r;
	color += (bed_grain - 0.5) * shallows * 0.022;
	if (quality > 0.5) {
		float caustic = pow(1.0 - abs(sin(UV.x * 63.0 + h * 7.0 + flow_time * 0.4)
			* sin(UV.y * 80.0 + h * 5.0 - flow_time * 0.3)), 14.0);
		color += sun_color.rgb * caustic * shallows * 0.012 * (1.0 - rain_amount);
	}
	color *= 1.0 - exp(-bank_distance * 130.0) * 0.12;

	// 水下光束（晨雾光柱）：太阳方向斜拉的微弱亮带，仅高档且声明 shafts 时
	if (quality > 0.5 && shafts > 0.001) {
		float beam = sin((UV.x * 2.4 - UV.y * 0.9 + flow_time * 0.05) * 6.2831 + sun_uv.x * 9.0);
		beam = smoothstep(0.55, 0.95, beam) * smoothstep(0.9, 0.2, UV.y);
		color += sun_color.rgb * beam * shafts * 0.025 * (1.0 - 0.7 * rain_amount);
	}

	// 纵深雾：远处沉入天色（透视空气感）
	vec3 haze_col = mix(sky_bottom.rgb, sky_top.rgb, 0.4);
	color = mix(color, haze_col, clamp(veil * (1.0 - smoothstep(0.0, 0.45, UV.y)) * (0.35 + 0.2 * mist), 0.0, 0.8));

	// 方向光漫射（低角度晨昏的暖面/冷面）
	float diffuse = dot(normal, light_dir) - light_dir.z;
	color *= 1.0 + diffuse * 0.2;

	// 雨天压暗去闪
	color *= 1.0 - 0.22 * rain_amount;

	// 岸缘（coast.r：波场掩码）内部微暗作水线暗示；不透底，避免硬边框
	// The wave mask controls propagation only; shading it creates a rectangular frame.
	color *= 1.0 - 0.06 * smoothstep(0.8, 1.0, UV.y);
	// A restrained ink wash in the water, with fine paper grain rather than flat fill.
	float luminance = dot(color, vec3(0.299, 0.587, 0.114));
	color = mix(color, vec3(luminance), 0.09);
	float grain = fract(sin(dot(FRAGCOORD.xy, vec2(127.1, 311.7))) * 43758.5453);
	color += (grain - 0.5) * 0.003;
	COLOR = vec4(color, 1.0);
}
