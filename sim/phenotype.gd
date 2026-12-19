## 表现型与品相评分 —— 座无关的聚合引擎（02 §5/§7）。
##
## 评分 = Σ(各座表达等位基因的稀有度分 × 座权重) + 组合分。
## 稀有度分的具体函数【待标定】（02 §7：稀有度单调、满权重不得为 0 分）；
## 骨架期用 min/weight 归一——越稀越高、最常见座也不为 0，满足结构要求。
class_name Phenotype
extends RefCounted


## 逐座表达：locus -> 显性等位基因 id。
static func express_map(genotype: Dictionary) -> Dictionary:
	var out := {}
	for locus in genotype:
		out[str(locus)] = LociCodex.expressed(str(locus), genotype[locus])
	return out


## Readable traits and recessive carriers derive from the actual alleles, not a shop label.
static func trait_summary(genotype: Dictionary, limit: int = 0) -> String:
	var traits := PackedStringArray()
	for locus in genotype:
		var expressed := LociCodex.expressed(str(locus),genotype[locus])
		if expressed.is_empty(): continue
		traits.append(LociCodex.allele_title(str(locus),expressed))
		if limit>0 and traits.size()>=limit: break
	return " · ".join(traits)

static func carrier_summary(genotype: Dictionary) -> String:
	var carriers := PackedStringArray()
	for locus in genotype:
		var pair: Array=genotype[locus]
		if pair.size()!=2 or pair[0]==pair[1]: continue
		var expressed := LociCodex.expressed(str(locus),pair)
		var hidden := str(pair[1]) if expressed==str(pair[0]) else str(pair[0])
		carriers.append("%s：%s" % [str(LociCodex.get_locus(str(locus)).get("title",locus)),LociCodex.allele_title(str(locus),hidden)])
	return "、".join(carriers)


## 单座稀有度分（待标定）。min_weight / weight：weight 越大（越常见）分越低，
## 永远 > 0；单等位基因座恒为 1。
static func rarity_score(locus: String, allele: String) -> float:
	var w := LociCodex.rarity_weight(locus, allele)
	if w <= 0.0:
		return 1.0
	var min_w := _min_weight(locus)
	return min_w / w if min_w > 0.0 else 1.0


static func _min_weight(locus: String) -> float:
	var best := INF
	for aid in LociCodex.get_locus(locus).get("alleles", []):
		best = minf(best, float(aid.get("rarity_weight", 0.0)))
	return best if best != INF else 0.0


## 品相评分（不含发育系数——那是 06 定价侧的事）。
static func score(genotype: Dictionary, combo_bonus_weight: float = 1.0) -> float:
	var total := 0.0
	var expr := express_map(genotype)
	for locus in expr:
		var allele := str(expr[locus])
		if allele.is_empty():
			continue
		total += rarity_score(locus, allele) * LociCodex.score_weight(locus)
	for combo in ScoreCombos.all():
		if ScoreCombos.matches(combo, expr):
			total += float(combo.get("bonus", 0.0)) * combo_bonus_weight
	return total
