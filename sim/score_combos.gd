## 跨座组合分清单 —— data/score_combos.json 的唯一查询入口（02 §7）。
##
## 组合永远在配置里，引擎只做查表聚合，代码零分支。
class_name ScoreCombos
extends RefCounted

const PATH := "res://data/score_combos.json"

static var _combos: Array = []
static var _loaded := false


static func _ensure() -> void:
	if _loaded:
		return
	_loaded = true
	_combos = SimJson.read_array_in(PATH, "combos")


static func is_from_file() -> bool:
	_ensure()
	return not _combos.is_empty()


static func all() -> Array:
	_ensure()
	return _combos


## 该表现型是否命中组合（全部座位都对上才算）。
static func matches(combo: Dictionary, expressed: Dictionary) -> bool:
	var loci: Dictionary = combo.get("loci", {})
	for locus in loci:
		if str(expressed.get(str(locus), "")) != str(loci[locus]):
			return false
	return not loci.is_empty()
