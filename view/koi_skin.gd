class_name KoiSkin
extends RefCounted

## An SVG is rasterized once by Godot's native SVG loader. No per-pixel
## GDScript, no live SubViewport, no texture upload during swimming.
const SIZE := Vector2i(512, 256)

static func make(v: KoiView) -> ImageTexture:
	var img := bake(snapshot(v))
	return ImageTexture.create_from_image(img) if img != null else null


## Immutable values only: no live fish, Nodes or GPU resources cross threads.
static func snapshot(v: KoiView) -> Dictionary:
	return {"ind_id": v.ind_id, "body_col": v.body_col, "gradient": v.color_gradient.duplicate(true), "net": v.net,
		"sheen": v.sheen, "spot_ranges": v.spot_ranges.duplicate(true), "skin_profile": v.render_profile.get("skin",{}).duplicate(true)}


class BakeJob extends RefCounted:
	var description: Dictionary
	var image: Image
	func run() -> void:
		image = KoiSkin.bake(description)


static func bake(description: Dictionary) -> Image:
	var svg := _svg(description)
	var img := Image.new()
	var err := img.load_svg_from_string(svg)
	if err != OK:
		push_error("Koi skin SVG rasterization failed: %d" % err)
		return null
	img.generate_mipmaps()
	return img


static func _svg(v: Dictionary) -> String:
	var col: String = "#" + v.body_col.to_html(false)
	var profile: Dictionary = v.get("skin_profile",{})
	var fin_col := str(profile.get("fin_color",col))
	var fin_opacity := float(profile.get("fin_opacity",0.70))
	var tip_opacity := fin_opacity*0.55 if profile.has("fin_color") else 0.10
	var parts := PackedStringArray(['<svg xmlns="http://www.w3.org/2000/svg" width="512" height="256" viewBox="0 0 1024 512">'])
	parts.append('<defs><linearGradient id="ivory" x1="0" y1="0" x2="0" y2="1"><stop stop-color="%s"/><stop offset="0.5" stop-color="%s"/><stop offset="1" stop-color="%s"/></linearGradient>' % ["#" + v.body_col.darkened(0.14).to_html(false), col, "#" + v.body_col.darkened(0.12).to_html(false)])
	parts.append('<linearGradient id="fin" x1="0" y1="0" x2="1" y2="0"><stop stop-color="%s" stop-opacity="%.3f"/><stop offset="0.65" stop-color="%s" stop-opacity="%.3f"/><stop offset="1" stop-color="%s" stop-opacity="%.3f"/></linearGradient>' % [fin_col,fin_opacity,str(profile.get("fin_color","#fff4dc")),fin_opacity*0.643,str(profile.get("fin_color","#f1ecd9")),tip_opacity])
	parts.append('<radialGradient id="pearl"><stop stop-color="#ffffff" stop-opacity="0.13"/><stop offset="1" stop-color="#ffffff" stop-opacity="0"/></radialGradient>')
	parts.append('<clipPath id="body"><rect width="768" height="512"/></clipPath></defs>')
	parts.append('<g clip-path="url(#body)"><rect width="768" height="512" fill="url(#ivory)"/>')
	# Pigment gradients are baked into the skin, independent of moving highlights.
	# Only configured base colors use them; white patterned varieties stay ivory.
	var gradient: Dictionary = v.get("gradient", {})
	if not gradient.is_empty():
		var head := Color(str(gradient.get("head", col))).to_html(false)
		var tail := Color(str(gradient.get("tail", col))).to_html(false)
		var flank := Color(str(gradient.get("flank", col))).to_html(false)
		parts.append('<defs><linearGradient id="pigment" x1="0%%" y1="0%%" x2="100%%" y2="0%%"><stop stop-color="#%s"/><stop offset="0.42" stop-color="%s"/><stop offset="1" stop-color="#%s"/></linearGradient>' % [head, col, tail])
		parts.append('<linearGradient id="flanks" x1="0%%" y1="0%%" x2="0%%" y2="100%%"><stop stop-color="#%s" stop-opacity="0.78"/><stop offset="0.5" stop-color="#%s" stop-opacity="0"/><stop offset="1" stop-color="#%s" stop-opacity="0.78"/></linearGradient></defs>' % [flank, flank, flank])
		parts.append('<rect width="768" height="512" fill="url(#pigment)"/><rect width="768" height="512" fill="url(#flanks)"/>')
	# Species markings live in the same UV space as allele pigments. Local RNG
	# never consumes gameplay randomness, including asynchronous baking.
	if profile.has("mottle_color"):
		var rng := RandomNumberGenerator.new()
		rng.seed = hash("fish-markings:%d"%v.ind_id)
		for i in 48:
			parts.append('<ellipse cx="%.2f" cy="%.2f" rx="%.2f" ry="%.2f" fill="%s" fill-opacity="%.3f"/>'%[rng.randf_range(190,730),rng.randf_range(42,470),rng.randf_range(8,22),rng.randf_range(12,32),str(profile.mottle_color),float(profile.get("mottle_opacity",0.3))])
	if profile.has("stripe_color"):
		for side in [-1,1]:
			var y: float = 256.0+side*125.0
			parts.append('<path d="M 175 %.1f Q 430 %.1f 710 %.1f" fill="none" stroke="%s" stroke-width="%.2f" stroke-opacity="0.8"/>'%[y,y-side*12.0,y-side*24.0,str(profile.stripe_color),float(profile.get("stripe_width",0.03))*512.0])
	# Pigmentation lives in UV space and therefore cannot slide off the fish.
	for j in v.spot_ranges.size():
		var spot: Array = v.spot_ranges[j]
		var x0 := (float(spot[0]) / 0.78 + 0.035) / 1.035 * 768.0
		var x1 := (float(spot[1]) / 0.78 + 0.035) / 1.035 * 768.0
		var mid := (x0 + x1) * 0.5
		var rx := (x1 - x0) * 0.53
		var ry := float(spot[3]) * 238.0
		var cy := 256.0 + sin(float(j) * 2.9 + v.ind_id) * 33.0
		var points := PackedVector2Array()
		for i in 24:
			var a := TAU * float(i) / 24.0
			var organic := 1.0 + 0.07 * sin(a * 5.0 + j) + 0.05 * cos(a * 9.0 + j * 1.8)
			points.append(Vector2(mid + cos(a) * rx * organic, cy + sin(a) * ry * organic))
		var path := _closed_path(points)
		var pigment := "#" + (spot[2] as Color).to_html(false)
		parts.append('<path d="%s" fill="%s" stroke="%s" stroke-width="1.5" stroke-linejoin="round"/>' % [path, pigment, pigment])
	# Fine overlapping scale arcs. Head stays smooth, scale contrast is restrained.
	var scale_alpha := clampf(float(profile.get("scale_opacity",0.10 + v.net * 0.8)),0.0,0.22)
	for row in range(-12, 13):
		for xidx in range(7, 46):
			var x := float(xidx) * 16.5 + float(absi(row) % 2) * 8.25
			var y := 256.0 + float(row) * 19.0
			parts.append('<path d="M %.2f %.2f Q %.2f %.2f %.2f %.2f" fill="none" stroke="#504839" stroke-opacity="%.3f" stroke-width="1.7"/>' % [x - 6.0, y - 10.0, x + 14.0, y, x - 6.0, y + 10.0, scale_alpha])
			if v.sheen > 0.15:
				parts.append('<path d="M %.2f %.2f Q %.2f %.2f %.2f %.2f" fill="none" stroke="#fffff3" stroke-opacity="0.18" stroke-width="1"/>' % [x - 5.0, y - 9.0, x + 10.0, y - 1.0, x - 5.0, y + 8.0])
	parts.append('<ellipse cx="370" cy="222" rx="340" ry="75" fill="url(#pearl)"/>')
	# Opercula, nostrils and paired eyes, with restrained warm iris and wet highlight.
	for side in [-1.0, 1.0]:
		# Keep the paired eyes on the upper head surface, clear of the silhouette.
		var y: float = 256.0 + side * 85.0
		parts.append('<path d="M 168 %.1f Q 192 %.1f 167 %.1f" fill="none" stroke="#625949" stroke-opacity="0.25" stroke-width="2.1"/>' % [256.0 + side * 55.0, 256.0 + side * 108.0, 256.0 + side * 164.0])
		parts.append('<ellipse cx="90" cy="%.1f" rx="13" ry="11" fill="#bda879"/>' % y)
		parts.append('<ellipse cx="89" cy="%.1f" rx="9.5" ry="9" fill="#131d1d"/>' % y)
		parts.append('<circle cx="86" cy="%.1f" r="3.3" fill="#fffbed" fill-opacity="0.9"/>' % (y - 3.0))
		parts.append('<ellipse cx="57" cy="%.1f" rx="3" ry="2.5" fill="#3d4942" fill-opacity="0.5"/>' % (256.0 + side * 47.0))
	parts.append('<path d="M 29 226 Q 42 256 29 286" fill="none" stroke="#725b4b" stroke-opacity="0.35" stroke-width="2"/>')
	parts.append('</g><rect x="768" width="256" height="512" fill="url(#fin)"/>')
	# Fine fin rays in the shared fin atlas region; alpha remains translucent.
	for j in range(-12, 13):
		parts.append('<path d="M 770 256 Q 880 %.1f 1024 %.1f" fill="none" stroke="#fff5d9" stroke-opacity="0.24" stroke-width="1.4"/>' % [256.0 + float(j) * 12.0, 256.0 + float(j) * 24.0])
	return "".join(parts) + "</svg>"


static func _closed_path(points: PackedVector2Array) -> String:
	var start := (points[points.size() - 1] + points[0]) * 0.5
	var path := "M %.2f %.2f" % [start.x, start.y]
	for i in points.size():
		var end := (points[i] + points[(i + 1) % points.size()]) * 0.5
		path += " Q %.2f %.2f %.2f %.2f" % [points[i].x, points[i].y, end.x, end.y]
	return path + " Z"
