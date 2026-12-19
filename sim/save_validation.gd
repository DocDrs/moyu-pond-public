## Validate present fields before migration; omitted legacy defaults remain legal.
class_name SaveValidation
extends RefCounted

static func _number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value))

static func _fields(d: Dictionary, arrays: Array=[], maps: Array=[], numbers: Array=[], strings: Array=[]) -> String:
	for key in arrays:
		if d.has(key) and not d[key] is Array: return key+" 应为列表"
	for key in maps:
		if d.has(key) and not d[key] is Dictionary: return key+" 应为对象"
	for key in numbers:
		if d.has(key) and not _number(d[key]): return key+" 应为有限数字"
	for key in strings:
		if d.has(key) and not d[key] is String: return key+" 应为文字"
	return ""

static func _numeric_map(value: Dictionary) -> bool:
	for number in value.values():
		if not _number(number): return false
	return true

static func _fish(value: Variant) -> String:
	if not value is Dictionary: return "鱼个体应为对象"
	if not value.get("species_id") is String or str(value.species_id).is_empty(): return "鱼个体缺少物种"
	var issue := _fields(value,["parents"],["genotype","mutation_supply"],["growth","breed_cooldown_hours","chroma_supply","fertility_supply","wild_acclimation_hours"],["uid","species_id"])
	if not issue.is_empty(): return issue
	for id in value.get("parents",[]):
		if not id is String: return "亲代记录应为文字"
	for pair in value.get("genotype",{}).values():
		if not pair is Array or pair.size()!=2: return "基因位应有两个等位基因"
		for allele in pair:
			if not allele is String: return "等位基因应为文字"
	if not _numeric_map(value.get("mutation_supply",{})): return "营养记录应为数字"
	return ""

static func issue(value: Variant, max_version: int=6) -> String:
	if not value is Dictionary: return "存档顶层应为对象"
	if not value.has("gold"): return "缺少金币记录，无法确认是游戏存档"
	var issue := _fields(value,["ponds","fish_stock","unlocked_slots"],["food_stock","item_stock","decoration_stock","codex_species","codex_alleles","codex_decorations","unlocks","preferences","since_rare"],["gold","settled_at","offline_feed_hours","schema_version"],["current_pond_id"])
	if not issue.is_empty(): return issue
	if value.has("schema_version") and (float(value.schema_version)<0 or float(value.schema_version)!=floor(float(value.schema_version))): return "存档版本号应为非负整数"
	if float(value.get("schema_version",0))>max_version: return "这是较新版本的存档，请使用对应版本打开"
	if int(value.get("schema_version",0))>=max_version and not value.has("ponds"): return "缺少池塘记录"
	for key in ["food_stock","item_stock","decoration_stock","since_rare"]:
		if not _numeric_map(value.get(key,{})): return key+" 内有非数字记录"
	for record in value.get("codex_species",{}).values():
		if not record is Dictionary: return "物种图鉴记录应为对象"
		issue=_fields(record,[],[],["min_size","max_size"])
		if not issue.is_empty(): return issue
	var preferences: Dictionary=value.get("preferences",{})
	issue=_fields(preferences,[],[],["frame_limit","presentation_version"],["budget_tier","weather_id","light_mode"])
	if not issue.is_empty(): return issue
	for flag in ["pure_view","offline_auto_feed","predation_enabled"]:
		if preferences.has(flag) and not preferences[flag] is bool: return flag+" 应为开关"
	for id in value.get("unlocked_slots",[]):
		if not id is String: return "塘位记录应为文字"
	for pond in value.get("ponds",[]):
		if not pond is Dictionary: return "池塘记录应为对象"
		if not pond.get("type_id") is String or str(pond.type_id).is_empty(): return "池塘缺少类型"
		issue=_fields(pond,["individuals","pending_broods","decorations"],["pending_visit"],["landscape_seed","landscape_version","pending_spawn","water_quality","waste","last_fed_hours_ago"],["id","type_id","slot_id"])
		if not issue.is_empty(): return issue
		for decoration in pond.get("decorations",[]):
			if not decoration is String: return "装饰记录应为文字"
		for fish in pond.get("individuals",[]):
			issue=_fish(fish)
			if not issue.is_empty(): return issue
		for brood in pond.get("pending_broods",[]):
			if not brood is Dictionary: return "鱼苗记录应为对象"
			issue=_fields(brood,["children"],[],["remaining_hours"])
			if not issue.is_empty(): return issue
			for child in brood.get("children",[]):
				issue=_fish(child)
				if not issue.is_empty(): return issue
		var visit: Dictionary=pond.get("pending_visit",{})
		if not visit.is_empty():
			issue=_fields(visit,[],[],["expires_hours"])
			if not issue.is_empty(): return issue
			issue=_fish(visit.get("individual"))
			if not issue.is_empty(): return issue
	for fish in value.get("fish_stock",[]):
		issue=_fish(fish)
		if not issue.is_empty(): return issue
	var journal: Variant=value.get("breeding_progress")
	if journal!=null:
		if not journal is Dictionary: return "育种手记应为对象"
		issue=_fields(journal,[],["claims"],["hours","broods"],["completed_uid"])
		if not issue.is_empty(): return issue
		for flag in ["started","legacy_ready","hatch_credit_used"]:
			if journal.has(flag) and not journal[flag] is bool: return "育种手记开关记录格式错误"
		for claim in journal.get("claims",{}).values():
			if not claim is Dictionary: return "领取记录应为对象"
			issue=_fields(claim,[],[],["replacements"],["uid"])
			if not issue.is_empty(): return issue
	return ""
