## 后院塘位清单 —— data/pond_slots.json 的唯一查询入口（05 §4.5）。
##
## 塘位 = 后院的坑位：只有"被占/空闲"状态，无位置语义；任意坑放任意塘类型。
## 坑位顺序 = 数组顺序（迁移按此顺序补齐解锁）。
class_name PondSlotCodex
extends RefCounted

const PATH := "res://data/pond_slots.json"

static var _defs: Dictionary = {}
static var _loaded := false


static func _ensure() -> void:
	if _loaded:
		return
	_loaded = true
	for entry in SimJson.read_array_in(PATH, "pond_slots"):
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


## 初始开放坑位（unlock.type == start），新档/旧档迁移的缺省解锁集。
static func start_ids() -> Array:
	var out: Array = []
	for id in ids():
		if str(get_def(str(id)).get("unlock", {}).get("type", "")) == "start":
			out.append(str(id))
	return out
