class_name KoiShape
extends RefCounted

## 原文件出处记录（尚未核清覆盖范围）：
## 锦鲤形体库（移植自「摸鱼 (Touch Fish)」MIT 协议 koishape.js）：
## 14 点体宽轮廓（Catmull-Rom）+ 头部圆弧封口 + 平滑闭合 + 鳍路径参数。
## 坐标约定：bw ∈ [0,1] 沿脊柱从头到尾；koiWidth 返回该处的**半宽**（相对 maxHalf）。
## 仅下方体宽函数已在本候选独立替换；其余封口、闭合与鳍路径保持原样。

const FRONT := 0.045
const EYE := {"bw": 0.085, "lat": 0.62, "hi": 0.34, "hiOff": -0.28}
const PECTORAL := {"bw": 0.26, "lat": 0.78, "spread": 0.72, "flapFreq": 1.7, "flapAmp": 0.1}
const TAIL := {"anglePhase": 0.26, "rayCount": 3, "raySpread": 0.34}


static func smooth01(t: float) -> float:
	t = clampf(t, 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


## 体宽轮廓插值（Catmull-Rom，同 JS 实现）。
## Independent silhouette: a rounded front, a broad shoulder, an elliptical
## posterior taper, and a nonzero peduncle to which the existing fin attaches.
## Two cosine transitions have zero slope at their join; no sampled profile.
static func koi_width(bw: float) -> float:
	return _anatomical_width(clampf(bw,0.0,1.0),0.27,0.68,0.16)


static func _anatomical_width(u: float, shoulder_at: float, jaw: float, stem: float) -> float:
	if u <= shoulder_at:
		var expansion := (1.0-cos(PI*u/shoulder_at))*0.5
		return lerpf(jaw,1.0,expansion)
	var travel := (u-shoulder_at)/(1.0-shoulder_at)
	var narrowing := (1.0+cos(PI*travel))*0.5
	# Square root of a regularized width-squared taper: strength remains at
	# the trunk, while the approach to the stem is smooth, not a sharp join.
	return sqrt(lerpf(stem*stem,1.0,narrowing))


static func shape_width(bw: float, shape: Dictionary, natural_koi: bool = false) -> float:
	var u := clampf(bw,0.0,1.0)
	var jaw := clampf(float(shape.get("headW",1.0)),.30,2.50)
	var stem := clampf(float(shape.get("tailW",1.0)),.25,3.00)
	var neutral := koi_width(u) if natural_koi else _anatomical_width(u,.30,.64,.19)
	var jaw_blend := 1.0-smoothstep(.02,.37,u)
	var stem_blend := smoothstep(.64,1.0,u)
	return neutral * lerpf(1.,jaw,jaw_blend) * lerpf(1.,stem,stem_blend)


static func smooth_closed_points(pts: Array, seg_per_curve: int = 5) -> PackedVector2Array:
	var n := pts.size()
	if n < 3:
		return PackedVector2Array()
	var out := PackedVector2Array()
	var prev_pt: Vector2 = pts[n - 1]
	var start: Vector2 = (prev_pt + pts[0]) * 0.5
	out.append(start)
	for i in n:
		var c: Vector2 = pts[i]
		var q: Vector2 = pts[(i + 1) % n]
		var end := (c + q) * 0.5
		for s in range(1, seg_per_curve + 1):
			var t := float(s) / float(seg_per_curve)
			# 二次贝塞尔 S→E（控制点 c）：E 必须取中点，取 q 会冲过头产生自交
			out.append(start.lerp(c, t).lerp(c.lerp(end, t), t))
		start = end
	return out


## 清洗闭合多边形：去连续重复点 + 去首尾重复点（Godot 耳切三角化遇重复点会失败）。
static func clean_closed(pts: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for v in pts:
		if out.size() == 0 or out[out.size() - 1].distance_squared_to(v) > 0.0001:
			out.append(v)
	if out.size() > 1 and out[0].distance_squared_to(out[out.size() - 1]) <= 0.0001:
		out.remove_at(out.size() - 1)
	return out


## 三点二次贝塞尔离散为折线。
static func quad_points(p0: Vector2, ctrl: Vector2, p1: Vector2, seg: int = 8) -> PackedVector2Array:
	var out := PackedVector2Array()
	for s in range(seg + 1):
		var t := float(s) / float(seg)
		out.append(p0.lerp(ctrl, t).lerp(ctrl.lerp(p1, t), t))
	return out


## 燕尾路径控制点（局部坐标：+x 朝尾后，返回 [上片点列, 下片点列] 供双尾分片）。
static func tail_fin_points(tl: float, ped_w: float, seg: int = 8, roundness: float = 0.0) -> PackedVector2Array:
	if roundness>0.0:
		var fork := tail_fin_points(tl,ped_w,seg)
		var rounded := PackedVector2Array()
		for p in fork:
			# Fill the central fork into a rounded fan, keeping the same root.
			var center := maxf(0.0,1.0-pow(absf(p.y)/maxf(tl*0.54,0.001),2.0))
			var influence := smooth01(p.x/maxf(tl*0.5,0.001))
			rounded.append(Vector2(lerpf(p.x,tl*(0.88+0.12*center),clampf(roundness,0.0,1.0)*influence),p.y))
		return rounded
	var p0 := Vector2(0, -ped_w)
	var pts := PackedVector2Array()
	pts.append_array(quad_points(p0, Vector2(tl * 0.34, -tl * 0.34 - ped_w * 0.35), Vector2(tl * 0.88, -tl * 0.54), seg))
	pts.append_array(quad_points(Vector2(tl * 0.88, -tl * 0.54), Vector2(tl * 1.02, -tl * 0.48), Vector2(tl * 0.72, -tl * 0.08), seg))
	pts.append_array(quad_points(Vector2(tl * 0.72, -tl * 0.08), Vector2(tl * 0.63, 0.0), Vector2(tl * 0.72, tl * 0.08), seg))
	pts.append_array(quad_points(Vector2(tl * 0.72, tl * 0.08), Vector2(tl * 1.02, tl * 0.48), Vector2(tl * 0.88, tl * 0.54), seg))
	pts.append_array(quad_points(Vector2(tl * 0.88, tl * 0.54), Vector2(tl * 0.34, tl * 0.34 + ped_w * 0.35), Vector2(0, ped_w), seg))
	return pts


## 胸鳍路径点列（局部坐标：原点在鳍根，-y 为外侧张开方向）。
static func pectoral_fin_points(fl: float, seg: int = 7) -> PackedVector2Array:
	var pts := PackedVector2Array()
	pts.append(Vector2.ZERO)
	pts.append_array(quad_points(Vector2.ZERO, Vector2(fl * 0.55, -fl * 0.32), Vector2(fl, -fl * 0.06), seg))
	pts.append_array(quad_points(Vector2(fl, -fl * 0.06), Vector2(fl * 0.55, fl * 0.36), Vector2.ZERO, seg))
	return pts


static func tail_fin_len(max_half: float, shape: Dictionary) -> float:
	return max_half * 1.58 * float(shape.get("tailFin", 1.0))


static func pectoral_fin_len(max_half: float, shape: Dictionary) -> float:
	return max_half * 1.25 * float(shape.get("fin", 1.0))


static func eye_radius(max_half: float, shape: Dictionary) -> float:
	return maxf(0.75, max_half * 0.105 * float(shape.get("eye", 1.0)))


## 颜色工具（对应 math.js 的 vary/shade/hexRgba/mix）。
static func vary_hex(base: Color, amount: float) -> Color:
	var c := base
	if amount >= 0.0:
		c = c.lerp(Color.WHITE, minf(amount, 1.0))
	else:
		c = c.lerp(Color.BLACK, minf(-amount, 1.0))
	return c


static func shade_hex(base: Color, amount: float) -> Color:
	return vary_hex(base, amount)


static func mix_hex(a: Color, b: Color, t: float) -> Color:
	return a.lerp(b, clampf(t, 0.0, 1.0))
