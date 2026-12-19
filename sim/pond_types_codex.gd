## 塘类型清单 —— data/pond_types.json 的唯一查询入口（05 §3）。
##
## 类型是配置、实例是玩家资产（Pond）；layers 声明在此正式落地（01 §4 占位兑现）。
class_name PondTypeCodex
extends RefCounted

const PATH := "res://data/pond_types.json"

static var _defs: Dictionary = {}
static var _loaded := false


static func _ensure() -> void:
	if _loaded:
		return
	_loaded = true
	for entry in SimJson.read_array_in(PATH, "pond_types"):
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


## Authored generation contract belongs to pond type, shared by purchase/view.
static func generation(type_id: String) -> Dictionary:
	return get_def(type_id).get("generation",{})

static func generation_valid(type_id: String) -> bool:
	var rule := generation(type_id)
	if int(rule.get("version",0))<1 or not str(rule.get("shape","")) in ["open_channel","marsh","basin","display"]: return false
	var bank: Dictionary=rule.get("bank",{})
	var sides: Array=bank.get("sides",[])
	var seen: Array=[]
	for side in sides:
		if not int(side) in [0,1,2,3] or seen.has(int(side)): return false
		seen.append(int(side))
	var clusters: Array=bank.get("clusters",[])
	if clusters.size()!=2 or int(clusters[0])<0 or int(clusters[1])<int(clusters[0]) or int(clusters[1])>sides.size(): return false
	for field in ["base_depth","cluster_depth"]:
		if not is_finite(float(bank.get(field,-1))) or float(bank.get(field,-1))<0: return false
	var rough: Array=bank.get("roughness",[])
	if rough.size()!=3: return false
	for value in rough:
		if not is_finite(float(value)) or float(value)<0: return false
	for field in ["margin_density","bed_density"]:
		var value := float(rule.get("bed",{}).get(field,-1))
		if not is_finite(value) or value<0 or value>1: return false
	var minimum := float(rule.get("water",{}).get("minimum_connected_fraction",0))
	if minimum<=0 or minimum>1 or float(bank.get("dry_scale",0))<=0 or float(bank.get("dry_scale",0))>1: return false
	if rule.shape=="open_channel":
		var channel: Dictionary=rule.get("channel",{})
		if seen!=[2,3] or float(channel.get("slope",0))<=.5 or float(channel.get("minimum_half_corridor",0))<.10: return false
		var band: Array=rule.get("water",{}).get("shallow_band",[])
		if band.size()!=2 or float(band[0])<=float(band[1]): return false
	return true
