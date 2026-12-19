## 钓鱼氛围预设 —— view/fishing/ambience.json 的唯一查询入口（04 §2.1）。
##
## 钓点条目以 ambience 外键引用预设 id；未声明/畸形 → 回退 baseline；
## 单键缺失由场景内默认值兜底，降级不 crash（同 05 §6.6 纪律）。
## 加氛围 = 纯 JSON 追加，本类零改动。
class_name FishingAmbience
extends RefCounted

const PATH := "res://view/fishing/ambience.json"
const BASELINE := "baseline"

static var _defs: Dictionary = {}
static var _loaded := false


static func _ensure() -> void:
	if _loaded:
		return
	_loaded = true
	for preset in SimJson.read_array_in(PATH, "presets"):
		if preset is Dictionary and preset.has("id"):
			_defs[str(preset["id"])] = preset


## 取氛围预设：id 未声明 / 预设缺失 → baseline；连 baseline 都缺失 → 空字典（场景全默认兜底）。
static func get_def(id: String) -> Dictionary:
	_ensure()
	var key := id if _defs.has(id) else BASELINE
	var d: Variant = _defs.get(key, {})
	return d if typeof(d) == TYPE_DICTIONARY else {}
