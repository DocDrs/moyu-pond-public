## 基因座清单 —— data/loci.json 的加载者与唯一查询入口（02 §3）。
##
## 座是清单不是枚举（00 契约修正案）：加座 = 加一条 JSON + 走迁移三步，
## 引擎（Phenotype / 繁殖）不认识任何具体座名。
class_name LociCodex
extends RefCounted

const PATH := "res://data/loci.json"

static var _loci: Dictionary = {}       # 座 id -> 条目
static var _alleles: Dictionary = {}    # 座 id -> { 等位基因 id -> 条目 }
static var _loaded := false


static func _ensure() -> void:
	if _loaded:
		return
	_loaded = true
	for locus in SimJson.read_array_in(PATH, "loci"):
		if not (locus is Dictionary and locus.has("id")):
			continue
		var lid := str(locus["id"])
		_loci[lid] = locus
		var by_id: Dictionary = {}
		for allele in locus.get("alleles", []):
			if allele is Dictionary and allele.has("id"):
				by_id[str(allele["id"])] = allele
		_alleles[lid] = by_id


static func is_from_file() -> bool:
	_ensure()
	return not _loci.is_empty()


static func locus_ids() -> Array:
	_ensure()
	return _loci.keys()


static func count() -> int:
	_ensure()
	return _loci.size()


static func has_locus(id: String) -> bool:
	_ensure()
	return _loci.has(id)


static func get_locus(id: String) -> Dictionary:
	_ensure()
	return _loci.get(id, {})


static func has_allele(locus: String, allele: String) -> bool:
	_ensure()
	return _alleles.get(locus, {}).has(allele)


static func wild_type(locus: String) -> String:
	return str(get_locus(locus).get("wild_type", ""))


static func allele_title(locus: String, allele: String) -> String:
	_ensure()
	return str(_alleles.get(locus, {}).get(allele, {}).get("title", allele))


static func dominance(locus: String, allele: String) -> int:
	var a: Dictionary = _alleles.get(locus, {}).get(allele, {})
	return int(a.get("dominance", 0))


static func rarity_weight(locus: String, allele: String) -> float:
	var a: Dictionary = _alleles.get(locus, {}).get(allele, {})
	return float(a.get("rarity_weight", 0.0))


static func score_weight(locus: String) -> float:
	return float(get_locus(locus).get("score_weight", 0.0))


static func mutation_rate(locus: String) -> float:
	return float(get_locus(locus).get("mutation_rate", 0.0))


static func mutation_domain(locus: String) -> String:
	return str(get_locus(locus).get("mutation_domain", ""))


## 全部已声明的变异域值（03 的 mutation_bias 外键值域）。
static func all_domains() -> Array:
	_ensure()
	var domains := {}
	for lid in _loci:
		var d := mutation_domain(str(lid))
		if not d.is_empty():
			domains[d] = true
	return domains.keys()


## 显性表达：数值大者显性（02 §5）。返回表达出来的等位基因 id。
## 座内 dominance 唯一由自检保证；未知等位基因返回空串（调用方视为无效）。
static func expressed(locus: String, pair: Array) -> String:
	_ensure()
	if pair.size() != 2:
		return ""
	var a := str(pair[0])
	var b := str(pair[1])
	if not has_allele(locus, a) or not has_allele(locus, b):
		return ""
	return a if dominance(locus, a) >= dominance(locus, b) else b


## 等位基因渲染提示（02：render 是 view 消费的自由字段区）。
## 座或等位基因不存在时返回空 Dictionary。
static func render_of(locus: String, allele: String) -> Dictionary:
	_ensure()
	var a: Dictionary = _alleles.get(locus, {}).get(allele, {})
	var rd = a.get("render", {})
	return rd if rd is Dictionary else {}
