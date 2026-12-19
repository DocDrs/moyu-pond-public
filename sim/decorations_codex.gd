## 装饰清单 —— data/decorations.json 的唯一查询入口（05 §5）。
##
## 装饰条目零数值：buff_tags 只写标记 id，效果数值住消费方效果表
## （骨架期统一住 economy.json 的 buff_effects 节，06 归属）。
class_name DecorationCodex
extends RefCounted

const PATH := "res://data/decorations.json"

static var _defs: Dictionary = {}
static var _loaded := false


static func _ensure() -> void:
	if _loaded:
		return
	_loaded = true
	for entry in SimJson.read_array_in(PATH, "decorations"):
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


static func zone(id: String) -> String:
	return str(get_def(id).get("zone", ""))


static func buff_tags(id: String) -> Array:
	return get_def(id).get("buff_tags", [])
