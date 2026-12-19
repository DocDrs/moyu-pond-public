shader_type canvas_item;
render_mode unshaded;
uniform vec3 light_direction = vec3(-0.48,-0.62,0.82);
uniform float direct_light = 1.0;
uniform vec4 ambient_light : source_color = vec4(0.58,0.65,0.70,1.0);
uniform vec4 sun_color : source_color = vec4(1.0,0.95,0.83,1.0);
uniform vec2 water_size = vec2(1280,720);
uniform vec2 water_origin = vec2(0);
uniform sampler2D coast : filter_linear, repeat_disable;
uniform bool has_coast = false;
uniform bool underwater = true;
uniform float surface_kind = 0.0; // 0 stone, 1 wood, 2 foliage, 3 lantern
uniform float motion_time = 0.0;
uniform float motion_active = 0.0;
uniform float motion_phase = 0.0;
uniform float bend_height = 60.0;
uniform float bend_amount = 0.0;
uniform vec2 flow_force = vec2(0);
uniform float motion_mode = 0.0; // 0 legacy foliage, 1 rooted stem, 2 attached plume
uniform vec2 stem_root = vec2(0);
uniform vec2 stem_tip = vec2(0,-60);
uniform float stem_phase = 0.0;
uniform float stem_softness = 1.0;
uniform float stem_frequency = 0.78;
uniform vec2 plume_axis = vec2(0,-25);
uniform float plume_phase = 0.0;
uniform float plume_softness = 1.0;
uniform float plume_frequency = 1.1;
varying vec2 rest_position;
varying vec2 pond_uv;
#include "res://view/pond_light.gdshaderinc"

float grain(vec2 p) {
	vec2 cell = floor(p);
	vec2 blend = fract(p); blend = blend*blend*(3.0-2.0*blend);
	float a = fract(sin(dot(cell,vec2(127.1,311.7)))*43758.5453);
	float b = fract(sin(dot(cell+vec2(1,0),vec2(127.1,311.7)))*43758.5453);
	float c = fract(sin(dot(cell+vec2(0,1),vec2(127.1,311.7)))*43758.5453);
	float d = fract(sin(dot(cell+vec2(1,1),vec2(127.1,311.7)))*43758.5453);
	return mix(mix(a,b,blend.x),mix(c,d,blend.x),blend.y);
}

vec2 stem_offset(vec2 p) {
	vec2 axis = stem_tip-stem_root;
	float t = clamp(dot(p-stem_root,axis)/max(dot(axis,axis),1.0),0.0,1.15);
	float strength = clamp(length(flow_force)/5.0,0.0,1.5);
	float sway = sin(motion_time*stem_frequency+stem_phase-t*0.85);
	sway += sin(motion_time*0.37+motion_phase-t)*0.20;
	float amplitude = bend_amount*stem_softness*(0.20+0.80*strength);
	return vec2(t*t*(sway*amplitude+flow_force.x*0.18),t*t*t*sin(motion_time*stem_frequency*0.83+stem_phase)*amplitude*0.065);
}

void vertex() {
	rest_position = VERTEX;
	// Ground ellipse and rooted vertices remain fixed. The curved, subdivided
	// blades/axes carry this deformation through their interior and tips.
	float height = clamp((4.0-VERTEX.y)/bend_height,0.0,1.2);
	float strength = clamp(length(flow_force)/5.0,0.0,1.5);
	float sway = sin(motion_time*0.78+motion_phase-height*0.9+rest_position.x*0.035*height);
	sway += sin(motion_time*0.37+motion_phase*1.7-height)*0.28;
	// Low-opacity bed shadows/water washes are stationary contact layers.
	float moving = motion_active*step(0.3,COLOR.a);
	if (motion_mode>1.5) {
		// Both materials evaluate precisely the same stem-tip displacement.
		// Only the plume's motion relative to that joint has a separate rhythm.
		vec2 tip_offset = stem_offset(stem_tip);
		vec2 original = stem_tip-stem_root;
		// A finite tip tangent gives a smooth inherited tilt, not whole-stem rotation.
		vec2 tangent = original*0.10+tip_offset-stem_offset(mix(stem_root,stem_tip,0.90));
		float rotation = atan(tangent.y,tangent.x)-atan(original.y,original.x);
		vec2 local = VERTEX-stem_tip;
		vec2 tilted = mat2(vec2(cos(rotation),sin(rotation)),vec2(-sin(rotation),cos(rotation)))*local;
		float t = clamp(dot(local,plume_axis)/max(dot(plume_axis,plume_axis),1.0),0.0,1.2);
		float flutter = sin(motion_time*plume_frequency+plume_phase-t*1.1);
		flutter += sin(motion_time*plume_frequency*1.67+plume_phase*0.6-t)*0.18;
		float amplitude = bend_amount*plume_softness*(0.15+0.85*strength);
		vec2 extra = vec2(flutter*amplitude*t*t,flutter*amplitude*t*t*0.14);
		VERTEX += moving*(tip_offset+tilted-local+extra);
	} else if (motion_mode>0.5) {
		VERTEX += moving*stem_offset(VERTEX);
	} else {
		VERTEX.x += moving*height*height*(sway*bend_amount*(0.35+0.65*strength)+flow_force.x*0.18);
		VERTEX.y += moving*pow(height,3.0)*sin(motion_time*0.65+motion_phase)*bend_amount*0.08;
	}
	pond_uv = ((MODEL_MATRIX*vec4(VERTEX,0,1)).xy-water_origin)/water_size;
}

void fragment() {
	vec4 pigment = COLOR;
	if (underwater) { pigment.rgb *= vec3(0.86,0.87,0.80); }
	float detail = grain(rest_position*0.72)-0.5;
	if (surface_kind>0.5 && surface_kind<1.5) {
		detail = (sin(rest_position.x*2.6+grain(rest_position*0.13)*4.0)*0.5+detail)*0.6;
	}
	float relief = surface_kind>1.5 && surface_kind<2.5 ? 0.04 : 0.10;
	pigment.rgb *= 1.0+detail*relief;
	vec3 n = normalize(vec3(sin(rest_position.x*0.10)*0.12,-0.20,1.0));
	vec3 sun = normalize(vec3(light_direction.xy*0.65,max(light_direction.z,0.4)));
	float visibility = has_coast && underwater ? shore_visibility(pond_uv,light_direction) : 1.0;
	float exposed = direct_light*visibility;
	if (underwater) { exposed *= 1.0+sunlight_at_depth(pond_uv,0.28)*0.45; }
	vec3 illumination = ambient_light.rgb+sun_color.rgb*exposed*(0.22+max(dot(n,sun),0.0)*0.30);
	illumination += moon_color.rgb*moon_light*0.40;
	vec3 color = pigment.rgb*illumination;
	if (surface_kind>2.5) {
		float warm = smoothstep(0.75,0.96,pigment.r)*smoothstep(0.52,0.8,pigment.g)*(1.0-smoothstep(0.6,0.85,pigment.b));
		color += pigment.rgb*warm*(0.08+0.55*(1.0-clamp(direct_light,0.0,1.0)));
	}
	COLOR = vec4(color,pigment.a);
}
