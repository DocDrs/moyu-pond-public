## Read-only descriptions derived from the production eligibility/growth/preview.
class_name BreedingGuidance
extends RefCounted

static func candidate_note(ind: Individual, other: Individual) -> String:
	if other==null: return ""
	if ind.uid==other.uid: return "同一个体"
	if ind.species_id!=other.species_id: return "不同物种"
	if bool(SpeciesCodex.get_def(ind.species_id).get("sterile",false)): return "收藏种禁繁殖"
	if ind.stage()!="adult": return "待成年"
	if other.stage()!="adult": return "另一亲鱼待成年"
	if not ind.is_valid() or not other.is_valid(): return "基因无效"
	if maxf(ind.breed_cooldown_hours,other.breed_cooldown_hours)>0: return "亲鱼休息中"
	return "可配对"

static func maturity(ind: Individual) -> float:
	var threshold := float(SpeciesCodex.get_def(ind.species_id).get("growth",{}).get("stage_thresholds",{}).get("adult",1.0))
	return 1.0 if threshold<=0.0 else clampf(ind.growth/threshold,0.0,1.0)

static func growth_tooltip(ind: Individual) -> String:
	var threshold := float(SpeciesCodex.get_def(ind.species_id).get("growth",{}).get("stage_thresholds",{}).get("adult",1.0))
	return "成年进度到100%%即成年，按当前成长除以物种成年阈值计算（本物种阈值为原始成长的 %.0f%%）。时间按当前水质与塘型的自然成长估算，不计后续投喂；水质或投喂变化会改变用时。" % (threshold*100.0)

static func adult_hours(ind: Individual, pond: Pond) -> float:
	if ind.stage()=="adult": return 0.0
	if pond==null or bool(PondTypeCodex.get_def(pond.type_id).get("display",false)): return INF
	var growth: Dictionary=SpeciesCodex.get_def(ind.species_id).get("growth",{})
	var threshold := float(growth.get("stage_thresholds",{}).get("adult",1.0))
	var rate := float(growth.get("base_rate_per_hour",0.0))*maxf(0.0,pond.growth_multiplier(pond.water_quality))
	return maxf(0.0,threshold-ind.growth)/rate if rate>0.0 else INF

static func duration(hours: float) -> String:
	if not is_finite(hours): return "暂不能估计"
	if hours<1.0: return "%d分钟" % maxi(1,ceili(hours*60.0))
	if hours<24.0: return "%.1f小时" % hours
	var whole := ceili(hours)
	return "%d天%d小时" % [whole/24,whole%24]

static func growth_text(ind: Individual, pond: Pond=null, display: bool=false) -> String:
	if display: return "退休定格 · 成长 %.0f%%" % (ind.growth*100.0)
	if ind.stage()=="adult":
		return "成鱼 · 休息约%s" % duration(ind.breed_cooldown_hours) if ind.breed_cooldown_hours>0 else "成鱼 · 已达成年阈值"
	var stage := "鱼苗" if ind.stage()=="fry" else "幼鱼"
	var progress := "%s · 成年进度 %d%%" % [stage,floori(maturity(ind)*100.0)]
	if pond==null: return progress+" · 仓库暂停成长"
	var hours := adult_hours(ind,pond)
	return progress+" · 自然成长约"+duration(hours)+"（当前水质）" if is_finite(hours) else progress+" · 当前无法自然成长"

static func chance(value: float) -> String:
	value=clampf(value,0.0,1.0)
	if value==1.0: return "100%"
	if value==0.0: return "0%"
	if value<0.0001: return "<0.01%"
	if value>0.9999: return ">99.99%"
	return "%.2f%%" % (value*100.0)

## Each locus is independently drawn by Breeding.confirm. Keeping the top K
## prefixes gives the exact top K joint inherited phenotypes, without rolling.
static func top_combinations(preview: Dictionary, limit: int=3) -> Array:
	if not preview.get("ok",false) or limit<1: return []
	var combinations: Array=[{"alleles":{},"pure":1.0,"actual":1.0}]
	var inherited: Dictionary=preview.get("inherited_probabilities",{})
	if inherited.is_empty(): return []
	for locus in inherited:
		var next: Array=[]
		for prefix in combinations:
			for allele in inherited[locus]:
				var pure := float(inherited[locus][allele])
				if pure<=0.0: continue
				var genes: Dictionary=prefix.alleles.duplicate()
				genes[str(locus)]=str(allele)
				next.append({"alleles":genes,"pure":float(prefix.pure)*pure,"actual":float(prefix.actual)*float(preview.probabilities[locus].get(allele,0.0))})
		next.sort_custom(func(a: Dictionary,b: Dictionary):
			return float(a.pure)>float(b.pure) if float(a.pure)!=float(b.pure) else JSON.stringify(a.alleles)<JSON.stringify(b.alleles))
		combinations=next.slice(0,mini(limit,next.size()))
	for combination in combinations:
		var traits := PackedStringArray()
		for locus in combination.alleles:
			traits.append(LociCodex.allele_title(str(locus),str(combination.alleles[locus])))
		combination["traits"]=" · ".join(traits)
	return combinations
