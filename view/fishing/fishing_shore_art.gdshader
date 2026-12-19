// Feather the inner edge of each atlas region into the live soil layer.
shader_type canvas_item;
render_mode unshaded;
uniform float left_uv = 0.0;
uniform float right_uv = 1.0;
uniform float fade_left = 0.0;
uniform bool fade_both = false;
uniform bool low_groundcover = false;

void fragment() {
	vec4 ink = COLOR;
	float local_x = (UV.x - left_uv) / (right_uv - left_uv);
	float edge = fade_left > 0.5 ? local_x : 1.0 - local_x;
	ink.a *= fade_both ? smoothstep(0.0, 0.18, local_x) * (1.0 - smoothstep(0.82, 1.0, local_x))
		: smoothstep(0.0, 0.24, edge);
	if (low_groundcover) {
		// The pale painted ground blends into live soil; darker leaves and gravel remain.
		float lightness = dot(ink.rgb, vec3(0.299, 0.587, 0.114));
		ink.a *= 1.0 - smoothstep(0.40, 0.64, lightness) * 0.9;
	}
	COLOR = ink;
}
