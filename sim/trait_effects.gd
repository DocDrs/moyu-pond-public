## 功能标签全局效果表 —— data/trait_effects.json 的唯一查询入口（01 §5）。
##
## 物种只挂标签，效果数值全局唯一一处；同标签异值 = N×M 变体，禁止。
class_name TraitEffects
extends RefCounted

const PATH := "res://data/trait_effects.json"

static var _defs: Dictionary = {}
static var _loaded := false


static func _ensure() -> void:
	if _loaded:
		return
	_loaded = true
	_defs = SimJson.read_map_in(PATH,"traits")


static func is_from_file() -> bool:
	_ensure()
	return not _defs.is_empty()


static func has(tag: String) -> bool:
	_ensure()
	return _defs.has(tag)


static func get_def(tag: String) -> Dictionary:
	_ensure()
	return _defs.get(tag, {})


static func requires_layer(tag: String) -> String:
	return str(get_def(tag).get("requires_layer", ""))


static func effect_value(tag: String, key: String, fallback: float = 0.0) -> float:
	var effects: Variant = get_def(tag).get("effects", {})
	if typeof(effects) != TYPE_DICTIONARY:
		return fallback
	return float(effects.get(key, fallback))
