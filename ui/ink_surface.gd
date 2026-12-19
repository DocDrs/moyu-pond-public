## Static paper fibers and diluted ink washes. No shader, timers or input area.
class_name InkSurface
extends Control

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	resized.connect(queue_redraw)

func _draw() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 74123
	for i in range(int(size.x * size.y / 950.0)):
		var at := Vector2(rng.randf() * size.x, rng.randf() * size.y)
		draw_line(at, at + Vector2(rng.randf_range(1, 5), rng.randf_range(-0.7, 0.7)), Color(UIPalette.WOOD, 0.09), 0.6)
	# Quiet ink at the edges leaves the reading and action areas clear.
	for i in range(4):
		var center := Vector2(size.x + 35 - i * 32, size.y - 24 + i * 14)
		var points := PackedVector2Array()
		for j in range(44):
			var angle := TAU * j / 44.0
			var spread := 1.0 + sin(angle * 5.0 + i) * 0.12
			points.append(center + Vector2(cos(angle) * 190, sin(angle) * 68) * spread)
		draw_colored_polygon(points, Color(UIPalette.WATER, 0.019))

static func apply(panel: Control) -> void:
	var surface := InkSurface.new()
	panel.add_child(surface)
	panel.move_child(surface, 0)
	# A plain Control child of a Container uses its full rect rather than a slot.
	surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
