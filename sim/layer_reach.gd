## 落饵可达矩阵 —— data/layer_reach.json 的唯一查询入口（03 §4）。
##
## 矩阵是配置不是代码推导；语义：个体所在层能吃到落在哪些层的饵。
## 禁层顺序索引（01 铁律）——这里只做键查找。
class_name LayerReach
extends RefCounted

const PATH := "res://data/layer_reach.json"

static var _reach: Dictionary = {}
static var _loaded := false


static func _ensure() -> void:
	if _loaded:
		return
	_loaded = true
	var parsed := SimJson.read_object(PATH)
	var r: Variant = parsed.get("reach", {})
	if typeof(r) == TYPE_DICTIONARY:
		_reach = r


static func is_from_file() -> bool:
	_ensure()
	return not _reach.is_empty()


static func can_reach(from_layer: String, sink_layer: String) -> bool:
	_ensure()
	var targets: Variant = _reach.get(from_layer, [])
	return typeof(targets) == TYPE_ARRAY and targets.has(sink_layer)
