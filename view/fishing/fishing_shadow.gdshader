shader_type canvas_item;
render_mode unshaded;

void fragment() {
	// Diffuse fish silhouettes beneath the surface rather than hard cutout ovals.
	vec2 p = (UV - vec2(0.5)) * 2.0;
	float fade = 1.0 - smoothstep(0.45, 1.0, length(p));
	COLOR.a *= fade;
}
