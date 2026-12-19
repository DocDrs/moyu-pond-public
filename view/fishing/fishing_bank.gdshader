// Damp silt grades into dry soil; the shoreline feathers into the water.
shader_type canvas_item;
render_mode unshaded;
uniform vec4 soil : source_color;
uniform vec4 wet_soil : source_color;
uniform vec4 light_soil : source_color;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = smoothstep(vec2(0), vec2(1), fract(p));
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x),
		mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

void fragment() {
	vec2 p = SCREEN_UV * vec2(1280, 720);
	float edge = 643.0 + sin(p.x * 0.006 - 0.8) * 12.0 + sin(p.x * 0.023) * 2.0;
	float distance = p.y - edge + (noise(vec2(p.x / 15.0, 0.0)) - 0.5) * 3.0;
	float wash = noise(p / vec2(70.0, 28.0));
	vec3 ground = mix(wet_soil.rgb, soil.rgb, smoothstep(2.0, 28.0, distance));
	ground = mix(ground, light_soil.rgb, smoothstep(15.0, 80.0, distance) * (0.2 + wash * 0.2));
	ground *= 0.94 + wash * 0.12;
	ground += (noise(p / vec2(2.5, 1.5)) - 0.5) * 0.019;
	COLOR = vec4(ground, smoothstep(-3.0, 3.0, distance));
}
