## 物品总表 —— data/items.json 的唯一查询入口（06 归属）。
##
## 杂物（04 池条目）与产物（01 products）引用的 item id 都在这里落账。
class_name ItemsCodex
extends RefCounted

const PATH := "res://data/items.json"

static var _defs: Dictionary = {}
static var _loaded := false


static func _ensure() -> void:
	if _loaded:
		return
	_loaded = true
	for entry in SimJson.read_array_in(PATH, "items"):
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
