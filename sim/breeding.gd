## 座无关孟德尔遗传、精确概率预览与确认事务。
class_name Breeding
extends RefCounted

static func _supply(ind: Individual) -> Dictionary:
	var domains: Dictionary = {}
	for domain in ind.mutation_supply:
		domains[domain] = snappedf(float(ind.mutation_supply[domain]), 0.001)
	return {"chroma": snappedf(ind.chroma_supply, 0.001), "fertility": snappedf(ind.fertility_supply, 0.001), "domains": domains}

static func preview(state: GameState, pond_id: String, a_uid: String, b_uid: String) -> Dictionary:
	var reason := state.breeding_block(pond_id, a_uid, b_uid)
	if not reason.is_empty(): return {"ok": false, "message": reason}
	var a := PondMarket.fish_by_id(state, pond_id, a_uid)
	var b := PondMarket.fish_by_id(state, pond_id, b_uid)
	var pond := state.pond_by_id(pond_id)
	var config: Dictionary = Economy.section("breeding")
	var quality := snappedf(pond.water_quality, 0.01)
	var supply_a := _supply(a)
	var supply_b := _supply(b)
	# 塘级花色偏移（05 §3.1 v3 土塘 chroma_bias）：接线模式与 growth_bias 同款，
	# 变异率三层公式（02 §5）之上的一次塘级乘法；无声明 = 1.0。
	var chroma_bias := float(PondTypeCodex.get_def(pond.type_id).get("env", {}).get("chroma_bias", 1.0))
	var loci: Array = []
	var probabilities: Dictionary = {}
	var inherited_probabilities: Dictionary = {}
	var genotype_probabilities: Dictionary = {}
	var slot_probabilities: Dictionary = {}
	var template: Array = SpeciesCodex.get_def(a.species_id).get("gene_template", [])
	var rates := _parent_mutation_rates(template, supply_a, supply_b, quality, config, chroma_bias)
	var mutation_summary := {"any_roll": 0.0, "any_change": 0.0, "new_allele": 0.0, "loci": {}}
	var no_roll := 1.0
	var no_change := 1.0
	var no_new_allele := 1.0
	for lid in template:
		var locus := str(lid)
		loci.append(LociCodex.get_locus(locus).duplicate(true))
		var da := gamete_distribution(locus, a.genotype[locus], rates[locus][0])
		var db := gamete_distribution(locus, b.genotype[locus], rates[locus][1])
		var inherited_a := gamete_distribution(locus, a.genotype[locus], 0.0)
		var inherited_b := gamete_distribution(locus, b.genotype[locus], 0.0)
		probabilities[locus] = _expression_distribution(locus, da, db)
		inherited_probabilities[locus] = _expression_distribution(locus, inherited_a, inherited_b)
		genotype_probabilities[locus] = _genotype_distribution(da, db, inherited_a, inherited_b)
		slot_probabilities[locus] = [da, db]
		var summary := _locus_mutation_summary(locus, a.genotype[locus], b.genotype[locus], rates[locus])
		mutation_summary.loci[locus] = summary
		no_roll *= 1.0 - float(summary.any_roll)
		no_change *= 1.0 - float(summary.any_change)
		no_new_allele *= 1.0 - float(summary.new_allele)
	mutation_summary.any_roll = clampf(1.0 - no_roll, 0.0, 1.0)
	mutation_summary.any_change = clampf(1.0 - no_change, 0.0, 1.0)
	mutation_summary.new_allele = clampf(1.0 - no_new_allele, 0.0, 1.0)
	var fertility := (float(supply_a.fertility) + float(supply_b.fertility)) * 0.5
	var fertility_buff := Economy.buff_value("fertility_aura", "fertility_mult", 1.0) ** pond.count_buff("fertility_aura")
	fertility *= fertility_buff
	var quality_mult := lerpf(float(config.get("quality_floor", 0.6)), 1.0, quality)
	var weights: Dictionary = {}
	var lo := maxi(1, int(config.get("brood_min", 1)))
	var hi := maxi(lo, int(config.get("brood_max", 3)))
	for n in range(lo, hi + 1):
		weights[str(n)] = pow(quality_mult, n - lo) * (1.0 + fertility * float(config.get("fertility_gain", 1.0)) * (n - lo))
	var total := 0.0
	for weight in weights.values(): total += float(weight)
	var expected := 0.0
	for n in weights:
		weights[n] = float(weights[n]) / total
		expected += int(n) * float(weights[n])
	var journal_hatch := BreedingProgress.hatch_credit(state,pond_id,a_uid,b_uid)
	var hatch_hours := maxf(0,float(config.get("hatch_hours",24))-float(journal_hatch.hours))
	var inputs := {"journal_hatch":journal_hatch,"mutation_model": "parental_v2", "mutation_rates": rates, "chroma_bias": chroma_bias, "pond_id": pond_id, "pond_type": pond.type_id, "fertility_buff": fertility_buff, "a": a.uid, "b": b.uid, "species_id": a.species_id, "genes_a": a.genotype.duplicate(true), "genes_b": b.genotype.duplicate(true), "supply_a": supply_a, "supply_b": supply_b, "quality": quality, "config": config.duplicate(true), "loci": loci}
	return {"ok": true, "message": "预览已更新", "inputs": inputs, "probabilities": probabilities, "inherited_probabilities": inherited_probabilities, "genotype_probabilities": genotype_probabilities, "mutation_summary": mutation_summary, "slots": slot_probabilities, "brood": weights, "expected": expected, "min": lo, "max": hi, "hatch_hours": hatch_hours, "cooldown_hours": float(config.get("cooldown_hours", 24.0))}

static func _mutation_rate(locus: String, supply: Dictionary, quality: float, config: Dictionary, pond_bias: float = 1.0) -> float:
	var nutrition := 1.0 + float(supply.chroma) * float(config.get("chroma_gain", 1.0))
	var domain := LociCodex.mutation_domain(locus)
	var direction := 1.0 + float(supply.domains.get(domain, 0.0)) * float(config.get("direction_gain", 1.0))
	var ceiling := clampf(float(config.get("mutation_rate_cap", 1.0)), 0.0, 1.0)
	var scale := maxf(0.0, float(config.get("mutation_rate_scale", 1.0)))
	return clampf(LociCodex.mutation_rate(locus) * scale * nutrition * direction * pond_bias * lerpf(float(config.get("quality_floor", 0.6)), 1.0, quality), 0.0, ceiling)

## 整鱼预算按所有座的两个配子合计，新增座/多座物种不会叠成高概率重抽。
## 缩放 log 生存概率以保留座率和营养的相对差异；不改变孟德尔抽取本身。
static func _parent_mutation_rates(template: Array, a: Dictionary, b: Dictionary, quality: float, config: Dictionary, pond_bias: float) -> Dictionary:
	var rates: Dictionary = {}
	for lid in template:
		var locus := str(lid)
		rates[locus] = [_mutation_rate(locus, a, quality, config, pond_bias), _mutation_rate(locus, b, quality, config, pond_bias)]
	return _cap_mutation_rates(rates, float(config.get("offspring_mutation_cap", 1.0)))

static func _cap_mutation_rates(rates: Dictionary, cap: float) -> Dictionary:
	var result := rates.duplicate(true)
	var limit := clampf(cap, 0.0, 1.0)
	var log_survival := 0.0
	for locus in result:
		for rate in result[locus]: log_survival += log(maxf(0.000000000001, 1.0 - clampf(float(rate), 0.0, 1.0)))
	if limit >= 1.0 or 1.0 - exp(log_survival) <= limit: return result
	var factor := log(1.0 - limit) / log_survival
	for locus in result:
		for i in result[locus].size():
			result[locus][i] = 1.0 - pow(maxf(0.000000000001, 1.0 - float(result[locus][i])), factor)
	return result

static func _expression_distribution(locus: String, a: Dictionary, b: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	for allele_a in a:
		for allele_b in b:
			var expressed := LociCodex.expressed(locus, [allele_a, allele_b])
			result[expressed] = float(result.get(expressed, 0.0)) + float(a[allele_a]) * float(b[allele_b])
	return result

## 无序基因型：AA/AB/BB，各行同时给实际概率与关闭突变后的孟德尔概率。
static func _genotype_distribution(a: Dictionary, b: Dictionary, inherited_a: Dictionary, inherited_b: Dictionary) -> Array:
	var by_pair: Dictionary = {}
	for allele_a in a:
		for allele_b in b:
			var pair: Array = [str(allele_a), str(allele_b)]
			pair.sort()
			var key := JSON.stringify(pair)
			var row: Dictionary = by_pair.get(key, {"alleles": pair, "probability": 0.0, "inherited_probability": 0.0})
			row.probability += float(a[allele_a]) * float(b[allele_b])
			row.inherited_probability += float(inherited_a[allele_a]) * float(inherited_b[allele_b])
			by_pair[key] = row
	return by_pair.values()

## roll 是进入重抽分支；change 是重抽改变所选亲代等位基因；new_allele
## 是出现同座两亲都没有的等位基因（包括未表达的携带）。三者不能混称稀有率。
static func _locus_mutation_summary(locus: String, a: Array, b: Array, rates: Array) -> Dictionary:
	var redraw: Dictionary = {}
	var total := 0.0
	for allele in LociCodex.get_locus(locus).get("alleles", []): total += float(allele.rarity_weight)
	var absent := 0.0
	for allele in LociCodex.get_locus(locus).get("alleles", []):
		var id := str(allele.id)
		redraw[id] = float(allele.rarity_weight) / total
		if not a.has(id) and not b.has(id): absent += float(redraw[id])
	var changed_a := float(rates[0]) * (1.0 - (float(redraw[a[0]]) + float(redraw[a[1]])) * 0.5)
	var changed_b := float(rates[1]) * (1.0 - (float(redraw[b[0]]) + float(redraw[b[1]])) * 0.5)
	return {"rates": rates.duplicate(), "any_roll": 1.0 - (1.0 - float(rates[0])) * (1.0 - float(rates[1])), "any_change": 1.0 - (1.0 - changed_a) * (1.0 - changed_b), "new_allele": 1.0 - (1.0 - float(rates[0]) * absent) * (1.0 - float(rates[1]) * absent)}

## 减数分裂后混合 (1-p) 遗传与 p 重抽；重抽原等位基因合法。
static func gamete_distribution(locus: String, pair: Array, mutation_rate: float) -> Dictionary:
	var distribution: Dictionary = {}
	var total := 0.0
	var alleles: Array = LociCodex.get_locus(locus).get("alleles", [])
	for allele in alleles: total += float(allele.rarity_weight)
	var rate := clampf(mutation_rate, 0.0, 1.0)
	for allele in alleles:
		var id := str(allele.id)
		var inherited := (0.5 if str(pair[0]) == id else 0.0) + (0.5 if str(pair[1]) == id else 0.0)
		distribution[id] = (1.0 - rate) * inherited + rate * float(allele.rarity_weight) / total
	return distribution

static func _draw(distribution: Dictionary, rng: RandomNumberGenerator) -> String:
	var target := rng.randf()
	var sum := 0.0
	var last := ""
	for id in distribution:
		last = str(id)
		sum += float(distribution[id])
		if target < sum: return last
	return last

static func confirm(state: GameState, pond_id: String, a_uid: String, b_uid: String, shown: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	var current := preview(state, pond_id, a_uid, b_uid)
	if not current.ok: return current
	if not shown.get("ok", false) or shown.get("inputs", {}) != current.inputs:
		return {"ok": false, "refresh": true, "message": "亲鱼、营养、水质或配置已变化，请查看更新后的预览再确认。", "preview": current}
	var pond := state.pond_by_id(pond_id)
	var previous_rng := rng.state
	var count := int(_draw(current.brood, rng))
	if not pond.can_accept(count):
		rng.state = previous_rng
		return {"ok": false, "message": "本窝需要 %d 个空位，当前只有 %d 个；未开始繁殖。" % [count, pond.free_capacity()]}
	var children: Array = []
	for _i in range(count):
		var child := Individual.new_wild(str(current.inputs.species_id))
		child.parents = [a_uid, b_uid]
		for locus in current.slots:
			child.genotype[locus] = [_draw(current.slots[locus][0], rng), _draw(current.slots[locus][1], rng)]
		children.append(child)
	if not pond.reserve_spawn(count):
		rng.state = previous_rng
		return {"ok": false, "message": "空间不足，未开始繁殖。"}
	pond.pending_broods.append({"remaining_hours": current.hatch_hours, "children": children})
	PondMarket.fish_by_id(state, pond_id, a_uid).breed_cooldown_hours = current.cooldown_hours
	PondMarket.fish_by_id(state, pond_id, b_uid).breed_cooldown_hours = current.cooldown_hours
	BreedingProgress.note_brood(state,str(current.inputs.species_id))
	if bool(current.inputs.journal_hatch.first_pair): state.breeding_progress.hatch_credit_used=true
	var child_uids: Array=[]
	for child in children: child_uids.append(child.uid)
	if float(current.hatch_hours)<=0: state.step(0)
	var message := "繁殖已确认：%d 条鱼苗，约 %.1f 小时后入塘，已预留空位。" % [count, current.hatch_hours]
	if float(current.hatch_hours)<=0: message="首次引种配对已抵扣孵化等待：%d 条鱼苗已入塘，可查看新鱼。" % count
	return {"ok":true,"message":message,"count":count,"child_uids":child_uids}
