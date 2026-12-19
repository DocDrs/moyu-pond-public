## Cumulative breeding journal. Rewards add new parents; existing genes/eggs never change.
class_name BreedingProgress
extends RefCounted

static func config() -> Dictionary:
	return Economy.section("breeding_progress")

static func stages() -> Array:
	return config().get("stages",[])

static func restore(state: GameState, saved: Variant) -> void:
	var value: Dictionary=saved if saved is Dictionary else {}
	state.breeding_progress={"started":bool(value.get("started",false)),"hours":maxf(0,float(value.get("hours",0))),"broods":maxi(0,int(value.get("broods",0))),"claims":{},"completed_uid":str(value.get("completed_uid","")),"legacy_ready":bool(value.get("legacy_ready",false)),"hatch_credit_used":bool(value.get("hatch_credit_used",false))}
	if value.get("claims") is Dictionary:
		for id in value.claims:
			if value.claims[id] is Dictionary:
				state.breeding_progress.claims[str(id)]={"uid":str(value.claims[id].get("uid","")),"replacements":maxi(0,int(value.claims[id].get("replacements",0)))}
	# Old saves lack elapsed-care data. Explicit grandfathering, not invented history.
	var adults := 0
	for pond in state.ponds:
		for fish in pond.individuals:
			if fish.species_id==str(config().get("species","koi")) and fish.stage()=="adult": adults+=1
			note_hatch(state,fish)
	for fish in state.fish_stock:
		if fish.species_id==str(config().get("species","koi")) and fish.stage()=="adult": adults+=1
		note_hatch(state,fish)
	if saved==null and adults>=2: state.breeding_progress.legacy_ready=true

static func ensure(state: GameState) -> void:
	if state.breeding_progress.is_empty(): restore(state,{})

static func advance(state: GameState, hours: float) -> void:
	ensure(state)
	if not is_finite(hours) or hours<=0: return
	if not state.breeding_progress.started:
		for pond in state.ponds:
			if bool(PondTypeCodex.get_def(pond.type_id).get("display",false)): continue
			for fish in pond.individuals:
				if fish.species_id==str(config().get("species","koi")): state.breeding_progress.started=true
	if state.breeding_progress.started: state.breeding_progress.hours+=hours

static func note_brood(state: GameState, species: String) -> void:
	ensure(state)
	if species==str(config().get("species","koi")):
		state.breeding_progress.started=true
		state.breeding_progress.broods+=1

static func matches(fish: Individual) -> bool:
	if fish.species_id!=str(config().get("species","koi")) or fish.parents.size()!=2: return false
	for locus in config().get("target",{}):
		if fish.express(str(locus))!=str(config().target[locus]): return false
	return not config().get("target",{}).is_empty()

static func note_hatch(state: GameState, fish: Individual) -> void:
	if matches(fish) and str(state.breeding_progress.get("completed_uid","")).is_empty(): state.breeding_progress["completed_uid"]=fish.uid

static func ready(state: GameState, stage: Dictionary) -> bool:
	ensure(state)
	var progress := state.breeding_progress
	return bool(progress.legacy_ready) or int(progress.broods)>=int(stage.broods) or float(progress.hours)>=float(stage.hours)

static func find_fish(state: GameState, uid: String) -> Individual:
	for fish in state.fish_stock:
		if fish.uid==uid: return fish
	for pond in state.ponds:
		for fish in pond.individuals:
			if fish.uid==uid: return fish
	return null

static func stage_by_id(id: String) -> Dictionary:
	for stage in stages():
		if str(stage.id)==id: return stage
	return {}

static func claim(state: GameState, stage_id: String, pond_id: String, replacement: bool=false) -> Dictionary:
	ensure(state)
	var stage := stage_by_id(stage_id)
	if stage.is_empty() or not ready(state,stage): return {"ok":false,"message":"这项引种里程碑还未达成"}
	var claims: Dictionary=state.breeding_progress.claims
	if claims.has(stage_id):
		if not replacement: return {"ok":false,"message":"这份成年亲本已经领取过"}
		if find_fish(state,str(claims[stage_id].uid))!=null: return {"ok":false,"message":"引种亲本仍在塘中或仓库，可直接选用"}
	elif replacement: return {"ok":false,"message":"请先领取首次成年亲本"}
	var species := str(config().get("species","koi"))
	var cost := PondMarket.seed_price(species) if replacement else 0.0
	if not is_finite(cost) or cost<0 or (replacement and cost<=0): return {"ok":false,"message":"补充幼苗价格不可用"}
	if state.gold<cost: return {"ok":false,"message":"补充幼苗的金币不足"}
	var fish := Individual.new_wild(species)
	for locus in stage.genotype: fish.genotype[locus]=stage.genotype[locus].duplicate()
	if not fish.is_valid(): return {"ok":false,"message":"引种基因配置不可用，未领取"}
	if not replacement: fish.growth=float(SpeciesCodex.get_def(species).growth.stage_thresholds.adult)
	# Warehouse always receives first; ordinary placement is the sole habitat/capacity gate.
	state.fish_stock.append(fish)
	var placement := PondMarket.place_stored_fish(state,fish.uid,pond_id)
	state.gold-=cost
	claims[stage_id]={"uid":fish.uid,"replacements":int(claims.get(stage_id,{}).get("replacements",0))+(1 if replacement else 0)}
	state.record_codex(fish)
	return {"ok":true,"uid":fish.uid,"stage_id":stage_id,"price":cost,"replacement":replacement,"placed":bool(placement.ok),"message":("补充幼苗" if replacement else "成年亲本")+"已"+("放入本塘" if placement.ok else "收入共享仓库；请在合适的生产塘腾位后放入")+"。"}

static func available_count(state: GameState) -> int:
	ensure(state)
	var count := 0
	for stage in stages():
		if ready(state,stage) and not state.breeding_progress.claims.has(str(stage.id)): count+=1
	return count

static func source_pair(state: GameState, pond_id: String) -> Array:
	ensure(state)
	var pair: Array=[]
	for stage in stages():
		var uid := str(state.breeding_progress.claims.get(str(stage.id),{}).get("uid",""))
		var fish := PondMarket.fish_by_id(state,pond_id,uid)
		if fish==null: return []
		pair.append(uid)
	return pair if pair.size()==2 else []

## Bank elapsed waiting for the first source-pair brood, once. Never reroll eggs.
static func hatch_credit(state: GameState, pond_id: String, a: String, b: String) -> Dictionary:
	var result := {"first_pair":false,"hours":0.0}
	# Preview is read-only, including a fresh state whose journal is not initialized.
	if state.breeding_progress.is_empty(): return result
	if bool(state.breeding_progress.get("hatch_credit_used",false)) or not str(state.breeding_progress.completed_uid).is_empty(): return result
	var pair := source_pair(state,pond_id)
	if pair.size()!=2 or not pair.has(a) or not pair.has(b): return result
	result.first_pair=true
	var start := 0.0
	for stage in stages(): start=maxf(start,float(stage.hours))
	result.hours=floorf(clampf(float(state.breeding_progress.hours)-start,0,maxf(0,float(config().get("first_hatch_credit_hours",0)))))
	return result
