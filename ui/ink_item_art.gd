## Small food studies on a ceramic dish; visual traits follow the food definition.
class_name InkItemArt
extends Control
var food_id := ""

func _init(id: String = "") -> void:
	food_id = id
	custom_minimum_size = Vector2(136, 88)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)

func _oval(center: Vector2, radius: Vector2, color: Color) -> void:
	var points := PackedVector2Array()
	for i in 40:
		var angle := TAU * i / 40.0
		points.append(center + Vector2(cos(angle), sin(angle)) * radius)
	draw_colored_polygon(points, color)

func _draw() -> void:
	var center := size * 0.5
	var food := FoodsCodex.get_def(food_id)
	_oval(center + Vector2(0, 5), Vector2(48, 24), Color(UIPalette.TEXT, 0.06))
	_oval(center, Vector2(49, 24), Color("c4d0c1"))
	_oval(center - Vector2(0, 2), Vector2(43, 20), Color("eef0df"))
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(food_id)
	var plant: bool = food.get("food_traits", []).has("plant")
	var worm: bool = food.get("food_traits", []).has("meaty")
	for i in (8 if worm else 13):
		var at := center + Vector2(rng.randf_range(-27, 27), rng.randf_range(-11, 9))
		if worm:
			var points := PackedVector2Array()
			for j in 12: points.append(at + Vector2((j - 5) * 1.5, sin(j * 0.65 + i) * 3))
			draw_polyline(points, Color("9c5843"), 3.0, true)
			draw_polyline(points, Color("c08462"), 1.0, true)
		elif plant:
			var direction := Vector2.from_angle(rng.randf() * TAU)
			draw_line(at - direction * 6, at + direction * 7, Color("668458"), 6, true)
			draw_line(at - direction * 4, at + direction * 5, Color("b8bf7b"), 1, true)
		else:
			_oval(at, Vector2(5, 2.7) if food.get("sink_layer", "") == "surface" else Vector2(3.2, 2.7), Color("ad8555"))
			_oval(at - Vector2(0.7, 0.8), Vector2(2, 1), Color("d0b17c"))
