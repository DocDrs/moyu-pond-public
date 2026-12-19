## View-only first-seen tracking; never changes codex records or saved state.
class_name CodexDiscoveries
extends RefCounted
var _state: GameState
var _species: Dictionary={}
var _decorations: Dictionary={}
var _alleles: Dictionary={}
var _suppressed := false

static func rare_alleles_of_locus(state: GameState, locus: String) -> Array:
	var wild := LociCodex.wild_type(locus)
	var result: Array=[]
	for allele_id in state.codex_alleles:
		var id := str(allele_id)
		if id==wild or not LociCodex.has_allele(locus,id): continue
		if LociCodex.rarity_weight(locus,id)<LociCodex.rarity_weight(locus,wild): result.append(id)
	return result

func _baseline(state: GameState) -> void:
	_state=state
	_species=state.codex_species.duplicate()
	_decorations=state.codex_decorations.duplicate()
	_alleles=state.codex_alleles.duplicate()

func poll(state: GameState, enabled: bool=true) -> Array[Dictionary]:
	var result: Array[Dictionary]=[]
	if state==null: return result
	if state!=_state or not enabled or _suppressed:
		_baseline(state)
		_suppressed=not enabled
		return result
	for id in state.codex_species:
		if not _species.has(id) and SpeciesCodex.has(str(id)):
			result.append({"kind":"species","id":str(id),"title":str(SpeciesCodex.get_def(id).get("title","新伙伴"))})
		_species[id]=true
	for id in state.codex_decorations:
		if not _decorations.has(id) and DecorationCodex.has(str(id)):
			result.append({"kind":"decoration","id":str(id),"title":str(DecorationCodex.get_def(id).get("title","新景致"))})
		_decorations[id]=true
	for locus in LociCodex.locus_ids():
		for id in rare_alleles_of_locus(state,str(locus)):
			if not _alleles.has(id): result.append({"kind":"allele","id":str(id),"title":LociCodex.allele_title(locus,id)})
	for id in state.codex_alleles: _alleles[id]=true
	return result
