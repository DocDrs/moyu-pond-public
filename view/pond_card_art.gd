## 卡片缩略小景 —— 程序化水墨绘制（docs/32 阶段2）。
##
## 绘制语言对齐 decoration_layer.gd：多边形/椭圆拼合轮廓 + 主题色，无贴图无 StyleBox。
## kind："stream" 溪流塘 / "garden" 庭院塘 / "wild" 荒地（空坑·锁定坑）/ "fishing" 钓鱼卡。
## mode："built" 建成 / "empty" 空坑可建 / "locked" 未解锁 —— 荒地与建成差异靠亮度与
## 虚线水意轮廓表达：empty 水色虚线（邀请感），locked 暖木虚线更暗（未开垦）。
## 旧字段 dormant/fishing 保留兼容（分别等价 mode != "built" / kind == "fishing"）。
class_name PondCardArt
extends Control

# —— 深卡适配色板（对齐 decoration_layer 的纸墨基调，在深底上提亮）——
const POOL_WATER := Color("3f6058")
const POOL_DEEP := Color("34524b")
const SHORE_STONE := Color("5d6354")
const SHORE_STONE_LIGHT := Color("717867")
const SAND := Color("7d7660")
const GRASS := Color("4a6b45")
const GRASS_LIGHT := Color("5d8254")
const REED := Color("8a7250")
const FISH_ORANGE := Color("c97a4a")
const FISH_WHITE := Color("d8d4c2")
const LANTERN := Color("e0a84f")
const LILY := Color("c9a0ac")

var kind := "wild"       # "stream" | "garden" | "wild" | "fishing"
var mode := "built"      # "built" | "empty" | "locked"
var variant := 0
var dormant := false:
	set(value):
		dormant = value
		mode = "empty" if value else "built"
var fishing := false:
	set(value):
		fishing = value
		if value: kind = "fishing"


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)


func _oval(at: Vector2, radius: Vector2, color: Color) -> void:
	var points := PackedVector2Array()
	for i in range(28):
		var angle := TAU * float(i) / 28.0
		points.append(at + Vector2(cos(angle), sin(angle)) * radius)
	draw_colored_polygon(points, color)


## 虚线椭圆（水意轮廓）：椭圆参数化线段，隔段留缺口。
func _dashed_oval(at: Vector2, radius: Vector2, color: Color, width: float = 1.3) -> void:
	var segments := 30
	for i in range(0, segments, 2):
		var a0 := TAU * float(i) / segments
		var a1 := TAU * float(i + 1) / segments
		draw_line(at + Vector2(cos(a0) * radius.x, sin(a0) * radius.y),
			at + Vector2(cos(a1) * radius.x, sin(a1) * radius.y), color, width, true)


func _fish(at: Vector2, scale: float, color: Color) -> void:
	_oval(at, Vector2(7.0 * scale, 2.8 * scale), color)
	draw_colored_polygon(PackedVector2Array([
		at + Vector2(-5.0 * scale, 0), at + Vector2(-11.0 * scale, -4.0 * scale),
		at + Vector2(-10.0 * scale, 4.0 * scale)]), color)


func _grass_tuft(at: Vector2, strength: float) -> void:
	for blade in range(3):
		var top := at + Vector2(rand_sign(blade) * 4.0, -10.0 - blade * 3.0)
		draw_line(at, top, Color(GRASS_LIGHT, 0.55 * strength), 1.4, true)
		draw_line(top, top + Vector2(4.0, -3.0), Color(GRASS_LIGHT, 0.4 * strength), 1.2, true)


func rand_sign(i: int) -> float:
	return -1.0 if i % 2 == 0 else 1.0


func _draw() -> void:
	var w := size.x
	var h := size.y
	var rng := RandomNumberGenerator.new()
	rng.seed = 73 + variant * 91
	match kind:
		"stream": _draw_stream(w, h, rng)
		"garden": _draw_garden(w, h, rng)
		"reed": _draw_reed(w, h, rng)
		"rock": _draw_rock(w, h, rng)
		"lotus", "bamboo", "autumn": _draw_seasonal(w,h,rng)
		"fishing": _draw_fishing(w, h, rng)
		_: _draw_wild(w, h, rng)


# —— 溪流塘：S 形溪带 + 岸卵石 + 芦苇 ——
func _draw_seasonal(w: float, h: float, rng: RandomNumberGenerator) -> void:
	var center := Vector2(w*.5,h*.58)
	_oval(center,Vector2(w*.38,h*.3),POOL_WATER)
	_fish(center,0.85,FISH_ORANGE)
	for i in 7:
		var angle := rng.randf_range(0,TAU)
		var at := center+Vector2(cos(angle)*w*.3,sin(angle)*h*.25)
		match kind:
			"lotus":
				_lily_pad(at,rng.randf_range(7,13),rng)
				if i%3==0: _oval(at+Vector2(2,-3),Vector2(4,3),LILY)
			"bamboo":
				draw_line(at,at+Vector2(4,-22),GRASS_LIGHT,2,true)
				for j in 3:
					var leaf := at+Vector2(j*1.4,-j*6-3)
					draw_line(leaf,leaf+Vector2(-9,-4),GRASS,3,true)
					draw_line(leaf,leaf+Vector2(9,-6),GRASS_LIGHT,2,true)
			"autumn":
				var col := Color("b27b48") if i%2==0 else Color("a5543e")
				draw_colored_polygon(PackedVector2Array([at+Vector2(0,-8),at+Vector2(3,-2),at+Vector2(7,-3),at+Vector2(4,3),at+Vector2(-4,3),at+Vector2(-7,-3),at+Vector2(-3,-2)]),col)

func _draw_reed(w: float, h: float, rng: RandomNumberGenerator) -> void:
	var center := Vector2(w*0.5,h*0.57)
	_oval(center,Vector2(w*0.4,h*0.32),Color("526846"))
	_oval(center,Vector2(w*0.34,h*0.27),POOL_WATER)
	for i in 18:
		var angle := rng.randf_range(0.0,TAU)
		var at := center+Vector2(cos(angle)*w*0.36,sin(angle)*h*0.28)
		_grass_tuft(at,1.0)
		if i%3==0:
			var tip := at+Vector2(3,-16)
			draw_line(at,tip,GRASS_LIGHT,1.2,true)
			_oval(tip,Vector2(1.8,4),REED)
	_fish(center,0.85,FISH_ORANGE)
	_lily_pad(center+Vector2(w*0.16,h*0.07),8,rng)

func _draw_rock(w: float, h: float, rng: RandomNumberGenerator) -> void:
	var center := Vector2(w*0.5,h*0.52)
	_oval(center,Vector2(w*0.37,h*0.34),Color("3b6270"))
	_oval(center,Vector2(w*0.24,h*0.23),Color("2d4d60"))
	for i in 10:
		var angle := TAU*float(i)/10.0+rng.randf_range(-0.12,0.12)
		var at := center+Vector2(cos(angle)*w*0.35,sin(angle)*h*0.32)
		var radius := Vector2(rng.randf_range(9,16),rng.randf_range(4,8))
		draw_colored_polygon(PackedVector2Array([at+Vector2(-radius.x,-radius.y*.3),at+Vector2(-radius.x*.4,-radius.y),at+Vector2(radius.x*.7,-radius.y*.8),at+radius,at+Vector2(-radius.x*.8,radius.y)]),Color("77828a"))
	_fish(center+Vector2(-w*0.08,0),.85,FISH_WHITE)
	draw_line(center+Vector2(w*.07,-h*.12),center+Vector2(w*.16,-h*.13),Color(.8,.9,.9,.5),1,true)

func _draw_stream(w: float, h: float, rng: RandomNumberGenerator) -> void:
	var strength := _mode_strength()
	var upper := PackedVector2Array()
	var lower := PackedVector2Array()
	for i in range(25):
		var t := float(i) / 24.0
		var x := w * (0.06 + 0.88 * t)
		var center := h * 0.52 + sin(t * TAU * 1.05 + float(variant)) * h * 0.15
		var half := h * (0.19 + 0.02 * cos(t * TAU + variant))
		upper.append(Vector2(x, center - half))
		lower.append(Vector2(x, center + half))
	var band := PackedVector2Array(upper)
	for i in range(lower.size() - 1, -1, -1):
		band.append(lower[i])
	band.append(upper[0])
	draw_colored_polygon(band, Color(POOL_WATER, 0.9 * strength))
	# 深水脊
	var mid := PackedVector2Array()
	for i in range(25):
		var t := float(i) / 24.0
		var x := w * (0.06 + 0.88 * t)
		mid.append(Vector2(x, h * 0.52 + sin(t * TAU * 1.05 + float(variant)) * h * 0.15))
	draw_polyline(mid, Color(POOL_DEEP, 0.5 * strength), 5.0, true)
	if mode == "built":
		for i in range(4):   # 波光
			var t := 0.15 + 0.2 * i
			var x := w * (0.1 + 0.8 * t)
			var y := h * 0.52 + sin(t * TAU * 1.05 + float(variant)) * h * 0.15 - h * 0.08
			draw_line(Vector2(x, y), Vector2(x + rng.randf_range(14, 30), y - 0.5),
				Color(0.93, 0.93, 0.85, 0.4), 0.9, true)
		_fish(Vector2(w * 0.36, h * 0.5), 1.0, FISH_ORANGE)
		_fish(Vector2(w * 0.62, h * 0.6), 0.8, FISH_WHITE)
	# 岸线卵石
	for i in range(9):
		var t := rng.randf()
		var x := w * (0.1 + 0.8 * t)
		var center := h * 0.52 + sin(t * TAU * 1.05 + float(variant)) * h * 0.15
		var top := i < 5
		var at := Vector2(x + rng.randf_range(-8, 8), center + (-h * 0.24 if top else h * 0.24) + rng.randf_range(-3, 3))
		var palette := [SHORE_STONE, SHORE_STONE_LIGHT, SAND]
		_oval(at, Vector2(rng.randf_range(4, 9), rng.randf_range(2, 4)),
			Color(palette[i % palette.size()], 0.5 * strength))
	# 芦苇（建成独有）
	if mode == "built":
		_reed(Vector2(w * 0.14, h * 0.72), rng, 1.0)
		_reed(Vector2(w * 0.88, h * 0.3), rng, 0.8)


func _reed(at: Vector2, rng: RandomNumberGenerator, strength: float) -> void:
	for i in range(4):
		var top := at + Vector2(rng.randf_range(-6, 6), -rng.randf_range(14, 24))
		draw_line(at, top, Color(GRASS, 0.8 * strength), 1.6, true)
		_oval(top + Vector2(0, -4), Vector2(2, 5), Color(REED, 0.75 * strength))


# —— 庭院塘：圆池石边 + 荷叶 + 灯石 ——
func _draw_garden(w: float, h: float, rng: RandomNumberGenerator) -> void:
	var strength := _mode_strength()
	var center := Vector2(w * 0.46, h * 0.56)
	# 石边（先画大椭圆当边）+ 池水
	_oval(center, Vector2(w * 0.33, h * 0.4), Color(SHORE_STONE, 0.55 * strength))
	_oval(center + Vector2(0, 1), Vector2(w * 0.29, h * 0.34), Color(POOL_WATER, 0.92 * strength))
	_oval(center + Vector2(w * 0.04, h * 0.06), Vector2(w * 0.2, h * 0.22), Color(POOL_DEEP, 0.4 * strength))
	if mode == "built":
		for i in range(3):   # 波光
			var at := center + Vector2(rng.randf_range(-w * 0.16, w * 0.12), rng.randf_range(-h * 0.14, h * 0.1))
			draw_line(at, at + Vector2(rng.randf_range(12, 26), -0.5), Color(0.93, 0.93, 0.85, 0.38), 0.9, true)
		_fish(center + Vector2(-w * 0.08, -h * 0.05), 1.0, FISH_ORANGE)
		_fish(center + Vector2(w * 0.1, h * 0.08), 0.7, FISH_WHITE)
		# 荷叶与荷花
		_lily_pad(center + Vector2(w * 0.18, -h * 0.16), 11.0, rng)
		_lily_pad(center + Vector2(-w * 0.2, h * 0.12), 8.0, rng)
		# 石灯：石柱三层 + 暖光
		var lantern := Vector2(w * 0.82, h * 0.42)
		for glow in [[18.0, 0.07], [11.0, 0.1]]:
			draw_circle(lantern + Vector2(0, -12), glow[0], Color(LANTERN, glow[1] * strength))
		draw_rect(Rect2(lantern + Vector2(-4, -8), Vector2(8, 10)), Color(SHORE_STONE_LIGHT, 0.8 * strength))
		draw_rect(Rect2(lantern + Vector2(-6, -14), Vector2(12, 5)), Color(SHORE_STONE, 0.85 * strength))
		draw_rect(Rect2(lantern + Vector2(-3, -12), Vector2(6, 3)), Color(LANTERN, 0.9 * strength))
		draw_circle(lantern + Vector2(0, -17), 3.0, Color(SHORE_STONE, 0.85 * strength))
	# 岸上草
	_grass_tuft(Vector2(w * 0.1, h * 0.86), strength)
	_grass_tuft(Vector2(w * 0.92, h * 0.8), strength)


func _lily_pad(at: Vector2, radius: float, rng: RandomNumberGenerator) -> void:
	var strength := _mode_strength()
	_oval(at, Vector2(radius, radius * 0.72), Color(GRASS, 0.9 * strength))
	draw_line(at, at + Vector2(radius * 0.8, radius * 0.4), Color(POOL_DEEP, 0.5 * strength), 1.0, true)
	if rng.randf() < 0.6:
		draw_circle(at + Vector2(radius * 0.9, -4), 2.4, Color(LILY, 0.9 * strength))


# —— 荒地：空坑（水色虚线邀建）/ 锁定坑（暖木虚线更暗）——
func _draw_wild(w: float, h: float, rng: RandomNumberGenerator) -> void:
	var strength := 0.55 if mode == "empty" else 0.32
	var center := Vector2(w * 0.5, h * 0.56)
	# 未落成的池：虚线水意轮廓
	_dashed_oval(center, Vector2(w * 0.3, h * 0.32),
		Color(UIPalette.WATER if mode == "empty" else UIPalette.WOOD, 0.5 if mode == "empty" else 0.4))
	# 荒草与石块：锁定坑更荒凉（石块压草）
	_grass_tuft(Vector2(w * 0.14, h * 0.8), strength)
	_grass_tuft(Vector2(w * 0.84, h * 0.76), strength)
	_grass_tuft(Vector2(w * 0.5, h * 0.88), strength * 0.8)
	for i in range(3):
		var at := Vector2(w * (0.24 + 0.26 * i) + rng.randf_range(-6, 6), h * (0.3 if i == 1 else 0.24))
		_oval(at, Vector2(rng.randf_range(5, 9), rng.randf_range(2.5, 4.5)),
			Color(SHORE_STONE, 0.5 * strength + 0.1))
	if mode == "locked":
		# 未解锁：对角暖木虚线封地感
		draw_line(Vector2(w * 0.12, h * 0.18), Vector2(w * 0.88, h * 0.9),
			Color(UIPalette.WOOD, 0.35), 1.2, true)


# —— 钓鱼卡：保留钓竿小景，色适配深卡 ——
func _draw_fishing(w: float, h: float, rng: RandomNumberGenerator) -> void:
	var strength := 1.0
	# 一汪野水
	_oval(Vector2(w * 0.5, h * 0.62), Vector2(w * 0.36, h * 0.34), Color(POOL_WATER, 0.85 * strength))
	_oval(Vector2(w * 0.56, h * 0.68), Vector2(w * 0.24, h * 0.2), Color(POOL_DEEP, 0.45 * strength))
	for i in range(3):
		var at := Vector2(w * (0.3 + 0.18 * i), h * (0.52 + 0.08 * i))
		draw_line(at, at + Vector2(rng.randf_range(14, 28), -0.5), Color(0.93, 0.93, 0.85, 0.4), 0.9, true)
	# 钓竿与线（原画法保留）
	var rod := PackedVector2Array([Vector2(w * 0.30, h * 0.85), Vector2(w * 0.43, h * 0.17), Vector2(w * 0.53, h * 0.10)])
	draw_polyline(rod, Color(UIPalette.WOOD.lightened(0.25)), 1.6, true)
	draw_line(rod[2], Vector2(w * 0.56, h * 0.58), Color(FISH_WHITE, 0.4), 0.8, true)
	draw_circle(Vector2(w * 0.56, h * 0.58), 2.2, Color(FISH_ORANGE, 0.9))
	_grass_tuft(Vector2(w * 0.88, h * 0.84), 0.9)


## 建成/空坑/锁定 的整体墨量
func _mode_strength() -> float:
	return 1.0 if mode == "built" else (0.6 if mode == "empty" else 0.4)
