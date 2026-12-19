shader_type canvas_item;
render_mode unshaded, blend_disabled;
uniform vec2 water_size = vec2(1280,720);
uniform vec3 light_direction = vec3(-0.85,-0.38,0.25);
uniform float direct_light = 1.0;
uniform sampler2D coast : filter_linear, repeat_disable;
uniform sampler2D normal_noise : filter_linear_mipmap, repeat_enable;
uniform vec2 flow_offset = vec2(0);
uniform float shaft_strength = 0.85;
uniform float weather_sun = 1.0;
#include "res://view/pond_light.gdshaderinc"

// Distinct surface openings and displaced bed footprints. Volume is drawn between.
// Artistic depth transport for the top-down scene, not a full 3D water simulation.
float opening_visibility(vec2 start, vec2 axis, vec2 cross_axis, float width) {
	// A finite opening crossing foliage fades as an area; a point probe would pop.
	float visibility = 0.0;
	for (int y=-1;y<=1;y++) {
		for (int x=-1;x<=1;x++) {
			vec2 point=start+(axis*float(y)+cross_axis*float(x))*width*0.60;
			visibility+=texture(coast,point/water_size).r;
		}
	}
	return visibility/9.0;
}
vec2 footprints(vec2 point) {
	vec2 axis = -normalize(light_direction.xy);
	vec2 cross_axis = vec2(-axis.y,axis.x);
	vec2 centre = water_size*0.5;
	float cross_span = min(centre.x/max(abs(cross_axis.x),0.001),centre.y/max(abs(cross_axis.y),0.001))*0.88;
	float noise = texture(normal_noise,(point-flow_offset*0.15)/270.0).r;
	vec2 energy = vec2(0.0);
	for (int i=0;i<4;i++) {
		float seed = float(i);
		float across = ((seed/3.0-0.5)*1.65+sin(seed*12.9+3.2)*0.06)*cross_span;
		vec2 start = centre+cross_axis*across;
		vec2 toward_sun = -axis;
		vec2 edge = mix(vec2(0),water_size,step(vec2(0),toward_sun));
		vec2 distance_to_edge = (edge-start)/(toward_sun+vec2(0.000001));
		float upstream = min(abs(distance_to_edge.x),abs(distance_to_edge.y));
		start += toward_sun*upstream+axis*(74.0+fract(seed*0.37)*30.0);
		float width = 46.0+fract(sin(seed*14.1+1.2)*43758.54)*25.0;
		float opening = opening_visibility(start,axis,cross_axis,width);
		vec2 delta = point-start-shaft_bed_offset;
		float along = dot(delta,axis)/(width*1.50);
		float across_distance = (dot(delta,cross_axis)+(noise-0.5)*width*0.12)/width;
		float bed = exp(-along*along-across_distance*across_distance*1.5);
		vec2 entry_delta = point-start;
		float entry_along = dot(entry_delta,axis)/(width*0.65);
		float entry_across = dot(entry_delta,cross_axis)/(width*0.75);
		float entry = exp(-entry_along*entry_along-entry_across*entry_across);
		float amplitude = mix(0.55,1.0,fract(seed*0.37+0.2))*opening;
		energy += vec2(bed*mix(0.78,1.0,noise),entry)*amplitude;
	}
	return min(energy,vec2(1.0))*shaft_strength*direct_light*weather_sun;
}

void fragment() {
	float sun = direct_light>0.001 ? shore_visibility_raw(UV,light_direction) : 1.0;
	float moon = moon_light>0.001 ? shore_visibility_raw(UV,moon_direction) : 1.0;
	vec2 beam = direct_light>0.001 ? footprints(UV*water_size)*texture(coast,UV).r*sun : vec2(0.0);
	// Alpha is data: blend_disabled keeps RGB independent of the entry intensity.
	COLOR = vec4(sun,moon,beam);
}
