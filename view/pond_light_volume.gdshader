shader_type canvas_item;
render_mode unshaded;
uniform vec2 water_size = vec2(1280,720);
uniform sampler2D coast : filter_linear, repeat_disable;
uniform vec3 light_direction = vec3(-0.85,-0.38,0.25);
uniform float direct_light = 1.0;
uniform vec4 sun_color : source_color = vec4(1.0,0.95,0.83,1.0);
uniform vec2 height_range = vec2(0.02,0.52);
uniform int depth_samples = 4;
uniform float quality = 1.0;
#include "res://view/pond_light.gdshaderinc"
void fragment() {
	float density = 0.0;
	for (int i=0;i<4;i++) {
		if (i>=depth_samples) { break; }
		float height = mix(height_range.x,height_range.y,(float(i)+0.5)/float(depth_samples));
		density += sunlight_at_depth(UV,height)*mix(0.72,1.0,height);
	}
	density /= float(depth_samples);
	// Local forward scattering between the bed and surface, sorted around fish.
	float thickness = height_range.y-height_range.x;
	float alpha = density*thickness*0.58*mix(1.0,0.72,quality)*texture(coast,UV).r;
	COLOR = vec4(mix(sun_color.rgb,vec3(0.72,0.87,0.91),0.12),alpha);
}
