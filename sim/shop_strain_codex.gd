## 商店基础亲本清单：商品只是确定基因的来源，不是个体/后代上的永久花色标签。
class_name ShopStrainCodex
extends RefCounted

const PATH := "res://data/shop_strains.json"
static var _defs: Dictionary = {}
static var _defaults: Dictionary = {}
static var _errors: Array[String] = []
static var _loaded := false

static func _ensure() -> void:
	if _loaded: return
	_loaded = true
	var report := SimJson.catalog_report(PATH,"strains")
	_errors.append_array(report.errors)
	for entry in report.entries:
		var id := str(entry.id)
		var sid := str(entry.get("species_id",""))
		var sp := SpeciesCodex.get_def(sid)
		if sp.is_empty() or str(sp.get("unlock",{}).get("type",""))!="shop":
			_errors.append("Shop strain has no shop species: "+id)
			continue
		if str(entry.get("title","")).strip_edges().is_empty():
			_errors.append("Shop strain has no title: "+id)
			continue
		var overrides: Variant=entry.get("genotype")
		if not overrides is Dictionary:
			_errors.append("Shop strain needs genotype object: "+id)
			continue
		var genes := _complete_genotype(sid,overrides)
		if genes.is_empty():
			_errors.append("Shop strain has invalid genotype: "+id)
			continue
		var normalized: Dictionary=entry.duplicate(true)
		normalized.genotype=genes
		_defs[id]=normalized
		if bool(entry.get("default",false)):
			if _defaults.has(sid): _errors.append("Duplicate default shop strain: "+sid)
			_defaults[sid]=id
	for sid in SpeciesCodex.ids():
		if str(SpeciesCodex.get_def(sid).get("unlock",{}).get("type",""))=="shop" and not _defaults.has(sid):
			_errors.append("Missing default shop strain: "+str(sid))
	if not _errors.is_empty():
		_defs.clear()
		_defaults.clear()

## Invalid pairs and loci are rejected instead of silently buying a different fish.
static func _complete_genotype(species_id: String, overrides: Dictionary) -> Dictionary:
	var template: Array=SpeciesCodex.get_def(species_id).get("gene_template",[])
	var genes: Dictionary={}
	for lid in overrides:
		if not template.has(lid): return {}
	for lid in template:
		var wild := LociCodex.wild_type(str(lid))
		var pair: Variant=overrides.get(lid,[wild,wild])
		if not pair is Array or pair.size()!=2: return {}
		for allele in pair:
			if not allele is String or not LociCodex.has_allele(str(lid),allele): return {}
		genes[str(lid)]=pair.duplicate()
	return genes

static func errors() -> Array[String]:
	_ensure()
	return _errors.duplicate()

static func is_from_file() -> bool:
	_ensure()
	return not _defs.is_empty() and _errors.is_empty()

static func ids() -> Array:
	_ensure()
	return _defs.keys()

static func get_def(id: String) -> Dictionary:
	_ensure()
	return _defs.get(id,{}).duplicate(true)

static func for_species(species_id: String) -> Array:
	_ensure()
	var out: Array=[]
	for id in _defs:
		if str(_defs[id].species_id)==species_id: out.append(_defs[id].duplicate(true))
	return out

static func default_id(species_id: String) -> String:
	_ensure()
	return str(_defaults.get(species_id,""))

static func genotype(id: String) -> Dictionary:
	return get_def(id).get("genotype",{}).duplicate(true)

## Catalog previews allocate neither a gameplay UID nor any random values.
static func preview_individual(id: String) -> Individual:
	var definition := get_def(id)
	if definition.is_empty(): return null
	var fish := Individual.new()
	fish.uid="catalog:"+id
	fish.species_id=str(definition.species_id)
	fish.genotype=definition.genotype.duplicate(true)
	return fish

static func genotype_label(id: String) -> String:
	var parts := PackedStringArray()
	var genes := genotype(id)
	for lid in genes:
		var pair: Array=genes[lid]
		var a := LociCodex.allele_title(str(lid),str(pair[0]))
		var b := LociCodex.allele_title(str(lid),str(pair[1]))
		parts.append(str(LociCodex.get_locus(str(lid)).get("title",lid))+"："+a+" / "+b)
	return "；".join(parts)

static func create_founder(id: String) -> Individual:
	var definition := get_def(id)
	if definition.is_empty(): return null
	var fish := Individual.new_wild(str(definition.species_id))
	fish.genotype=definition.genotype.duplicate(true)
	return fish
