## 野钓点清单 —— data/fishing_spots.json 的唯一查询入口（04 §3）。
##
## 出率与初始基因权重都住这里；物种条目不知道野钓的存在。
class_name FishingSpotsCodex
extends RefCounted

const PATH := "res://data/fishing_spots.json"

static var _defs: Dictionary = {}
static var _loaded := false


static func _ensure() -> void:
	if _loaded:
		return
	_loaded = true
	for entry in SimJson.read_array_in(PATH, "spots"):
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


## 某钓点杂物权重占池总权重之比（基础权重口径；修饰后的口径由运行时兜底）。
static func junk_ratio(spot_id: String) -> float:
	var total := 0.0
	var junk := 0.0
	for entry in get_def(spot_id).get("pool", []):
		var w := float(entry.get("weight", 0.0))
		total += w
		if bool(entry.get("junk", false)):
			junk += w
	return junk / total if total > 0.0 else 0.0
