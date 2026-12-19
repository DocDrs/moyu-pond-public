// Subtle pigment pooling and dry brush grain on scenery; UI stays crisp.
shader_type canvas_item;
render_mode unshaded;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float wash(vec2 p) {
	vec2 cell = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(cell), hash(cell + vec2(1, 0)), f.x),
		mix(hash(cell + vec2(0, 1)), hash(cell + vec2(1, 1)), f.x), f.y);
}

void fragment() {
	vec4 pigment = COLOR;
	float grain = hash(FRAGCOORD.xy);
	float pooling = wash(FRAGCOORD.xy / 32.0) * 0.7 + wash(FRAGCOORD.xy / 9.0) * 0.3;
	float luminance = dot(pigment.rgb, vec3(0.299, 0.587, 0.114));
	pigment.rgb = mix(pigment.rgb, vec3(luminance), 0.12);
	pigment.rgb *= 0.94 + pooling * 0.12;
	pigment.rgb += (grain - 0.5) * 0.014;
	COLOR = pigment;
}
