## 饵料清单与适口匹配 —— data/foods.json 的唯一查询入口（03 §3/§4）。
##
## 匹配是「标签对标签」：物种声明食性、饵料声明 diet_tags，交集在代码算。
## 禁止饵料×鱼对照表——两张清单互相独立增长。
class_name FoodsCodex
extends RefCounted

const PATH := "res://data/foods.json"

static var _defs: Dictionary = {}
static var _loaded := false


static func _ensure() -> void:
	if _loaded:
		return
	_loaded = true
	for entry in SimJson.read_array_in(PATH, "foods"):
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


## 适口系数（形状【待标定】，结构要求：空交集恒为 0，交集越大越高）。
## 骨架期：交集数 / 物种食性数，封顶 1。
static func palatability(species_def: Dictionary, food_def: Dictionary) -> float:
	var diets: Array = species_def.get("diets", [])
	var tags: Array = food_def.get("diet_tags", [])
	var hit := 0
	for d in diets:
		if tags.has(str(d)):
			hit += 1
	if hit == 0 or diets.is_empty():
		return 0.0
	return minf(1.0, float(hit) / float(diets.size()))
