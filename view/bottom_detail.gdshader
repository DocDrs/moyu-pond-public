shader_type canvas_item;
render_mode unshaded;
uniform vec4 ambient_light : source_color = vec4(0.74,0.83,0.88,1.0);
uniform vec4 sun_color : source_color = vec4(1.0,0.95,0.83,1.0);
uniform float direct_light = 1.0;
uniform bool shadow_pass = false;
uniform vec2 shadow_direction = vec2(0.53,0.85);
uniform float shadow_stretch = 1.0;
uniform float moon_light = 0.0;
uniform vec4 moon_color : source_color = vec4(0.7,0.8,1.0,1.0);
void vertex() {
	if (shadow_pass) {
		VERTEX += inverse(mat2(MODEL_MATRIX[0].xy, MODEL_MATRIX[1].xy)) * shadow_direction*3.0*shadow_stretch;
	}
}
void fragment() {
	if (shadow_pass) {
		COLOR = vec4(0.008,0.045,0.052,COLOR.a*(0.08+direct_light*0.10+moon_light*0.05));
	} else {
		COLOR.rgb *= ambient_light.rgb*0.65+sun_color.rgb*direct_light*0.5+moon_color.rgb*moon_light*0.3;
	}
}
