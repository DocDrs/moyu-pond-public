## 全局数值唯一住处的读取器 —— data/economy.json（06 归属）。
##
## 代码里不写可调数字，只从这里读；这里也没有数字，只有转发。
class_name Economy
extends RefCounted

const PATH := "res://data/economy.json"

static var _cfg: Dictionary = {}
static var _loaded := false


static func _ensure() -> void:
	if _loaded:
		return
	_loaded = true
	_cfg = SimJson.read_object(PATH)


static func is_from_file() -> bool:
	_ensure()
	return not _cfg.is_empty()


## 二级取值：val("price", "seed_ratio", 0.5)
static func val(section: String, key: String, fallback: float) -> float:
	_ensure()
	var s: Variant = _cfg.get(section, {})
	if typeof(s) != TYPE_DICTIONARY:
		return fallback
	return float(s.get(key, fallback))


static func num(key: String, fallback: float) -> float:
	_ensure()
	return float(_cfg.get(key, fallback))


static func section(key: String) -> Dictionary:
	_ensure()
	var value: Variant = _cfg.get(key, {})
	return value.duplicate(true) if value is Dictionary else {}


static func _finite_number(value: Variant) -> bool:
	return (typeof(value)==TYPE_INT or typeof(value)==TYPE_FLOAT) and is_finite(float(value))


## 价格字段不能静默使用默认值；无效配置的交易必须保持资产原状。
static func price_errors() -> Array[String]:
	var errors: Array[String]=[]
	var price := section("price")
	for key in ["seed_ratio","size_factor_lo","size_factor_hi","maturity_gate"]:
		if not _finite_number(price.get(key)) or float(price.get(key,-1))<0:
			errors.append("price."+key+" must be a finite nonnegative number")
	if errors.is_empty():
		if float(price.size_factor_hi)<float(price.size_factor_lo): errors.append("price size factors are reversed")
		if float(price.maturity_gate)>1: errors.append("price.maturity_gate must not exceed one")
	if price.has("combo_bonus_weight") and (not _finite_number(price.combo_bonus_weight) or float(price.combo_bonus_weight)<0 or float(price.combo_bonus_weight)>1):
		errors.append("price.combo_bonus_weight must be between zero and one")
	if price.has("score_curve_k"): errors.append("price.score_curve_k duplicates the configured curve")
	errors.append_array(score_curve_errors(price.get("score_curve")))
	return errors


static func score_curve_errors(curve: Variant) -> Array[String]:
	var errors: Array[String]=[]
	if not curve is Dictionary: return ["price.score_curve must be an object"]
	match curve.get("kind",""):
		"power":
			for key in ["baseline_score","baseline_multiplier","scale","exponent"]:
				if not _finite_number(curve.get(key)) or float(curve.get(key,-1))<0:
					errors.append("price.score_curve."+key+" must be a finite nonnegative number")
			if errors.is_empty() and float(curve.exponent)<=0: errors.append("price.score_curve.exponent must be positive")
		"piecewise":
			var points: Variant=curve.get("points")
			if not points is Array: return ["price.score_curve.points must be an array"]
			if points.size()<2: return ["price.score_curve needs at least two points"]
			var previous_score := -INF
			var previous_value := -INF
			for point in points:
				if not point is Array or point.size()!=2: return ["price.score_curve point must contain score and multiplier"]
				if not _finite_number(point[0]) or not _finite_number(point[1]): return ["price.score_curve points must be finite numbers"]
				if float(point[0])<0 or float(point[0])<=previous_score or float(point[1])<0 or float(point[1])<previous_value:
					return ["price.score_curve points must increase in score and never decrease in multiplier"]
				previous_score=float(point[0])
				previous_value=float(point[1])
		_: errors.append("price.score_curve has unknown kind")
	return errors


static func score_curve_value(score: float, curve: Variant) -> float:
	if not is_finite(score) or not score_curve_errors(curve).is_empty(): return NAN
	var result := NAN
	if curve.kind=="power":
		result=float(curve.baseline_multiplier)+float(curve.scale)*pow(maxf(0,score-float(curve.baseline_score)),float(curve.exponent))
	else:
		var points: Array=curve.points
		result=float(points[-1][1])
		if score<=float(points[0][0]): return float(points[0][1])
		for i in range(1,points.size()):
			if score<=float(points[i][0]):
				var a: Array=points[i-1]
				var b: Array=points[i]
				result=lerpf(float(a[1]),float(b[1]),(score-float(a[0]))/(float(b[0])-float(a[0])))
				break
	return result if is_finite(result) else NAN


static func score_multiplier(score: float) -> float:
	if not price_errors().is_empty(): return NAN
	return score_curve_value(score,section("price").score_curve)


## 装饰 buff 标记的效果数值（05 §5：数值住消费方效果表）。
static func buff_value(tag: String, key: String, fallback: float) -> float:
	_ensure()
	var s: Variant = _cfg.get("buff_effects", {})
	if typeof(s) != TYPE_DICTIONARY:
		return fallback
	var t: Variant = s.get(tag, {})
	if typeof(t) != TYPE_DICTIONARY:
		return fallback
	return float(t.get(key, fallback))
