// Directional occlusion against the existing shoreline footprint.
// Fixed assumed shore height; this is a 2.5D proxy, not a tree geometry shadow.
uniform vec3 moon_direction = vec3(0.45,0.35,0.8);
uniform vec4 moon_color : source_color = vec4(0.72,0.84,1.0,1.0);
uniform float moon_light = 0.0;
uniform sampler2D light_field : filter_linear, repeat_disable;
uniform bool has_light_field = false;
uniform float shore_height = 18.0;
// World-space transport from the surface opening to the bed footprint.
uniform vec2 shaft_bed_offset = vec2(0);
float shore_visibility_raw(vec2 uv, vec3 direction) {
	vec2 ray=direction.xy/max(direction.z,0.30)*shore_height/water_size;
	float coverage=0.0;
	float weight=0.0;
	for (int i=1;i<=8;i++) {
		vec2 sample_uv=uv+ray*float(i)/8.0;
		// Screen boundaries do not stand for physical walls.
		vec2 margin=vec2(16.0)/water_size;
		if (sample_uv.x<margin.x || sample_uv.y<margin.y || sample_uv.x>1.0-margin.x || sample_uv.y>1.0-margin.y) { continue; }
		float wet=texture(coast,sample_uv).r;
		float w=1.0-float(i)/10.0;
		coverage+=(1.0-wet)*w;
		weight+=w;
	}
	return 1.0-0.60*smoothstep(0.0,1.0,coverage/max(weight,0.001));
}

float shore_visibility(vec2 uv, vec3 direction) {
	if (has_light_field) {
		vec2 visibility = texture(light_field,uv).rg;
		return dot(direction,light_direction)>dot(direction,moon_direction) ? visibility.r : visibility.g;
	}
	return shore_visibility_raw(uv,direction);
}

float sunlight_shaft(vec2 uv) {
	return has_light_field ? texture(light_field,uv).b : 0.0;
}

float sunlight_at_depth(vec2 uv, float height) {
	if (!has_light_field) { return 0.0; }
	vec2 sample_uv = uv+shaft_bed_offset*clamp(height,0.0,1.0)/water_size;
	if (sample_uv.x<0.0 || sample_uv.y<0.0 || sample_uv.x>1.0 || sample_uv.y>1.0) { return 0.0; }
	float energy = texture(light_field,sample_uv).b;
	// The opening is narrower; scattering broadens towards the bed.
	return pow(max(energy,0.0),mix(1.0,1.7,height))*mix(0.78,1.15,height);
}

float sunlight_entry(vec2 uv) {
	return has_light_field ? texture(light_field,uv).a : 0.0;
}
