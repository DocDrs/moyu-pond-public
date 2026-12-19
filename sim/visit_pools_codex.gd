## 到访池清单 —— data/visit_pools.json 的唯一查询入口（05 §5.5）。
##
## 结构与野钓池同构；引用单向：塘类型 → 到访池 → 物种，物种不感知到访。
class_name VisitPoolCodex
extends RefCounted

const PATH := "res://data/visit_pools.json"

static var _defs: Dictionary = {}
static var _loaded := false


static func _ensure() -> void:
	if _loaded:
		return
	_loaded = true
	for entry in SimJson.read_array_in(PATH, "pools"):
		if entry is Dictionary and entry.has("id"):
			_defs[str(entry["id"])] = entry


static func is_from_file() -> bool:
	_ensure()
	return not _defs.is_empty()


static func ids() -> Array:
	_ensure()
	return _defs.keys()


static func get_def(id: String) -> Dictionary:
	_ensure()
	return _defs.get(id, {})


static func has(id: String) -> bool:
	_ensure()
	return _defs.has(id)


## 按权重 roll 一条池条目（weight 是相对量，非概率，docs/17 §2 同语义）。
## 池不存在 / 空池 / 全零权重返回空字典，消费方自行判空。
static func roll_entry(id: String) -> Dictionary:
	var pool: Array = get_def(id).get("pool", [])
	var total := 0.0
	for entry in pool:
		total += maxf(0.0, float(entry.get("weight", 0.0)))
	if pool.is_empty() or total <= 0.0:
		return {}
	var roll := randf() * total
	for entry in pool:
		roll -= maxf(0.0, float(entry.get("weight", 0.0)))
		if roll <= 0.0:
			return entry
	return pool[pool.size() - 1]
