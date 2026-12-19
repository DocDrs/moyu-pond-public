shader_type canvas_item;
render_mode unshaded;
uniform vec3 light_direction = vec3(-0.48,-0.62,0.82);
uniform float direct_light = 1.0;
uniform vec4 ambient_light : source_color = vec4(0.74,0.83,0.88,1.0);
uniform vec4 sun_color : source_color = vec4(1.0,0.95,0.83,1.0);
uniform sampler2D coast : filter_linear, repeat_disable;
uniform bool has_coast = false;
uniform float shadow_extent = 48.0;
uniform vec2 water_size = vec2(1280,624);
uniform vec2 water_origin = vec2(0,96);
uniform float depth = 0.28;
uniform bool pond_crab = false;
uniform int crab_pattern = 0;
uniform float gait_phase = 0.0;
uniform float sensory_time = 0.0;
instance uniform int motion_part = 0; // 0 shell, 2 foot, 3 tentacles, 4 rigid crab cutout
uniform bool shadow_pass = false;
uniform vec2 shadow_direction = vec2(0.53,0.85);
uniform float shadow_stretch = 1.0;
varying vec2 pond_uv;
varying vec2 basis_x;
varying vec2 basis_y;
varying vec4 tint;
#include "res://view/pond_light.gdshaderinc"
void vertex() {
	tint = COLOR;
	basis_x = normalize(MODEL_MATRIX[0].xy);
	basis_y = normalize(MODEL_MATRIX[1].xy);
	if (shadow_pass) { VERTEX += inverse(mat2(MODEL_MATRIX[0].xy, MODEL_MATRIX[1].xy)) * shadow_direction * 3.0 * shadow_stretch; }
	pond_uv = ((MODEL_MATRIX * vec4(VERTEX,0.0,1.0)).xy-water_origin)/water_size;
}
void fragment() {
	vec2 p = UV;
	vec2 sample_uv = UV;
	if (motion_part == 2) {
		// A faint travelling edge contraction, with a stable head and body length.
		float wave = sin(gait_phase - p.x * 12.5663706);
		float envelope = sin(p.x * 3.14159265);
		sample_uv.y = 0.5 + (p.y - 0.5) / (1.0 + wave * 0.025 * envelope);
	} else if (motion_part == 3) {
		float side = p.y < 0.5 ? -1.0 : 1.0;
		float tip = smoothstep(0.69, 0.95, p.x);
		sample_uv.y -= sin(sensory_time * 0.85 + side * 1.3) * 0.012 * tip;
	}
	COLOR = texture(TEXTURE, sample_uv) * tint;
	// The rigid rig uses the original painting and the matching rest-pose normal atlas.
	vec2 normal_uv = motion_part == 4 ? (sample_uv / 1.2 + vec2(1.0/12.0)) / 4.0 : sample_uv;
	if (shadow_pass) {
		COLOR = vec4(0.008,0.045,0.052,COLOR.a*(0.08+direct_light*0.10+moon_light*0.05));
	} else {
		float visibility = has_coast ? shore_visibility(pond_uv,light_direction) : 1.0;
		vec3 normal_data = texture(NORMAL_TEXTURE, normal_uv).rgb * 2.0 - 1.0;
		vec3 n = normalize(vec3(basis_x * normal_data.x + basis_y * normal_data.y, max(0.05,normal_data.z)));
		vec3 sun = normalize(vec3(light_direction.xy * 0.65,max(light_direction.z,0.65)));
		vec3 moon = normalize(vec3(moon_direction.xy * 0.65,max(moon_direction.z,0.65)));
		float diffuse = max(dot(n,sun),0.0);
		float lunar = max(dot(n,moon),0.0);
		float gloss = pow(max(dot(n,normalize(sun+vec3(0,0,1))),0.0),32.0);
		vec3 illumination = ambient_light.rgb*0.55 + sun_color.rgb*direct_light*visibility*(0.20+diffuse*0.75)*(1.0+sunlight_at_depth(pond_uv,depth)*0.45) + moon_color.rgb*moon_light*(0.15+lunar*0.55);
		vec3 pigment = COLOR.rgb * 1.25;
		if (pond_crab && crab_pattern == 1) {
			// Irregular rosettes remain attached to the textured rigid segments.
			vec2 cell = floor(UV*31.0);
			vec2 center = vec2(fract(sin(dot(cell,vec2(127.1,311.7)))*43758.5453),fract(sin(dot(cell,vec2(269.5,183.3)))*43758.5453));
			vec2 offset = fract(UV*31.0)-mix(vec2(0.23),vec2(0.77),center);
			offset.x *= 0.8+center.y*0.6;
			float radius = 0.10+center.x*0.12;
			float spot = 1.0-smoothstep(radius,radius+0.075,length(offset));
			pigment = mix(pigment,pigment*vec3(0.29,0.20,0.15),spot*0.82);
		}
		COLOR.rgb = pigment * illumination + sun_color.rgb*gloss*direct_light*visibility*0.14;
		COLOR.rgb = COLOR.rgb / (vec3(1.0) + COLOR.rgb * 0.12);
		COLOR.rgb = mix(COLOR.rgb,vec3(0.18,0.32,0.29),0.035*(1.0-depth));
		if (pond_crab) {
			// Match the fish pipeline's broad diffuse light, small glints and water tint.
			float exposed = direct_light * mix(0.2,1.0,visibility) * (1.0+sunlight_at_depth(pond_uv,depth)*0.75);
			float moon_visibility = has_coast ? shore_visibility(pond_uv,moon_direction) : 1.0;
			float moon_exposed = moon_light * moon_visibility;
			vec3 soft_light = ambient_light.rgb*0.90 + sun_color.rgb*exposed*(0.10+diffuse*0.42);
			soft_light += moon_color.rgb*moon_exposed*(0.10+lunar*0.48);
			vec3 c = pigment*1.28*soft_light + sun_color.rgb*gloss*0.024*exposed;
			c = mix(c,vec3(0.19,0.40,0.39)*ambient_light.rgb,0.07+(1.0-depth)*0.26);
			COLOR.rgb = c;
			COLOR.a *= 0.94;
		}
	}
}
