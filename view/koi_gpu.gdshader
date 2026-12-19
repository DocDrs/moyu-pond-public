shader_type canvas_item;
uniform vec3 light_direction = vec3(-0.48,-0.62,0.82);
uniform float direct_light = 1.0;
uniform vec4 ambient_light : source_color = vec4(0.74,0.83,0.88,1.0);
uniform vec4 sun_color : source_color = vec4(1.0,0.95,0.83,1.0);
uniform sampler2D coast : filter_linear, repeat_disable;
uniform bool has_coast = false;
uniform float shadow_extent = 48.0;
uniform vec2 water_size = vec2(1280,624);
uniform vec2 water_origin = vec2(0,96);
varying vec2 pond_uv;
render_mode unshaded;

uniform vec2 spine[12];
uniform float fish_length = 100.0;
uniform float body_height = 1.0;
// Tail, pectoral and barbel phases are independently reduced on the CPU.
uniform vec3 swim_phases = vec3(0.0);
uniform float locomotion = 1.0;
uniform float pectoral_u = 0.2028;
uniform float tail_spread = 1.0;
uniform float tail_swing = 0.22;
uniform float fin_sweep = 0.12;
uniform float fin_softness = 0.12;
uniform float barbel_sway = 0.0;
uniform float depth = 0.85;
uniform float metallic = 0.12;
uniform float shadow_pass = 0.0;
uniform vec2 shadow_offset = vec2(5.0, 8.0);
uniform vec2 shadow_direction = vec2(0.53,0.85);
uniform float shadow_stretch = 1.0;
varying vec2 side_direction;
varying float lateral;
varying float part_id;
varying float edge_coverage;
varying vec4 fish_tint;
#include "res://view/pond_light.gdshaderinc"

// Cardinal spline: a persistent mesh follows the CURRENT spine every frame.
// u outside the first segment is extrapolated for the rounded nose cap.
void sample_spine(float u, out vec2 p, out vec2 tangent) {
	float at = clamp(u, 0.0, 1.0) * 11.0;
	int i = min(int(floor(at)), 10);
	float t = at - float(i);
	vec2 p1 = spine[i];
	vec2 p2 = spine[i + 1];
	vec2 p0 = i > 0 ? spine[i - 1] : p1 * 2.0 - p2;
	vec2 p3 = i < 10 ? spine[i + 2] : p2 * 2.0 - p1;
	vec2 a = 2.0 * p1;
	vec2 b = -p0 + p2;
	vec2 c = 2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3;
	vec2 d = -p0 + 3.0 * p1 - 3.0 * p2 + p3;
	p = 0.5 * (a + t * (b + t * (c + t * d)));
	tangent = normalize(0.5 * (b + t * (2.0 * c + 3.0 * t * d)) + vec2(0.00001));
	p += tangent * min(u, 0.0) * fish_length;
}

void vertex() {
	// COLOR already includes CanvasItem modulation; it must never encode geometry.
	part_id = floor(CUSTOM0.x + 0.5);
	edge_coverage = CUSTOM0.w;
	lateral = CUSTOM0.y;
	fish_tint = COLOR;
	vec2 p;
	vec2 tangent;
	float half_width = fish_length * 0.78 * 0.168 * body_height;
	if (part_id < 0.5 || part_id > 4.5) {
		sample_spine(VERTEX.x, p, tangent);
		vec2 normal = vec2(-tangent.y, tangent.x);
		if (part_id > 4.5) {
			// CUSTOM0.z is distance from the fixed root; the tip trails and bends.
			VERTEX.y += sin(swim_phases.z + VERTEX.x * 8.0 + sign(VERTEX.y) * 0.7) * barbel_sway * CUSTOM0.z * CUSTOM0.z;
		}
		VERTEX = p + normal * VERTEX.y * half_width * (1.0 + shadow_pass * 0.12);
		side_direction = normal;
	} else {
		bool pectoral = part_id < 2.5;
		float side = part_id < 1.5 ? -1.0 : 1.0;
		sample_spine(pectoral ? pectoral_u : 0.78, p, tangent);
		vec2 normal = vec2(-tangent.y, tangent.x);
		float angle = 0.0;
		if (pectoral) {
			p += normal * half_width * CUSTOM0.z * side;
			angle = side * (0.88 + sin(swim_phases.y + side * 0.45) * fin_sweep * (0.5 + 0.5 * min(locomotion,1.5)));
		} else {
			angle = sin(swim_phases.x - 4.9) * tail_swing * (0.35 + 0.65 * min(locomotion,1.5));
			if (part_id > 3.5) { angle += 0.28; }
			VERTEX.y *= tail_spread;
		}
		// Distal membrane vertices lag the rooted base. Pigment UVs remain
		// fixed, and body/shadow use exactly the same flexion.
		float extension = clamp((UV.x - 0.753) / 0.245,0.0,1.0);
		float membrane_phase = pectoral ? swim_phases.y + side * 0.45 : swim_phases.x - 4.9;
		VERTEX.y += sin(membrane_phase - extension * 1.8) * fin_softness * extension * extension * (0.55 + 0.45 * min(locomotion,1.5));
		vec2 tx = tangent * cos(angle) + normal * sin(angle);
		vec2 ny = vec2(-tx.y, tx.x);
		VERTEX = p + (tx * VERTEX.x + ny * VERTEX.y) * half_width;
		side_direction = ny;
	}
	VERTEX += shadow_direction * length(shadow_offset) * shadow_pass*shadow_stretch;
	pond_uv=((MODEL_MATRIX*vec4(VERTEX,0.0,1.0)).xy-water_origin)/water_size;
	COLOR = vec4(1.0);
}

void fragment() {
	vec4 skin = texture(TEXTURE, UV);
	float aa = max(fwidth(lateral), 0.0001);
	float silhouette = part_id < 0.5 ? 1.0 - smoothstep(1.0 - aa, 1.0, abs(lateral)) : edge_coverage;
	skin.a *= silhouette;
	if (shadow_pass > 0.5) {
		// Reuse exactly the same deformed silhouette; mip bias softens it.
		float a = texture(TEXTURE, UV, 2.0).a;
		float softness = part_id < 0.5 ? 1.0 - smoothstep(0.35, 1.0, abs(lateral)) : edge_coverage;
		COLOR = vec4(0.008, 0.045, 0.052, a * (0.015+direct_light*0.13+moon_light*0.065) * softness) * fish_tint;
	} else {
		// 折射后的水下入射方向比空气中的低角度太阳更接近竖直。
		vec3 light = normalize(vec3(light_direction.xy*0.65,max(light_direction.z,0.65)));
		float side = clamp(lateral * 0.72, -0.95, 0.95);
		vec3 n = normalize(vec3(side_direction * side, sqrt(max(0.05, 1.0 - side * side))));
		float diffuse = max(dot(n, light), 0.0);
		float gloss = pow(max(dot(n, normalize(light + vec3(0.0, 0.0, 1.0))), 0.0), 28.0);
		float body = 1.0 - step(0.5, part_id);
		// Soft underwater illumination: restrained side contrast and glints,
		// rather than a bright cylindrical highlight across every fish.
		float visibility=shore_visibility(pond_uv,light_direction);
		if (!has_coast) { visibility=1.0; }
		float exposed=direct_light*mix(0.2,1.0,visibility)*(1.0+sunlight_at_depth(pond_uv,depth)*0.75);
		vec3 illumination=ambient_light.rgb*0.90+sun_color.rgb*exposed*mix(0.30,0.10+diffuse*0.42,body);
		vec3 moon_dir=normalize(vec3(moon_direction.xy*0.65,max(moon_direction.z,0.65)));
		float moon_visibility=has_coast ? shore_visibility(pond_uv,moon_direction) : 1.0;
		float moon_exposed=moon_light*moon_visibility;
		illumination+=moon_color.rgb*moon_exposed*mix(0.30,0.10+max(dot(n,moon_dir),0.0)*0.48,body);
		vec3 c = skin.rgb * illumination;
		c += sun_color.rgb * gloss * (0.012 + metallic * 0.075) * body*exposed;
		float moon_gloss=pow(max(dot(n,normalize(moon_dir+vec3(0,0,1))),0.0),28.0);
		c+=moon_color.rgb*moon_gloss*(0.018+metallic*0.06)*body*moon_exposed;
		c = mix(c, vec3(0.19,0.40,0.39)*ambient_light.rgb, 0.07+(1.0-depth)*0.26);
		COLOR = vec4(c, skin.a) * fish_tint;
	}
}
