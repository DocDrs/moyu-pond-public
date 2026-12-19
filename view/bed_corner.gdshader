shader_type canvas_item;
render_mode unshaded;
uniform vec2 source_origin=vec2(0);
uniform vec2 corner=vec2(0);
uniform float strength=1.0;
void fragment() {
	vec2 local=(UV-source_origin)*2.0;
	vec2 distance=mix(1.0-local,local,corner);
	vec2 fade=smoothstep(vec2(0.0),vec2(0.38),distance);
	vec4 geology=texture(TEXTURE,UV);
	COLOR=vec4(geology.rgb,geology.a*fade.x*fade.y*strength);
}
