## 绘制顺序与视觉深度分开：越靠水面 depth 越大。
class_name PondLayers
extends RefCounted
const BED := -20
const BOTTOM_LIFE := 0
const FISH_MIN := 10
const FISH_MAX := 100
const SURFACE := 120
const FLOATING := 140
const SHORE := 200
const AIR := 220

static func fish_z(depth: float) -> int:
	return FISH_MIN + int(clampf(depth, 0.0, 1.0) * (FISH_MAX - FISH_MIN))
