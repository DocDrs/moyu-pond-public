shader_type canvas_item;
render_mode unshaded;
uniform sampler2D base : source_color, repeat_enable, filter_linear_mipmap;
uniform vec2 world_size=vec2(1280,720);
uniform vec4 ground_tint : source_color=vec4(0.7,0.85,0.75,1);
uniform float channel_strength=0.0;
uniform bool has_terrain_depth=false;
uniform sampler2D terrain_depth : filter_linear, repeat_disable;
uniform float silt_strength=0.0;
uniform vec4 channel_layout=vec4(0.78,0.085,0.025,0.30);
uniform vec2 channel_width_variation=vec2(0.065,0.025);
uniform vec3 channel_parameters=vec3(0.49,0.6,1.0);
uniform vec2 layout_offset=vec2(0);
vec2 tile_offset(vec2 cell) {
	return fract(sin(vec2(dot(cell,vec2(127.1,311.7)),dot(cell,vec2(269.5,183.3))))*43758.5453)*7.0;
}
vec3 ground_sample(vec2 p, float lod) {
	// Blend independently offset copies across cells. The bake is static, so
	// this removes recognisable repeating gravel without ongoing frame cost.
	vec2 cell=floor(p);
	vec2 blend=smoothstep(vec2(0.0),vec2(1.0),fract(p));
	vec3 a=textureLod(base,p+tile_offset(cell),lod).rgb;
	vec3 b=textureLod(base,p+tile_offset(cell+vec2(1,0)),lod).rgb;
	vec3 c=textureLod(base,p+tile_offset(cell+vec2(0,1)),lod).rgb;
	vec3 d=textureLod(base,p+tile_offset(cell+vec2(1,1)),lod).rgb;
	return mix(mix(a,b,blend.x),mix(c,d,blend.x),blend.y);
}
void fragment() {
	vec2 p=UV*world_size/512.0+layout_offset;
	vec3 ground=ground_sample(p,1.5)*ground_tint.rgb;
	// Marsh substrate retains only scattered gravel beneath a soft silt wash.
	vec3 silt=ground_sample(p,4.0)*ground_tint.rgb;
	float wash=0.5+0.5*sin(p.x*2.1+sin(p.y*1.7))*sin(p.y*2.3);
	silt=mix(silt,vec3(0.58,0.54,0.38),0.22+wash*0.12);
	ground=mix(ground,silt,silt_strength);
	float basin=1.0-smoothstep(0.1,0.63,length((UV-vec2(0.54,0.49))*vec2(0.85,1)));
	// Broad terrain depth, leaving the actual gravel and modules at fixed scale.
	float centre=world_size.x*(channel_parameters.x+channel_layout.x*(UV.y-0.5)+0.025*sin(UV.y*4.2+channel_parameters.y)+sin(3.14159265*UV.y)*(channel_layout.y*sin(UV.y*7.0+channel_parameters.y)+channel_layout.z*sin(UV.y*13.4+channel_parameters.y*1.7)));
	float width_scale=(channel_layout.w+channel_width_variation.x*sin(UV.y*8.5+channel_parameters.y*1.3)+channel_width_variation.y*sin(UV.y*17.0+channel_parameters.y))/channel_layout.w;
	float channel=1.0-smoothstep(100.0*channel_parameters.z*width_scale,340.0*channel_parameters.z*width_scale,abs(UV.x*world_size.x-centre));
	// Shelves keep coarse detail; the deeper basin reads as quieter fine silt.
	float quiet=max(basin*0.65,channel*channel_strength*1.5);
	ground=mix(ground,ground_sample(p,3.5)*ground_tint.rgb,clamp(quiet,0.0,0.80));
	ground=mix(ground,vec3(0.06,0.18,0.16),basin*0.24+channel*channel_strength);
	if (has_terrain_depth) {
		float depth=texture(terrain_depth,UV).r;
		float wet_shallow=smoothstep(0.0,0.06,depth)*(1.0-smoothstep(0.18,0.72,depth));
		ground=mix(ground,ground_sample(p,0.0)*ground_tint.rgb*vec3(1.10,1.04,0.90),wet_shallow*0.62);
	}
	COLOR=vec4(ground,1);
}
