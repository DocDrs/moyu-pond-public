## 装饰渲染层（05 §5/§6/§6.5）—— 纯 view，sim 零改动。
##
## 数据驱动：渲染内容 = 当前塘实例 decorations 清单，同一件多条目重复绘制错位摆放。
## zone=shore 的实例挂在 ShoreLayer 之下（纯净视图随岸层隐藏，buff 不失效）；
## zone=water 的实例画在水体层内（半透明 + 底影/水纱暗示水下）。
## 摆放位置确定性：hash(塘 id + 装饰 id + 次序) 在岸线/水面候选点中取点，
## 同一存档反复进出位置不变。05 §6 拍板：位置只为好看，不做摆盘模拟。
## 画法对齐池底模块：生成式 draw（多边形/椭圆拼合轮廓 + 主题色），无 StyleBoxFlat。
## 绘制坐标系：各绘制函数以局部原点为基准作画，_draw 统一施加
## 「位移到摆放点 × ITEM_SCALE」的变换——尺寸集中一处，不散落魔法数。
class_name DecorationLayer
extends Node2D

const CANDIDATE_STEP := 14.0     # 候选点扫描步长（px）
const SHORE_PROBE := 40.0        # 岸上点：距水体边界的最远距离
const WATER_PROBE := 26.0        # 水中点：离岸的最小留白
const JITTER := 16.0             # 自然抖动幅度
const SPOT_GAP := 64.0           # 同件多条目的最小间距
const SPOT_STRIDE := 17          # 候选点游进步长（质数，防与扫描网格共振）
const ITEM_SCALE := 1.4          # 装饰整体尺度（对齐池底石块的体量感）
const ITEM_SCALES := {"bamboo_fence":2.1} # enclosure panels use their own native size
const LIFE_SHADER = preload("res://view/decoration_life.gdshader")
const BENDING := {"water_grass":[32.0,3.4],"reed_bundle":[62.0,2.6],"water_fern":[38.0,3.2],"hornwort":[60.0,3.8]}
const WOOD_IDS := ["bamboo_fence","wooden_wharf","driftwood"]
const LEAF_IDS := ["water_grass","reed_bundle","water_fern","hornwort","lotus","moss_ball"]

# —— 主题色（对齐池底模块的纸墨基调，全部集中此处）——
const STONE_DARK := Color(0.33, 0.37, 0.34)
const STONE_MID := Color(0.45, 0.49, 0.45)
const STONE_LIGHT := Color(0.58, 0.62, 0.57)
const PEBBLE_SAND := Color(0.70, 0.66, 0.58)
const PEBBLE_TAN := Color(0.62, 0.58, 0.50)
const MOSS := Color(0.28, 0.44, 0.28)
const GRASS_GREEN := Color(0.27, 0.46, 0.30)
const GRASS_LIGHT := Color(0.38, 0.58, 0.36)
const BAMBOO_MAIN := Color(0.55, 0.60, 0.38)
const BAMBOO_DARK := Color(0.42, 0.48, 0.29)
const WOOD_DARK := Color(0.36, 0.27, 0.19)
const WOOD_MID := Color(0.47, 0.36, 0.25)
const WOOD_LIGHT := Color(0.58, 0.46, 0.33)
const REED_HEAD := Color(0.52, 0.42, 0.30)
const HORNWORT := Color(0.16, 0.30, 0.20)   # 狐尾藻：暗绿偏墨
const BUBBLE := Color(0.80, 0.92, 0.90)
const LILY_PINK := Color(0.92, 0.72, 0.78)
const WATER_TINT := Color(0.36, 0.55, 0.52)
const SHADOW := Color(0.07, 0.11, 0.09)
const LANTERN_GLOW := Color(1.0, 0.76, 0.40)
const LANTERN_WINDOW := Color(1.0, 0.88, 0.58)

# 水中件的水纱/底影半径（px，按件视觉体量定；绘制时乘 ITEM_SCALE）
const WATER_RADIUS := {
	"water_grass": 24.0, "reed_bundle": 24.0, "driftwood": 34.0,
	"pebble_beach": 30.0, "moss_ball": 16.0, "spring_stone": 20.0,
	"water_fern": 26.0, "lotus": 26.0, "hornwort": 30.0,
}

# 贴水面而非水下的件：不画水下底影与水纱（睡莲自带淡倒影）——塘内禁器物整改后的唯一特例
const FLOATING_IDS := ["lotus"]

var zone := "water"              # "shore" | "water"（05 §5 zone 枚举）
var main: Control = null         # main.gd，读 pond / WATER
var _items: Array = []           # [{id, position, seed, toward_angle}]
var _sig := ""
var _paint_only := false
var _portrait := false
var _visuals: Array[DecorationLayer] = []
var _clock := 0.0
var paint_count := 0
var _part: Dictionary = {}
var _motion_parts: Array[DecorationLayer] = []

static var _shore_cache: Dictionary = {}
static var _water_cache: Dictionary = {}


func setup_portrait(deco_id: String, position_in_view: Vector2, variant: int = 0, appearance_seed: int = -1) -> void:
	# Share the exact pond draw path, without laying out a simulated pond.
	setup_scenery(deco_id,position_in_view,variant,appearance_seed,"",false)


## Scene adapters can reuse the art without a Pond, simulation or inventory item.
## Emergent reeds may use shore lighting; catalog portraits freeze all motion.
func setup_scenery(deco_id: String, at: Vector2, variant: int = 0, appearance_seed: int = -1, zone_override: String = "", moving: bool = true) -> void:
	zone = DecorationCodex.zone(deco_id) if zone_override.is_empty() else zone_override
	_items = [{"id":deco_id,"position":at,"seed":hash("decoration-portrait:"+deco_id) if appearance_seed==-1 else appearance_seed,"variant":variant,"toward_angle":0.0}]
	_portrait = not moving
	set_process(false)
	_rebuild_visuals()


func _process(delta: float) -> void:
	var sig := _signature()
	if sig!=_sig:
		_sig = sig
		_rebuild()
	if _visuals.is_empty() or not is_visible_in_tree(): return
	_clock += minf(delta,0.1)
	if main!=null and main.flow!=null:
		advance_motion(main.flow.clock,main.flow.wind,Vector2.ZERO,true,main.flow)
	else:
		advance_motion(_clock,Vector2(8,2),Vector2(2,0))


## 签名 = zone + 塘 + 摆放清单 + 尺寸 + 环境；任一变化即重排重绘。
func _signature() -> String:
	var pond: Pond = main.pond if main != null else null
	if pond == null:
		return ""
	var size: Vector2 = main.WATER.size
	return "%s|%s|%s|%s|%s" % [zone, pond.id, pond.decorations, size,
		str(PondLandscape.selected_preset().get("id", ""))]


func _rebuild() -> void:
	var pond: Pond = main.pond
	_items = []
	if pond != null and not pond.decorations.is_empty():
		_layout(pond)
		_items.sort_custom(func(a: Dictionary, b: Dictionary): return a.position.y < b.position.y)
	_rebuild_visuals()


func _rebuild_visuals() -> void:
	for visual in _visuals: visual.queue_free()
	_visuals.clear()
	for item in _items:
		var id := str(item.id)
		if not DecorationCodex.has(id): continue
		var visual := DecorationLayer.new()
		visual._paint_only = true
		visual.zone = zone
		var local_item: Dictionary = item.duplicate(true)
		local_item.position = Vector2.ZERO
		visual._items = [local_item]
		visual.position = item.position
		visual.set_process(false)
		var mat := ShaderMaterial.new()
		mat.shader = LIFE_SHADER
		mat.set_shader_parameter("underwater",zone=="water" and not FLOATING_IDS.has(id))
		mat.set_shader_parameter("surface_kind",3.0 if id=="lantern_stone" else 1.0 if WOOD_IDS.has(id) else 2.0 if LEAF_IDS.has(id) else 0.0)
		mat.set_shader_parameter("motion_phase",float(posmod(int(item.seed),10000))*0.001)
		if BENDING.has(id):
			mat.set_shader_parameter("bend_height",BENDING[id][0])
			mat.set_shader_parameter("bend_amount",BENDING[id][1])
			mat.set_shader_parameter("motion_active",0.0 if _portrait else 1.0)
		visual.material = mat
		add_child(visual)
		_visuals.append(visual)
		if id=="reed_bundle":
			if main != null:
				# The pond is overhead; standalone fishing adapters keep their side view.
				var reed_variant := posmod(int(item.get("variant",0)),ReedMargin.VARIANTS)
				var reed_width := ReedMargin.crown_width(float(posmod(int(item.seed),10000))/9999.0,zone=="water",reed_variant in [3,7])
				var crown := ReedMargin.make_visual({"position":Vector2.ZERO,"width":reed_width,"angle":float(posmod(int(item.seed),6283))*.001,"variant":reed_variant,"seed":item.seed,"shallow":zone=="water"})
				crown.name="TopDownReed"
				visual.add_child(crown)
			else:
				visual._build_reed_parts(local_item)


func render_materials() -> Array[ShaderMaterial]:
	var result: Array[ShaderMaterial] = []
	for visual in _visuals:
		result.append(visual.material as ShaderMaterial)
		for part in visual._motion_parts: result.append(part.material as ShaderMaterial)
		var crown: Sprite2D=visual.get_node_or_null("TopDownReed")
		if crown != null: result.append(crown.material as ShaderMaterial)
	return result


func advance_motion(time: float, wind: Vector2, current: Vector2, active: bool = true, flow: PondFlow = null) -> void:
	for visual in _visuals:
		var mat := visual.material as ShaderMaterial
		var id := str(visual._items[0].id)
		if not BENDING.has(id): continue
		var crown: Sprite2D=visual.get_node_or_null("TopDownReed")
		if crown != null:
			crown.material.set_shader_parameter("motion_time",time)
			crown.material.set_shader_parameter("motion_active",1.0 if active else 0.0)
			crown.material.set_shader_parameter("wind_force",wind if active else Vector2.ZERO)
			continue
		var local_current := flow.current_at(visual.position,0.28) if flow!=null else current
		var materials: Array[ShaderMaterial] = [mat]
		for part in visual._motion_parts: materials.append(part.material as ShaderMaterial)
		for target in materials:
			target.set_shader_parameter("motion_time",time)
			target.set_shader_parameter("flow_force",wind*0.5 if id=="reed_bundle" else local_current)
			target.set_shader_parameter("motion_active",1.0 if active else 0.0)


## 按装饰 id 分组计次，逐件在候选点中取位（同件错位、跨件不挤同点）。
func _layout(pond: Pond) -> void:
	var size: Vector2 = main.WATER.size
	var counts := {}
	for deco_id in pond.decorations:
		var id := str(deco_id)
		counts[id] = int(counts.get(id, 0)) + 1
	for id in counts:
		var def := DecorationCodex.get_def(str(id))
		if def.is_empty() or str(def.get("zone", "")) != zone:
			continue
		var spots := _spots(_candidates(size), "%s:%s" % [pond.id, str(id)], int(counts[id]), size, zone == "water")
		for ordinal in spots.size():
			var spot: Dictionary = spots[ordinal]
			var item := {"id": str(id), "position": spot.position, "seed": spot.seed,"variant":DecorationAssemblies.choice(str(id),pond.id,ordinal)}
			if zone == "shore":
				item["toward_angle"] = _toward_water(spot.raw, size).angle() - PI / 2.0
			_items.append(item)


## 候选点：岸上=陆地且近水；水中=水体且离岸留白。结果按环境+尺寸缓存。
func _candidates(size: Vector2) -> PackedVector2Array:
	var env := str(PondLandscape.selected_preset().get("id", ""))
	var key := "%s|%s|%s|%s" % [env, size, PondLandscape.expanded, zone]
	var cache := _shore_cache if zone == "shore" else _water_cache
	if cache.has(key):
		return cache[key]
	var probe := SHORE_PROBE if zone == "shore" else WATER_PROBE
	var want_water := zone == "water"
	var points := PackedVector2Array()
	var margin := 30.0
	var y := margin
	while y < size.y - margin:
		var x := margin
		while x < size.x - margin:
			var p := Vector2(x, y)
			if PondLandscape.is_water(p, size) == want_water and _near_boundary(p, size, probe, want_water):
				points.append(p)
			x += CANDIDATE_STEP
		y += CANDIDATE_STEP
	cache[key] = points
	return points


func _near_boundary(p: Vector2, size: Vector2, probe: float, want_water: bool) -> bool:
	for ray in 8:
		var direction := Vector2.from_angle(float(ray) * TAU / 8.0)
		for step in [probe]:
			if PondLandscape.is_water(p + direction * step, size) == want_water:
				return true
	return false


## 确定性取位：种子序起点 + 质数游进，避让已占点；抖动后复检边界归属。
static func _spots(candidates: PackedVector2Array, seed_base: String, count: int, size: Vector2, want_water: bool) -> Array:
	var result: Array = []
	if candidates.is_empty() or count <= 0:
		return result
	var cursor := absi(hash("deco-spot:" + seed_base)) % candidates.size()
	var guard := 0
	while result.size() < count and guard < candidates.size():
		guard += 1
		var raw := candidates[cursor % candidates.size()]
		var too_close := false
		for chosen in result:
			if (chosen.raw as Vector2).distance_to(raw) < SPOT_GAP:
				too_close = true
				break
		cursor += SPOT_STRIDE
		if too_close:
			continue
		var rng := RandomNumberGenerator.new()
		rng.seed = hash("deco-jitter:%s:%d" % [seed_base, result.size()])
		var p: Vector2 = raw + Vector2(rng.randf_range(-JITTER, JITTER), rng.randf_range(-JITTER, JITTER))
		if PondLandscape.is_water(p, size) != want_water:
			p = raw  # 抖出归属边界就退回原点，岸件不上水、水件不上岸
		result.append({"raw": raw, "position": p, "seed": hash("deco-draw:%s:%d" % [seed_base, result.size()])})
	return result


## 岸上件朝水方向（栈桥朝向用）：八向短程探水。
static func _toward_water(point: Vector2, size: Vector2) -> Vector2:
	for ray in 12:
		var direction := Vector2.from_angle(float(ray) * TAU / 12.0)
		for step in range(8, 72, 8):
			if PondLandscape.is_water(point + direction * step, size):
				return direction
	return Vector2.DOWN


# ------------------------------------------------------------ 绘制

func _draw() -> void:
	if not _paint_only: return
	paint_count += 1
	if not _part.is_empty():
		draw_set_transform(Vector2.ZERO,0,Vector2.ONE*ITEM_SCALE)
		_paint_motion_part()
		return
	for item in _items:
		if str(item.id)=="reed_bundle" and has_node("TopDownReed"): continue
		var rng := RandomNumberGenerator.new()
		rng.seed = int(item.seed)
		var assembly := DecorationAssemblies.profile(str(item.id),int(item.get("variant",0)))
		var radius := float(WATER_RADIUS.get(str(item.id), 22.0)) * ITEM_SCALE
		var floating: bool = zone == "water" and FLOATING_IDS.has(str(item.id))
		if zone == "water" and not floating:
			for ring in 4:
				var extent := 1.0-float(ring)*0.14
				_ellipse(item.position+Vector2(0,radius*0.20),Vector2(radius*0.72,radius*0.25)*extent,Color(SHADOW,0.025+ring*0.009))
		# 绘制函数以局部原点作画；此处统一位移到摆放点并放大
		var item_scale := float(ITEM_SCALES.get(str(item.id),ITEM_SCALE))
		draw_set_transform(item.position, 0.0, Vector2.ONE * item_scale)
		match str(item.id):
			"lantern_stone": _paint_lantern_stone(rng)
			"bamboo_fence": _paint_bamboo_fence(rng,assembly)
			"rockery": _paint_rockery(rng,assembly)
			"wooden_wharf": _paint_wooden_wharf(item, rng)
			"water_grass": _paint_water_grass(rng)
			"reed_bundle": pass # independently materialed stems/plumes are children
			"driftwood": _paint_driftwood(rng)
			"pebble_beach": _paint_pebble_beach(rng)
			"moss_ball": _paint_moss_ball()
			"spring_stone": _paint_spring_stone(rng)
			"water_fern": _paint_water_fern(rng)
			"lotus": _paint_lotus(rng,assembly)
			"hornwort": _paint_hornwort(rng)
			# 未知 id 禁 crash：跳过（05 §6.6 降级纪律）
			_:
				pass
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		if zone == "water" and not floating:
			_ellipse(item.position + Vector2(0, -radius * 0.2), Vector2(radius, radius * 0.45), Color(WATER_TINT, 0.025))


func _poly(points: PackedVector2Array, color: Color) -> void:
	draw_colored_polygon(points, color)


## 椭圆用多边形拼（不抢 draw_set_transform，保持外层物品变换生效）。
func _ellipse(center: Vector2, radius: Vector2, color: Color) -> void:
	var points := PackedVector2Array()
	for i in 20:
		var a := TAU * float(i) / 20.0
		points.append(center + Vector2(cos(a) * radius.x, sin(a) * radius.y))
	draw_colored_polygon(points, color)


static func _pt(angle: float, local: Vector2) -> Vector2:
	return local.rotated(angle)


static func _at(angle: float, local: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in local:
		out.append((p as Vector2).rotated(angle))
	return out


# —— 岸上 4 件 ——

func _paint_lantern_stone(rng: RandomNumberGenerator) -> void:
	var s := rng.randf_range(0.9, 1.12)
	var top := Vector2(0, -32.0 * s)
	# 发光感：三层暖光垫底，再画石体
	for glow in [[46.0, 0.05], [30.0, 0.08], [18.0, 0.12]]:
		draw_circle(top, glow[0] * s, Color(LANTERN_GLOW, glow[1]))
	_poly(_at(0.0, [Vector2(-16 * s, 0), Vector2(16 * s, 0), Vector2(13 * s, 7 * s), Vector2(-13 * s, 7 * s)]), STONE_DARK)
	_poly(_at(0.0, [Vector2(-5 * s, 0), Vector2(5 * s, 0), Vector2(5 * s, -20 * s), Vector2(-5 * s, -20 * s)]), STONE_MID)
	_poly(_at(0.0, [Vector2(-10 * s, -20 * s), Vector2(10 * s, -20 * s), Vector2(8 * s, -25 * s), Vector2(-8 * s, -25 * s)]), STONE_MID)
	_poly(_at(0.0, [Vector2(-9 * s, -25 * s), Vector2(9 * s, -25 * s), Vector2(9 * s, -40 * s), Vector2(-9 * s, -40 * s)]), STONE_LIGHT)
	_poly(_at(0.0,[Vector2(5*s,-25*s),Vector2(9*s,-25*s),Vector2(9*s,-40*s),Vector2(5*s,-40*s)]),STONE_MID)
	draw_circle(top, 4.5 * s, LANTERN_WINDOW)
	_poly(_at(0.0, [Vector2(-13 * s, -40 * s), Vector2(13 * s, -40 * s), Vector2(6 * s, -48 * s), Vector2(-6 * s, -48 * s)]), STONE_DARK)
	draw_circle(Vector2(0, -49 * s), 2.5 * s, STONE_DARK)
	_ellipse(Vector2(0, 7 * s), Vector2(15 * s, 3 * s), Color(SHADOW, 0.22))


func _paint_bamboo_fence(rng: RandomNumberGenerator, assembly: Dictionary) -> void:
	var angle := rng.randf_range(-0.3, 0.3)
	var span: float = assembly.span
	var posts: int = assembly.posts
	var shoots: int = assembly.shoots
	# Sparse leafy cut culms retain the fence silhouette; brush-shaped leaves
	# echo the shoreline bamboo reference without turning the item into a tree.
	for shoot in shoots:
		var base := Vector2(lerpf(-span*0.40,span*0.40,float(shoot)/maxf(shoots-1,1)),0)
		var tip := base+Vector2(rng.randf_range(-8,8),-rng.randf_range(35,49))
		var culm := _curve_points(base,base.lerp(tip,0.5)+Vector2(3,0),tip)
		draw_polyline(_rotate_points(culm,angle),BAMBOO_DARK.darkened(0.22),1.2,true)
		for node in [4,7]:
			var p := culm[node]
			var side := -1.0 if (shoot+node)%2==0 else 1.0
			var twig := p+Vector2(side*rng.randf_range(8,13),-4)
			draw_line(_pt(angle,p),_pt(angle,twig),BAMBOO_DARK,0.65,true)
			for leaf in 4:
				var origin := p.lerp(twig,float(leaf+1)/4.0)
				var end := origin+Vector2(side*rng.randf_range(5,10),-7 if leaf%2==0 else 5)
				_blade(_pt(angle,origin),_pt(angle,end),0.75,Color(BAMBOO_DARK.darkened(0.22),0.85),side*0.8)
	for i in posts:
		var x := -span*0.5+float(i)*span/float(posts-1)
		var top := -float(assembly.height)-rng.randf_range(-3.0,6.0)
		var lean := rng.randf_range(-1.8,1.8)
		_bamboo_culm(Vector2(x,6),Vector2(x+lean,top),angle)
	for rail_y in [-8.0, -18.0]:
		var intervals := [Vector2(-span*0.5-4,span*0.5+4)]
		if bool(assembly.gap): intervals = [Vector2(-span*0.5-4,-5),Vector2(5,span*0.5+4)]
		for interval in intervals:
			var rail := _curve_points(Vector2(interval.x,rail_y),Vector2((interval.x+interval.y)*0.5,rail_y+float(assembly.rail_curve)),Vector2(interval.y,rail_y))
			draw_polyline(_rotate_points(rail,angle),BAMBOO_DARK,3.5,true)
	for i in posts:
		var x := -span*0.5+float(i)*span/float(posts-1)
		for rail_y in [-8.0,-18.0]:
			draw_line(_pt(angle,Vector2(x-2.5,rail_y-2)),_pt(angle,Vector2(x+2.5,rail_y+2)),WOOD_DARK,1.0,true)


func _bamboo_culm(base: Vector2, top: Vector2, angle: float) -> void:
	_poly(_at(angle,[base+Vector2(-2.2,0),base+Vector2(2.2,0),top+Vector2(1.8,0),top+Vector2(-1.8,0)]),BAMBOO_MAIN)
	draw_line(_pt(angle,base+Vector2(1.5,-1)),_pt(angle,top+Vector2(1.2,0)),Color(BAMBOO_DARK,0.65),0.9,true)
	draw_line(_pt(angle,base+Vector2(-1.1,-2)),_pt(angle,top+Vector2(-1.1,1)),Color(BAMBOO_MAIN.lightened(0.2),0.7),0.7,true)
	_ellipse(_pt(angle,top),Vector2(2,0.8),BAMBOO_DARK)
	for node in 3:
		var p := base.lerp(top,float(node+1)/4.0)
		draw_line(_pt(angle,p+Vector2(-2.3,0)),_pt(angle,p+Vector2(2.3,0.3)),BAMBOO_DARK,0.9,true)


func _paint_rockery(rng: RandomNumberGenerator, assembly: Dictionary) -> void:
	_ellipse(Vector2(0,8),Vector2(31,5),Color(SHADOW,0.12))
	var palette := [STONE_MID,STONE_LIGHT.darkened(0.08),STONE_DARK.lightened(0.08)]
	for part in assembly.rocks:
		var center: Vector2 = part[0]+Vector2(rng.randf_range(-1.5,1.5),rng.randf_range(-1,1))
		var radius: Vector2 = part[1]*rng.randf_range(0.93,1.07)
		_ink_rock(center,radius,palette[int(part[2])],rng)
	for i in 22:
		var p := Vector2(rng.randf_range(-28,27),rng.randf_range(3,9))
		draw_circle(p,rng.randf_range(0.45,1.2),Color(MOSS,0.5))


func _ink_rock(center: Vector2, radius: Vector2, color: Color, rng: RandomNumberGenerator) -> void:
	var edge := PackedVector2Array()
	for i in 28:
		var a := TAU*float(i)/28.0
		var r := rng.randf_range(0.88,1.07)
		edge.append(center+Vector2(cos(a)*radius.x,sin(a)*radius.y)*r)
	_poly(edge,color)
	for wash in 7:
		var p := center+Vector2(rng.randf_range(-0.45,0.45)*radius.x,rng.randf_range(-0.45,0.45)*radius.y)
		_ellipse(p,Vector2(radius.x*rng.randf_range(0.13,0.30),radius.y*rng.randf_range(0.15,0.30)),Color(color.darkened(0.20) if wash%2==0 else color.lightened(0.20),0.16))
	var highlight := PackedVector2Array()
	for i in range(13,26): highlight.append(edge[i])
	draw_polyline(highlight,Color(STONE_LIGHT,0.65),1.1,true)
	# Broken interior strokes read as ink washes instead of hard flat facets.
	for i in 18:
		var p := center+Vector2(rng.randf_range(-0.65,0.65)*radius.x,rng.randf_range(-0.65,0.65)*radius.y)
		var end := p+Vector2(rng.randf_range(1,4),rng.randf_range(1,3))
		draw_line(p,end,Color(STONE_DARK,0.16),rng.randf_range(0.5,1.4),true)
	var crease := _curve_points(center+Vector2(radius.x*0.25,-radius.y*0.65),center+Vector2(-2,0),center+Vector2(radius.x*0.35,radius.y*0.75))
	draw_polyline(crease,Color(STONE_DARK,0.45),0.75,true)


func _paint_wooden_wharf(item: Dictionary, rng: RandomNumberGenerator) -> void:
	var angle: float = float(item.get("toward_angle", 0.0)) + rng.randf_range(-0.08, 0.08)
	var planks := [WOOD_MID, WOOD_LIGHT, WOOD_MID, WOOD_DARK, WOOD_MID, WOOD_LIGHT]
	for i in planks.size():
		var d := -6.0 + i * 11.0
		_poly(_at(angle, [Vector2(-17, d), Vector2(17, d), Vector2(17, d + 8), Vector2(-17, d + 8)]), planks[i])
		draw_line(_pt(angle,Vector2(-16,d+7.5)),_pt(angle,Vector2(17,d+7.5)),WOOD_DARK,1.1,true)
		for grain in 2:
			var y := d+2.0+grain*2.6
			draw_polyline(_at(angle,[Vector2(-13,y),Vector2(-3,y+rng.randf_range(-0.4,0.4)),Vector2(13,y)]),Color(WOOD_DARK,0.38),0.55,true)
		for x in [-12.0,12.0]: draw_circle(_pt(angle,Vector2(x,d+4)),0.7,WOOD_DARK)
	for post_d in [-8.0, 60.0]:
		for post_x in [-13.0, 13.0]:
			draw_line(_pt(angle, Vector2(post_x, post_d)), _pt(angle, Vector2(post_x, post_d + 14)), WOOD_DARK, 5.0)


# —— 水中 9 件（半透明 + 水纱暗示水下）——

func _paint_water_grass(rng: RandomNumberGenerator) -> void:
	for i in 13:
		var base := Vector2(rng.randf_range(-9,9),rng.randf_range(2,5))
		var tip := base+Vector2(rng.randf_range(-21,21),-rng.randf_range(15,34))
		var color := GRASS_GREEN.lerp(GRASS_LIGHT,rng.randf_range(0,0.8))
		_blade(base,tip,rng.randf_range(0.6,1.25),Color(color,0.60+float(i)/40.0),rng.randf_range(-5,5))


func _blade(root: Vector2, tip: Vector2, width: float, color: Color, curve: float = 0.0) -> void:
	var normal := (tip-root).normalized().orthogonal()
	var left := PackedVector2Array()
	var right := PackedVector2Array()
	var vein := PackedVector2Array()
	for i in 9:
		var t := float(i)/8.0
		var center := root.lerp(tip,t)+normal*sin(t*PI)*curve
		var half := width*(sin(t*PI)*0.9+0.12*(1.0-t))
		left.append(center+normal*half)
		right.append(center-normal*half)
		vein.append(center)
	for i in range(right.size()-1,-1,-1): left.append(right[i])
	_poly(KoiShape.clean_closed(left),color)
	draw_polyline(vein,Color(color.lightened(0.12),color.a*0.7),0.45,true)


func _curve_points(start: Vector2, control: Vector2, end: Vector2) -> PackedVector2Array:
	var points := PackedVector2Array()
	for i in 13:
		var t := float(i)/12.0
		points.append(start.lerp(control,t).lerp(control.lerp(end,t),t))
	return points


func _rotate_points(points: PackedVector2Array, angle: float) -> PackedVector2Array:
	var result := PackedVector2Array()
	for point in points: result.append(point.rotated(angle))
	return result


func _build_reed_parts(item: Dictionary) -> void:
	var assembly := DecorationAssemblies.profile("reed_bundle",int(item.get("variant",0)))
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("reed-pose:"+str(item.seed))
	var ink := Color(0.25,0.31,0.25)
	var straw := Color(0.67,0.62,0.43)
	# Different heights, crossing culms and drooping tips, with lighter rear stems.
	var total: int = assembly.stems
	var height: Vector2 = assembly.height
	for i in total:
		var root := Vector2(lerpf(-float(assembly.spread)*0.6,float(assembly.spread)*0.6,float(i)/maxf(total-1,1))+rng.randf_range(-2,2),rng.randf_range(3,6))
		var head := Vector2(root.x+float(assembly.lean)+rng.randf_range(-float(assembly.spread)*0.5,float(assembly.spread)*0.5),-rng.randf_range(height.x,height.y))
		var pigment := ink.lerp(GRASS_GREEN,0.25)
		var alpha := 0.55+float(i)/float(total)*0.35
		var control := root.lerp(head,0.5)+Vector2(rng.randf_range(-8,8),-4)
		var params := _stem_parameters(root,head,hash("reed-stem:%s:%d"%[item.seed,i]))
		_make_motion_part({"kind":"stem","index":i,"root":root,"head":head,"control":control,"color":Color(pigment,alpha),"width":0.8+float(i)*0.06,"seed":hash("reed-leaves:%s:%d"%[item.seed,i])},params)
		if i<int(assembly.plumes):
			var side := -1.0 if head.x<0 else 1.0
			var plume_size: Vector2 = assembly.plume_size
			var length := rng.randf_range(plume_size.x,plume_size.y)
			var plume_params := params.duplicate(true)
			var rhythm := RandomNumberGenerator.new()
			rhythm.seed = hash("reed-plume-rhythm:%s:%d"%[item.seed,i])
			plume_params.merge({"motion_mode":2.0,"plume_axis":Vector2(side*length*0.76,-length*0.60)*ITEM_SCALE,"plume_phase":rhythm.randf_range(0,TAU),"plume_softness":rhythm.randf_range(0.32,0.85),"plume_frequency":rhythm.randf_range(0.90,1.48)},true)
			_make_motion_part({"kind":"plume","index":i,"head":head,"side":side,"length":length,"alpha":alpha,"ink":ink,"straw":straw,"seed":hash("reed-plume-detail:%s:%d"%[item.seed,i])},plume_params)
	# Unheaded leaves prevent the tidy bouquet / repeated feather silhouette.
	for i in int(assembly.leaves):
		var base := Vector2(rng.randf_range(-13,13),4)
		var tip := base+Vector2(float(assembly.lean)*0.5+rng.randf_range(-18,18),-rng.randf_range(height.x*0.5,height.y*0.7))
		_make_motion_part({"kind":"leaf","root":base,"head":tip,"curve":rng.randf_range(-5,5),"color":Color(ink,0.65)},_stem_parameters(base,tip,hash("reed-ground-leaf:%s:%d"%[item.seed,i])))


func _stem_parameters(root: Vector2, tip: Vector2, seed_value: int) -> Dictionary:
	var rhythm := RandomNumberGenerator.new()
	rhythm.seed = seed_value
	return {"motion_mode":1.0,"stem_root":root*ITEM_SCALE,"stem_tip":tip*ITEM_SCALE,"stem_phase":rhythm.randf_range(0,TAU),"stem_softness":rhythm.randf_range(0.65,1.30),"stem_frequency":rhythm.randf_range(0.59,0.97)}


func _make_motion_part(data: Dictionary, params: Dictionary) -> void:
	var part := DecorationLayer.new()
	part._paint_only = true
	part.zone = zone
	part._part = data
	part.set_process(false)
	var mat := (material as ShaderMaterial).duplicate() as ShaderMaterial
	for key in params: mat.set_shader_parameter(key,params[key])
	part.material = mat
	add_child(part)
	_motion_parts.append(part)


func _paint_motion_part() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(_part.get("seed",0))
	match str(_part.kind):
		"stem":
			var stem := _curve_points(_part.root,_part.control,_part.head)
			var color: Color = _part.color
			draw_polyline(stem,color,float(_part.width),true)
			for j in [5,8]:
				var side := -1.0 if (int(_part.index)+j)%2==0 else 1.0
				var p := stem[j]
				_blade(p,p+Vector2(side*rng.randf_range(10,21),rng.randf_range(-12,2)),rng.randf_range(0.65,1.0),Color(color.lightened(0.08),color.a),side*rng.randf_range(2,5))
		"plume":
			_reed_plume(_part.head,float(_part.side),float(_part.length),float(_part.alpha),_part.ink,_part.straw,rng)
		"leaf":
			_blade(_part.root,_part.head,0.65,_part.color,float(_part.curve))


func _reed_plume(head: Vector2, side: float, length: float, alpha: float, ink: Color, straw: Color, rng: RandomNumberGenerator) -> void:
	var end := head+Vector2(side*length*0.76,-length*0.60)
	var axis := _curve_points(head,head+Vector2(side*length*0.10,-length*0.80),end)
	draw_polyline(axis,Color(ink,alpha),0.65,true)
	for j in range(1,12):
		var t := float(j)/12.0
		var base := axis[j]
		var tangent := (axis[j+1]-axis[j-1]).normalized()
		var normal := tangent.orthogonal()
		for flank in [-1.0,1.0]:
			var span := sin(t*PI)*rng.randf_range(5,8)*length/27.0
			var branch_end: Vector2 = base+tangent*rng.randf_range(2,5)+normal*float(flank)*span+Vector2(0,1.2)
			var branch := _curve_points(base,base.lerp(branch_end,0.5)+Vector2(0,-1),branch_end)
			draw_polyline(branch,Color(ink.lerp(straw,0.35),alpha*0.7),0.45,true)
			for seed in range(3,12):
				var p := branch[seed]
				var filament: Vector2 = p+tangent*rng.randf_range(2.5,5.0)+normal*float(flank)*rng.randf_range(1.5,3.8)+Vector2(0,2.0)
				var strand := _curve_points(p,p.lerp(filament,0.5)+Vector2(0,-0.5),filament)
				draw_polyline(strand,Color(ink.lerp(straw,0.55),alpha*0.65),rng.randf_range(0.25,0.4),true)
				draw_line(strand[6],filament,Color(straw.lightened(0.12),alpha*0.85),0.3,true)


func _paint_driftwood(rng: RandomNumberGenerator) -> void:
	var angle := rng.randf_range(-0.4, 0.4)
	_poly(_at(angle, [Vector2(-30, 4), Vector2(-20, -7), Vector2(0, -10), Vector2(18, -3), Vector2(30, 5), Vector2(12, 9), Vector2(-14, 9)]), Color(WOOD_DARK, 0.85))
	draw_line(_pt(angle, Vector2(-6, -8)), _pt(angle, Vector2(-16, -24)), Color(WOOD_DARK, 0.85), 4.0)
	draw_polyline(_at(angle, [Vector2(-20, -7), Vector2(0, -10), Vector2(18, -3)]), Color(WOOD_LIGHT, 0.5), 1.5)
	for i in 3:
		var y := -3.0+float(i)*3.0
		draw_polyline(_at(angle,[Vector2(-19,y+1),Vector2(-5,y-1),Vector2(8,y),Vector2(20,y+2)]),Color(WOOD_LIGHT,0.30),0.6,true)


func _paint_pebble_beach(rng: RandomNumberGenerator) -> void:
	var palette := [STONE_LIGHT, STONE_MID, PEBBLE_SAND, PEBBLE_TAN]
	for i in 9:
		var p := Vector2(rng.randf_range(-26, 26), rng.randf_range(-8, 8))
		var r := rng.randf_range(3.5, 7.0)
		_ellipse(p, Vector2(r, r * 0.7), Color(palette[i % palette.size()], 0.75))
		_ellipse(p+Vector2(-r*0.25,-r*0.20),Vector2(r*0.65,r*0.32),Color((palette[i%palette.size()] as Color).lightened(0.13),0.45))
		draw_arc(p,r*0.75,0.25,2.7,8,Color(STONE_DARK,0.35),0.65,true)


func _paint_moss_ball() -> void:
	_ellipse(Vector2.ZERO, Vector2(12, 9), Color(MOSS, 0.9))
	draw_arc(Vector2(-4, -3), 4.0, 0.4, 2.6, 10, Color(GRASS_LIGHT, 0.6), 2.0)
	draw_arc(Vector2(4, 2), 3.0, 2.4, 4.6, 8, Color(GRASS_LIGHT, 0.5), 2.0)
	draw_circle(Vector2(-4, -3), 1.6, Color(GRASS_LIGHT, 0.8))
	for i in 13:
		var a := float(i)*2.4
		var r := 2.0+float(i%4)*2.4
		draw_circle(Vector2(cos(a)*r,sin(a)*r*0.65),0.55,Color(GRASS_LIGHT,0.5))


## 天然泉眼石：不规则圆石（青灰带苔点）+ 涟漪环 + 自然上涌气泡串
func _paint_spring_stone(rng: RandomNumberGenerator) -> void:
	# 涟漪环先画（垫在石下；对齐旧增氧石的可见度，适度增强）
	draw_arc(Vector2(0, -2), 17.0, 0.0, TAU, 24, Color(BUBBLE, 0.30), 2.0)
	draw_arc(Vector2(0, -2), 23.0, 0.0, TAU, 28, Color(BUBBLE, 0.20), 1.6)
	draw_arc(Vector2(0, -2), 29.0, 0.0, TAU, 32, Color(BUBBLE, 0.12), 1.3)
	# 不规则圆石轮廓：九点半径起伏
	var angle := rng.randf_range(0.0, TAU)
	var outline := PackedVector2Array()
	for i in 9:
		var a := angle + TAU * float(i) / 9.0
		var r := 11.0 + rng.randf_range(-2.8, 2.8)
		outline.append(Vector2(cos(a) * r, sin(a) * r * 0.72))
	_poly(outline, Color(STONE_MID, 0.9))
	_ellipse(Vector2(-3, -3), Vector2(5.5, 3.5), Color(STONE_LIGHT, 0.5))
	# 苔点
	_ellipse(Vector2(4, 2), Vector2(3.4, 1.8), Color(MOSS, 0.6))
	_ellipse(Vector2(-5, 3), Vector2(2.4, 1.4), Color(MOSS, 0.5))
	# 泉水上涌气泡串
	for i in 5:
		var rise := 8.0 + i * 7.0
		draw_circle(Vector2(rng.randf_range(-4, 4), -rise), 1.6 + i * 0.6, Color(BUBBLE, 0.62))


## 水蕨丛：多片羽叶从根部散开，深绿→翠绿渐变（对齐水草丛画法，叶形更纤细分层）
func _paint_water_fern(rng: RandomNumberGenerator) -> void:
	for frond in 6:
		var spread := rng.randf_range(-1.15, 1.15)          # 相对竖直的张角
		var length := rng.randf_range(26.0, 38.0)
		var direction := Vector2(sin(spread), -cos(spread)) # 散开方向
		var side := direction.orthogonal()
		# 羽叶中肋：微弯
		var rib := PackedVector2Array()
		for seg in 9:
			var t := float(seg) / 8.0
			rib.append(direction * length * t + side * sin(t * 2.2) * 3.0 + Vector2(0, 3))
		draw_polyline(rib, Color(GRASS_GREEN, 0.92), 1.0,true)
		# 羽状细叶：越往梢越短，颜色往翠绿走
		for seg in range(2, 9):
			var t := float(seg) / 8.0
			var base: Vector2 = rib[seg]
			var leaf := 6.5 - 3.5 * t
			var leaf_color := GRASS_GREEN.lerp(GRASS_LIGHT, t)
			_blade(base,base+side*leaf+direction*2.1,0.85,Color(leaf_color,0.9),0.5)
			_blade(base,base-side*leaf*0.85+direction*2.1,0.8,Color(leaf_color,0.9),-0.5)


## 浮水睡莲：大小叶、开放花与花苞按组配方拼接，全部保持俯视。
func _paint_lotus(rng: RandomNumberGenerator, assembly: Dictionary) -> void:
	var palette := [Color(0.24,0.42,0.29),Color(0.40,0.52,0.30),Color(0.34,0.48,0.30)]
	for part in assembly.pads:
		var center: Vector2 = part[0]+Vector2(rng.randf_range(-1.5,1.5),rng.randf_range(-1,1))
		var radius: float = float(part[1])*rng.randf_range(0.94,1.06)
		_ellipse(center+Vector2(0,3),Vector2(radius,radius*0.7),Color(SHADOW,0.09))
		_pad(center,radius,rng.randf_range(0,TAU),palette[int(part[2])],rng)
	for part in assembly.flowers:
		var bloom: Vector2 = part[0]+Vector2(rng.randf_range(-1,1),rng.randf_range(-1,1))
		if bool(part[2]):
			_lotus_bud(bloom,float(part[1]),rng.randf_range(-0.5,0.5))
		else:
			_lotus_flower(bloom,float(part[1]),rng.randf_range(0,TAU))


func _lotus_bud(bloom: Vector2, size: float, angle: float) -> void:
	var direction := Vector2.UP.rotated(angle)
	_petal(bloom-direction*3*size,bloom+direction*7*size,2.5*size,Color(0.74,0.37,0.47))
	for side in [-1.0,1.0]:
		_blade(bloom-direction*3*size,bloom+direction*3*size+direction.orthogonal()*float(side)*2*size,1.0*size,Color(0.27,0.40,0.25),float(side)*0.4)


func _lotus_flower(bloom: Vector2, size: float, angle: float) -> void:
	# Layered, rounded pointed petals viewed from above: no side-view stalk.
	_ellipse(bloom+Vector2(0,2)*size,Vector2(10,6)*size,Color(SHADOW,0.12))
	for tier in 3:
		var count := 9-tier
		var length := (10.5-float(tier)*2.7)*size
		for petal in count:
			var a := TAU*float(petal)/float(count)+float(tier)*0.39+angle
			var tip := bloom+Vector2(cos(a),sin(a)*0.88)*length
			var color := Color(0.78,0.39,0.51).lerp(Color(0.97,0.82,0.81),float(tier)*0.30+0.24)
			_petal(bloom,tip,(2.6-float(tier)*0.55)*size,color)
	_ellipse(bloom,Vector2(2.3,1.8)*size,Color(0.89,0.71,0.34))
	for stamen in 9:
		var a := TAU*float(stamen)/9.0
		draw_circle(bloom+Vector2(cos(a)*1.8,sin(a)*1.3)*size,0.33*size,Color(1.0,0.91,0.58))


func _petal(base: Vector2, tip: Vector2, width: float, color: Color) -> void:
	var normal := (tip-base).normalized().orthogonal()
	var left := _curve_points(base,base.lerp(tip,0.46)+normal*width*1.7,tip)
	var right := _curve_points(tip,base.lerp(tip,0.46)-normal*width*1.7,base)
	left.append_array(right)
	_poly(KoiShape.clean_closed(left),color)
	draw_polyline(_curve_points(base,base.lerp(tip,0.55)+normal*0.3,tip),Color(color.lightened(0.22),0.65),0.5,true)
	draw_polyline(right,Color(color.darkened(0.23),0.60),0.4,true)


## 狐尾藻：数根茎秆更高更细长，节点轮生羽状细叶扇形散开，暗绿偏墨
func _paint_hornwort(rng: RandomNumberGenerator) -> void:
	for stem in 6:
		var x := rng.randf_range(-9.0, 9.0)
		var top := -rng.randf_range(42.0, 58.0)
		var lean := rng.randf_range(-6.0, 6.0)
		var rib := PackedVector2Array()
		for seg in 10:
			var t := float(seg)/9.0
			rib.append(Vector2(x+lean*t+sin(t*PI)*1.2,lerpf(4.0,top,t)))
		draw_polyline(rib,Color(HORNWORT.lightened(0.12),0.94),1.0,true)
		var steps := 9
		for seg in range(1, steps + 1):
			var t := float(seg) / float(steps)
			var base := rib[seg]
			var spread := 7.5 - 3.5 * t   # 梢部轮叶收敛
			for branch in [-1.0,-0.5,0.0,0.5,1.0]:
				var direction := Vector2(branch*spread,-3.5+absf(branch)*4.0)
				_blade(base,base+direction,0.38,Color(HORNWORT.lerp(GRASS_LIGHT,t*0.6),0.9))


## 荷叶：盾形（留 1/8 周缺口）+ 放射叶脉
func _pad(center: Vector2, radius: float, notch: float, color: Color, rng: RandomNumberGenerator) -> void:
	var points := PackedVector2Array([center+Vector2.from_angle(notch)*radius*0.12])
	for i in 49:
		var a := notch+0.12+(TAU-0.24)*float(i)/48.0
		var r := radius*(1.0+sin(a*11.0)*0.025+cos(a*19.0)*0.012)
		points.append(center+Vector2(cos(a)*r,sin(a)*r*0.90))
	_poly(points,Color(color,0.97))
	for sector in 24:
		var start := sector*2+1
		var end := start+2
		var wash := color.lightened(0.10) if sector%3==0 else color.darkened(0.12)
		_poly(PackedVector2Array([center,points[start],points[start+1],points[end]]),Color(wash,0.30))
		var radial := points[start+1]-center
		var rib := _curve_points(center,center+radial*0.53+radial.orthogonal()*0.03,center+radial*0.94)
		draw_polyline(rib,Color(color.darkened(0.40),0.5),0.45,true)
		for node in [5,8]:
			var base := rib[node]
			for side in [-1.0,1.0]:
				var tip: Vector2 = base+radial.normalized()*radius*0.12+radial.normalized().orthogonal()*float(side)*radius*0.065
				draw_line(base,tip,Color(color.darkened(0.35),0.32),0.3,true)
	draw_polyline(points,Color(color.darkened(0.35),0.55),0.6,true)
	# Short pale rim segments and dry pigment dots keep the leaf hand drawn.
	for i in range(4,47,7):
		draw_polyline(PackedVector2Array([points[i],points[i+1],points[i+2]]),Color(color.lightened(0.23),0.55),0.5,true)
	for i in 30:
		var a := rng.randf_range(0,TAU)
		var p := center+Vector2(cos(a),sin(a)*0.9)*rng.randf_range(0.15,0.90)*radius
		draw_circle(p,rng.randf_range(0.15,0.4),Color(color.lightened(0.25),0.22))
