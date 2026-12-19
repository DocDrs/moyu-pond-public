## Cached, deterministic scenery: distant woodland and a shore seen from the water's edge.
## Drawing only changes when the fishing spot changes; water animation stays in its shader.
extends Node2D

var foreground := false
var water_details := false
var ambience: Dictionary = {}


func _init() -> void:
	var ink := ShaderMaterial.new()
	ink.shader = preload("res://view/fishing/fishing_ink.gdshader")
	material = ink


func configure(values: Dictionary, near_bank: bool, on_water: bool = false) -> void:
	ambience = values
	foreground = near_bank
	water_details = on_water
	queue_redraw()


func _oval(at: Vector2, radius: Vector2, color: Color) -> void:
	var points := PackedVector2Array()
	for i in 32:
		var angle := TAU * i / 32.0
		points.append(at + Vector2(cos(angle), sin(angle)) * radius)
	draw_colored_polygon(points, color)


func _draw() -> void:
	if ambience.is_empty():
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 2048
	var sky := Color(str(ambience["sky_bottom"]))
	var shore := Color(str(ambience["far_shore"]))
	var foliage := Color(str(ambience["veg_tint"]))
	if water_details:
		# Sparse shoreline pads frame the open casting area without obscuring the float.
		for side in 2:
			for i in 10:
				var at := Vector2(rng.randf_range(18, 220) if side == 0 else rng.randf_range(1120, 1280), rng.randf_range(454, 602))
				var radius := Vector2(rng.randf_range(9, 19), rng.randf_range(3, 7))
				_oval(at + Vector2(0, 3), radius * 1.2, Color(shore.darkened(0.3), 0.16))
				_oval(at, radius, foliage.lerp(sky, 0.16))
				draw_line(at, at + Vector2(radius.x * 0.8, -radius.y * 0.4), foliage.darkened(0.25), 1.0, true)
		return
	if not foreground:
		# Atmospheric perspective: three continuous ridgelines behind the woodland.
		for layer in 3:
			var ridge := PackedVector2Array([Vector2(-20, 340)])
			for x in range(-20, 1301, 12):
				var y := 240.0 + layer * 18.0 - sin(x * 0.004 + layer * 1.7) * 24.0 - sin(x * 0.009 + layer) * 10.0
				ridge.append(Vector2(x, y))
			ridge.append(Vector2(1300, 340))
			draw_colored_polygon(ridge, shore.lerp(sky, 0.75 - layer * 0.18))
		for i in 95:
			var x := i * 14.0 + rng.randf_range(-8, 8)
			var base := 305.0 - sin(x * 0.006) * 3.0
			var height := rng.randf_range(16, 48) * (0.7 + 0.3 * absf(sin(x * 0.008)))
			var color := shore.lerp(sky, rng.randf_range(0.05, 0.24))
			# Connected undergrowth hides trunks and grounds the tree crowns.
			_oval(Vector2(x, base - 9), Vector2(22, 16), color.darkened(0.04))
			for crown in 3:
				_brush_crown(Vector2(x + (crown - 1) * 7.0, base - height + absf(crown - 1) * 7.0), Vector2(height * 0.43, height * 0.45), color, x + crown)
		# Small warm breaks along the far waterline.
		draw_line(Vector2(0, 300), Vector2(1280, 300), sky.darkened(0.18), 2.0, true)
		# A few distant birds keep the large sky from feeling empty.
		for i in 3:
			var at := Vector2(470 + i * 24, 164 + sin(i * 2.0) * 12)
			draw_polyline(PackedVector2Array([at + Vector2(-5, -2), at, at + Vector2(5, -2)]), Color(shore, 0.45), 1.0, true)
		return



func _brush_crown(at: Vector2, radius: Vector2, color: Color, phase: float) -> void:
	var contour := PackedVector2Array()
	for i in 48:
		var angle := TAU * i / 48.0
		var ragged := 1.0 + sin(angle * 7.0 + phase) * 0.1 + sin(angle * 13.0 + phase * 0.3) * 0.055
		contour.append(at + Vector2(cos(angle), sin(angle)) * radius * ragged)
	draw_colored_polygon(contour, color)
	draw_polyline(contour, Color(color.lightened(0.12), 0.18), 2.0, true)

