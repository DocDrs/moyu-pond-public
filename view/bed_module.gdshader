shader_type canvas_item;
render_mode unshaded;

void fragment() {
	// Generated cutouts contain a few strongly coloured, very faint edge pixels.
	// Attenuate only low-alpha fringes during the static bake, keeping opaque detail.
	COLOR.a *= smoothstep(0.08, 0.40, COLOR.a);
}
