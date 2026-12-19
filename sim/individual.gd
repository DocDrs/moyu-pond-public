## 个体 —— 塘里一条具体的鱼（01 §2），纯数据 + 纯逻辑，无 Node 依赖。
##
## 存档字段（02 §3.2 + 01 §7）：物种、基因型、成长进度、亲代 id。
## 表现型、评分、稀有度全部运行时推导，不进存档。
class_name Individual
extends RefCounted

const GROWTH_MAX := 1.0

static var _counter := 0

var uid: String = ""
var species_id: String = ""
var genotype: Dictionary = {}   # locus -> [allele, allele]
var growth := 0.0               # 归一成长进度 0→1（01 §7），单调不减
var parents: Array = []         # 恰好 0 或 2 个 id（02 §9，不存谱系树）
var breed_cooldown_hours := 0.0
var chroma_supply := 0.0
var fertility_supply := 0.0
var mutation_supply: Dictionary = {}
var wild_acclimation_hours := 0.0  # 适应期（04 §9）：>0 禁售，随时间递减；跨塘转移不重置


static func _next_uid() -> String:
	_counter += 1
	return "fish_%06d" % _counter


## 野生型个体：全座野生型纯合（04 钓获 / 05 到访 / 商店苗的缺省形态）。
## gene_weights（契约冻结，docs/17 §2）：{locus: {allele: weight}}，只覆盖声明的座；
##   每条染色体独立按相对权重抽样（杂合可能出现），未声明的座保持野生型纯合。
## size_range：归一成长进度初始区间 [lo, hi]，均匀 roll（01 §7 / 04 §3）。
static func new_wild(p_species: String, gene_weights: Dictionary = {}, size_range: Array = []) -> Individual:
	var ind := Individual.new()
	ind.uid = _next_uid()
	ind.species_id = p_species
	var sp := SpeciesCodex.get_def(p_species)
	for locus in sp.get("gene_template", []):
		var lid := str(locus)
		var table: Variant = gene_weights.get(lid, null)
		if typeof(table) == TYPE_DICTIONARY and not (table as Dictionary).is_empty():
			ind.genotype[lid] = [
				_weighted_allele(table as Dictionary),
				_weighted_allele(table as Dictionary),
			]
		else:
			var wild := LociCodex.wild_type(lid)
			ind.genotype[lid] = [wild, wild]
	if size_range.size() == 2:
		var lo: float = clampf(float(size_range[0]), 0.0, GROWTH_MAX)
		var hi: float = clampf(float(size_range[1]), 0.0, GROWTH_MAX)
		ind.growth = randf_range(minf(lo, hi), maxf(lo, hi))
	return ind


## 相对权重抽样（weight 为相对量，非概率；全 0/负权重回退等概率）。
static func _weighted_allele(table: Dictionary) -> String:
	var total := 0.0
	for a in table:
		total += maxf(0.0, float(table[a]))
	if total <= 0.0:
		return str(table.keys()[randi() % table.size()])
	var roll := randf() * total
	for a in table:
		roll -= maxf(0.0, float(table[a]))
		if roll <= 0.0:
			return str(a)
	return str(table.keys()[table.size() - 1])


static func from_dict(d: Dictionary) -> Individual:
	var ind := Individual.new()
	ind.uid = str(d.get("uid", ""))
	if ind.uid.is_empty():
		ind.uid = _next_uid()
	elif ind.uid.begins_with("fish_") and ind.uid.trim_prefix("fish_").is_valid_int():
		# A loaded fish may have a much higher id than the number in the pond.
		# New purchases must never reuse its id (and therefore its rendered skin).
		_counter = maxi(_counter, int(ind.uid.trim_prefix("fish_")))
	ind.species_id = str(d.get("species_id", ""))
	ind.growth = clampf(float(d.get("growth", 0.0)), 0.0, GROWTH_MAX)
	ind.breed_cooldown_hours = maxf(0.0, float(d.get("breed_cooldown_hours", 0.0)))
	ind.wild_acclimation_hours = maxf(0.0, float(d.get("wild_acclimation_hours", 0.0)))
	ind.chroma_supply = clampf(float(d.get("chroma_supply", 0.0)), 0.0, 1.0)
	ind.fertility_supply = clampf(float(d.get("fertility_supply", 0.0)), 0.0, 1.0)
	if d.get("mutation_supply", {}) is Dictionary:
		ind.mutation_supply = d.get("mutation_supply", {}).duplicate(true)
	var g: Variant = d.get("genotype", {})
	if typeof(g) == TYPE_DICTIONARY:
		for locus in g:
			var pair: Variant = g[locus]
			if typeof(pair) == TYPE_ARRAY and pair.size() == 2:
				ind.genotype[str(locus)] = [str(pair[0]), str(pair[1])]
	var p: Variant = d.get("parents", [])
	if typeof(p) == TYPE_ARRAY:
		ind.parents = p.duplicate()
	# 加座时只补所属物种声明的缺座，不改已有等位基因。
	for locus in SpeciesCodex.get_def(ind.species_id).get("gene_template", []):
		if not ind.genotype.has(str(locus)):
			var wild := LociCodex.wild_type(str(locus))
			ind.genotype[str(locus)] = [wild, wild]
	return ind


func to_dict() -> Dictionary:
	return {
		"breed_cooldown_hours": breed_cooldown_hours,
		"wild_acclimation_hours": wild_acclimation_hours,
		"chroma_supply": chroma_supply,
		"fertility_supply": fertility_supply,
		"mutation_supply": mutation_supply.duplicate(true),
		"uid": uid,
		"species_id": species_id,
		"genotype": genotype.duplicate(true),
		"growth": growth,
		"parents": parents.duplicate(),
	}


func is_valid() -> bool:
	if not SpeciesCodex.has(species_id):
		return false
	var sp := SpeciesCodex.get_def(species_id)
	# 基因串 key 集合 == 所属物种 gene_template（02 §13 断言 2）
	var template: Array = sp.get("gene_template", [])
	if genotype.size() != template.size():
		return false
	for locus in template:
		if not genotype.has(str(locus)):
			return false
		var pair: Array = genotype[str(locus)]
		if pair.size() != 2: return false
		for allele in pair:
			if not LociCodex.has_allele(str(locus), str(allele)): return false
	return true


func receive_nutrition(food: Dictionary, amount: float) -> void:
	var nutrition: Dictionary = food.get("nutrition", {})
	chroma_supply = clampf(chroma_supply + amount * float(nutrition.get("chroma", 0.0)), 0.0, 1.0)
	fertility_supply = clampf(fertility_supply + amount * float(nutrition.get("fertility", 0.0)), 0.0, 1.0)
	for domain in food.get("mutation_bias", []):
		mutation_supply[str(domain)] = clampf(float(mutation_supply.get(str(domain), 0.0)) + amount, 0.0, 1.0)


func advance_breeding(hours: float) -> void:
	breed_cooldown_hours = maxf(0.0, breed_cooldown_hours - hours)
	var half_life := maxf(0.01, Economy.val("breeding", "nutrition_half_life_hours", 24.0))
	var retention := pow(0.5, hours / half_life)
	chroma_supply *= retention
	fertility_supply *= retention
	for domain in mutation_supply: mutation_supply[domain] *= retention


## 显性表达（02 §5）。
func express(locus: String) -> String:
	return LociCodex.expressed(locus, genotype.get(locus, []))


## 品相评分（02 §7，不含发育系数）。
func score() -> float:
	return Phenotype.score(genotype)


## 成长阶段（01 §7，阈值是物种级配置）。
func stage() -> String:
	var th: Dictionary = SpeciesCodex.get_def(species_id).get("growth", {}).get("stage_thresholds", {})
	if growth >= float(th.get("adult", 1.0)):
		return "adult"
	if growth >= float(th.get("juvenile", 1.0)):
		return "juvenile"
	return "fry"


## 成长推进：单调不减、封顶 1.0（01 §7 拍板）。
## rate_mult 由塘层给（喂养系数 × 水质 debuff 等乘法链）。
func advance_growth(hours: float, rate_mult: float) -> void:
	if hours <= 0.0:
		return
	var base := float(SpeciesCodex.get_def(species_id).get("growth", {}).get("base_rate_per_hour", 0.0))
	growth = minf(GROWTH_MAX, growth + base * maxf(0.0, rate_mult) * hours)
