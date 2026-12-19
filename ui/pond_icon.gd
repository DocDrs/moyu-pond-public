## 程序化矢量图标（docs/32 阶段3）—— 与 decoration_layer.gd 同语言：圆/椭圆/折线拼合。
##
## 用法：PondIcon.new("coin", 18.0) 直接入 HBox/VBox；无纹理无贴图，_draw 即绘，
## 不占常驻显存；图标只在控件可见时绘制（壁纸态零开销）。
## kind 一览：coin 铜钱 / fish 鱼 / food 饵料粒 / water 水纹 / deco 荷景 / rod 钓竿 / lock 锁
##   / crab 蟹 / snail 螺 / shrimp 虾 / mussel 蚌（物种形态，对应 species.json render.morphology）
##   / palette 花色三彩 / book 图鉴册
##   / lantern 石灯笼（岸上装饰通用）/ roe 鱼卵（繁殖增益标记）。
## 物种/花色图标用 color 覆写主题色：剪影态传深色调，花色册传等位基因 render.body。
class_name PondIcon
extends Control

const GRASS_ICON := Color("4a6b45")

var kind := "coin"
var color := Color.TRANSPARENT      # 缺省用 kind 主题色


func _init(p_kind: String = "coin", p_size: float = 18.0, p_color: Color = Color.TRANSPARENT) -> void:
	kind = p_kind
	color = p_color
	custom_minimum_size = Vector2(p_size, p_size)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)


func _draw() -> void:
	var s := minf(size.x, size.y)
	if s <= 0.0:
		return
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE * (s / 24.0))
	match kind:
		"coin": _draw_coin()
		"fish": _draw_fish()
		"food": _draw_food()
		"water": _draw_water()
		"deco": _draw_deco()
		"rod": _draw_rod()
		"lock": _draw_lock()
		"crab": _draw_crab()
		"snail": _draw_snail()
		"shrimp": _draw_shrimp()
		"mussel": _draw_mussel()
		"palette": _draw_palette()
		"book": _draw_book()
		"lantern": _draw_lantern()
		"roe": _draw_roe()
		_: _draw_coin()


func _oval(at: Vector2, radius: Vector2, fill: Color) -> void:
	var points := PackedVector2Array()
	for i in range(20):
		var angle := TAU * float(i) / 20.0
		points.append(at + Vector2(cos(angle) * radius.x, sin(angle) * radius.y))
	draw_colored_polygon(points, fill)


## 调用方可用 color 覆写缺省主题色
func _tint(fallback: Color) -> Color:
	return fallback if color == Color.TRANSPARENT else color


## 铜钱：暖金外圆 + 深色方孔（中式水墨语义的金币）
func _draw_coin() -> void:
	draw_circle(Vector2(12, 12), 10.0, _tint(UIPalette.GOLD))
	draw_arc(Vector2(12, 12), 10.0, 0.0, TAU, 32, UIPalette.GOLD.darkened(0.22), 1.6, true)
	draw_arc(Vector2(12, 12), 7.6, 0.0, TAU, 28, Color(UIPalette.GOLD.darkened(0.22), 0.55), 1.0, true)
	draw_rect(Rect2(9.2, 9.2, 5.6, 5.6), Color(UIPalette.TEXT_ON_ACCENT, 0.9), true)


func _draw_fish() -> void:
	var main := _tint(UIPalette.TEXT)
	_oval(Vector2(13, 12), Vector2(6.5, 3.8), main)
	draw_colored_polygon(PackedVector2Array([
		Vector2(7, 12), Vector2(2.5, 8.5), Vector2(2.5, 15.5)]), main)
	draw_circle(Vector2(16.5, 11), 1.1, UIPalette.BG)


func _draw_food() -> void:
	var main := _tint(Color("a8845a"))
	_oval(Vector2(9, 9.5), Vector2(3.4, 2.6), main)
	_oval(Vector2(15.5, 10), Vector2(2.8, 2.2), main.lightened(0.12))
	_oval(Vector2(12, 15.5), Vector2(3.4, 2.6), main.darkened(0.12))
	draw_arc(Vector2(9, 9.5), 3.4, 0.4, 2.2, 8, Color(UIPalette.TEXT_ON_ACCENT, 0.35), 0.7, true)


func _draw_water() -> void:
	var main := _tint(UIPalette.WATER)
	for row in range(3):
		var y := 7.0 + row * 5.0
		var wave := PackedVector2Array()
		for i in range(9):
			var t := float(i) / 8.0
			wave.append(Vector2(3.0 + 18.0 * t, y + sin(t * TAU + float(row)) * 1.6))
		draw_polyline(wave, Color(main, 0.9 - 0.2 * row), 1.6, true)


func _draw_deco() -> void:
	var main := _tint(GRASS_ICON)
	_oval(Vector2(9.5, 14.5), Vector2(6.0, 4.2), main)
	draw_line(Vector2(9.5, 14.5), Vector2(14.0, 17.0), Color(UIPalette.BG, 0.5), 1.0, true)
	draw_circle(Vector2(16.5, 8.5), 2.6, Color("c9a0ac"))
	draw_circle(Vector2(16.5, 8.5), 1.1, Color("e8c46a"))


func _draw_rod() -> void:
	var main := _tint(UIPalette.WOOD.lightened(0.3))
	draw_line(Vector2(5, 20), Vector2(14.5, 4.5), main, 1.8, true)
	draw_line(Vector2(14.5, 4.5), Vector2(17.5, 14.5), Color(UIPalette.TEXT, 0.5), 0.9, true)
	draw_circle(Vector2(17.5, 16), 1.7, Color("c97a4a"))


func _draw_lock() -> void:
	var main := _tint(UIPalette.TEXT_MUTED)
	draw_arc(Vector2(12, 9.5), 4.2, PI, TAU, 12, main, 1.8, true)
	draw_rect(Rect2(6.5, 9.5, 11, 8.5), main, true)
	draw_circle(Vector2(12, 13.5), 1.4, UIPalette.BG)


## 底栖形态图标（docs/33）：色板对齐 species.json 各 render.body。
func _draw_crab() -> void:
	var main := _tint(Color("c9803f"))
	for side in [-1.0, 1.0]:
		for i in range(3):
			var y := 11.5 + i * 3.0
			draw_line(Vector2(12 + side * 4.2, y), Vector2(12 + side * (8.0 + float(i)), y + 2.6), Color(main, 0.85), 1.2, true)
	_oval(Vector2(12, 13), Vector2(5.4, 3.8), main)
	draw_line(Vector2(8.2, 11.2), Vector2(6.0, 9.4), Color(main, 0.85), 1.2, true)
	draw_line(Vector2(15.8, 11.2), Vector2(18.0, 9.4), Color(main, 0.85), 1.2, true)
	_oval(Vector2(4.8, 8.4), Vector2(2.4, 1.9), main)
	_oval(Vector2(19.2, 8.4), Vector2(2.4, 1.9), main)
	draw_circle(Vector2(10.2, 10.6), 0.8, UIPalette.BG)
	draw_circle(Vector2(13.8, 10.6), 0.8, UIPalette.BG)


func _draw_snail() -> void:
	var main := _tint(Color("ae6550"))
	_oval(Vector2(11, 17.2), Vector2(7.2, 2.4), main.darkened(0.15))
	draw_line(Vector2(16.5, 15.8), Vector2(19.5, 11.5), Color(main, 0.9), 1.1, true)
	draw_circle(Vector2(19.7, 11.0), 0.9, main)
	draw_line(Vector2(14.5, 15.4), Vector2(16.5, 10.8), Color(main, 0.9), 1.1, true)
	draw_circle(Vector2(16.7, 10.3), 0.9, main)
	draw_arc(Vector2(9.5, 11.5), 6.2, 0, TAU, 24, main, 2.4, true)
	draw_arc(Vector2(9.5, 11.5), 3.4, 0, TAU, 20, Color(main, 0.9), 1.8, true)
	draw_circle(Vector2(9.5, 11.5), 1.2, main)


func _draw_shrimp() -> void:
	var main := _tint(Color("e06c55"))
	var body := PackedVector2Array()
	for i in range(9):
		var t := float(i) / 8.0
		body.append(Vector2(5.0 + 13.0 * t, 8.0 + sin(t * PI) * 6.0))
	draw_polyline(body, main, 3.6, true)
	draw_colored_polygon(PackedVector2Array([
		Vector2(5, 8), Vector2(2.2, 5.2), Vector2(4.2, 10.2)]), main)
	draw_line(Vector2(18, 8), Vector2(21.5, 10.5), Color(main, 0.75), 0.9, true)
	draw_line(Vector2(18, 8), Vector2(21.0, 13.5), Color(main, 0.75), 0.9, true)
	draw_circle(Vector2(16.8, 7.0), 0.9, UIPalette.BG)


func _draw_mussel() -> void:
	var main := _tint(Color("746c4f"))
	draw_colored_polygon(PackedVector2Array([
		Vector2(12, 14.5), Vector2(5, 16.5), Vector2(9, 19.5), Vector2(15.5, 19), Vector2(19, 16)]), main.darkened(0.12))
	draw_colored_polygon(PackedVector2Array([
		Vector2(12, 14.5), Vector2(6, 12), Vector2(9, 7), Vector2(15, 6.5), Vector2(18.5, 11.5)]), main)
	for tip in [Vector2(8.5, 7.5), Vector2(13.5, 7.0), Vector2(17.0, 9.5)]:
		draw_line(Vector2(12, 14.5), tip, Color(UIPalette.BG, 0.4), 0.8, true)


## 花色三彩（花色册座标头）：三枚色点，色相取自常用 render.body 色系。
func _draw_palette() -> void:
	draw_circle(Vector2(8.5, 9), 3.2, Color("d6532a"))
	draw_circle(Vector2(15.5, 9), 3.2, UIPalette.WATER)
	draw_circle(Vector2(12, 15.5), 3.2, UIPalette.ACCENT)


func _draw_book() -> void:
	var main := _tint(UIPalette.TEXT)
	draw_rect(Rect2(5, 4.5, 14, 15), Color(main, 0.0), false, 1.6)
	draw_line(Vector2(9, 4.5), Vector2(9, 19.5), Color(main, 0.9), 1.4, true)
	draw_line(Vector2(11.5, 9), Vector2(16.5, 9), Color(main, 0.6), 1.0, true)
	draw_line(Vector2(11.5, 12.5), Vector2(16.5, 12.5), Color(main, 0.6), 1.0, true)


## 石灯笼（岸上装饰通用，docs/33 v2）：暖石立柱 + 顶盖 + 灯窗。
func _draw_lantern() -> void:
	var main := _tint(Color("9a8f78"))
	draw_colored_polygon(PackedVector2Array([
		Vector2(6, 5.5), Vector2(18, 5.5), Vector2(16.5, 8), Vector2(7.5, 8)]), main)
	draw_rect(Rect2(8.2, 8, 7.6, 6.4), main, true)
	draw_rect(Rect2(10.2, 9.6, 3.6, 3.2), Color(UIPalette.ACCENT, 0.9), true)
	draw_rect(Rect2(10.6, 14.4, 2.8, 4.2), main, true)
	draw_rect(Rect2(7.5, 18.6, 9, 1.6), main, true)


## 鱼卵两粒（繁殖增益 fertility_aura 标记）。
func _draw_roe() -> void:
	var main := _tint(UIPalette.ACCENT)
	draw_circle(Vector2(9, 13), 3.6, main)
	draw_circle(Vector2(15, 10.5), 3.0, main.lightened(0.18))
	draw_circle(Vector2(10.2, 11.8), 1.0, Color(UIPalette.TEXT_ON_ACCENT, 0.7))
	draw_circle(Vector2(16, 9.6), 0.9, Color(UIPalette.TEXT_ON_ACCENT, 0.7))
