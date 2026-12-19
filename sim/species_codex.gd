## 物种清单 —— data/species.json 的加载者与唯一查询入口（01 §3）。
##
## 物种条目禁写绝对概率、饵料 id、效果数值（01 §11）；
## 这里只读 JSON、建索引、提供查询，不做任何数值判断。
class_name SpeciesCodex
extends RefCounted

const PATH := "res://data/species.json"

static var _defs: Dictionary = {}
static var _loaded := false


static func _ensure() -> void:
	if _loaded:
		return
	_loaded = true
	for entry in SimJson.read_array_in(PATH, "species"):
		if entry is Dictionary and entry.has("id"):
			_defs[str(entry["id"])] = entry


static func is_from_file() -> bool:
	_ensure()
	return not _defs.is_empty()


static func ids() -> Array:
	_ensure()
	return _defs.keys()


static func count() -> int:
	_ensure()
	return _defs.size()


static func get_def(id: String) -> Dictionary:
	_ensure()
	return _defs.get(id, {})


static func has(id: String) -> bool:
	_ensure()
	return _defs.has(id)
