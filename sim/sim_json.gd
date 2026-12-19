## JSON 读取统一入口 —— 全部数据清单经此加载。
##
## 失败时记录原因并返回空字典，绝不抛异常；
## 各 Codex 用「清单为空 → 走兜底 + is_from_file() = false」表达不可用状态，
## 自检断言配置来源必须是文件。
class_name SimJson
extends RefCounted


static func read_object(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_error("[SimJson] 找不到 %s" % path)
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("[SimJson] 打不开 %s（错误码 %d）" % [path, FileAccess.get_open_error()])
		return {}
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("[SimJson] %s 的内容不是 JSON 对象" % path)
		return {}
	return parsed


static func read_array_in(path: String, key: String) -> Array:
	var report := catalog_report(path,key)
	for message in report.errors: push_error("[SimJson] "+message)
	return report.entries


## Ordered discovery works both on source directories and embedded PCK resources.
static func catalog_paths(path: String) -> Array[String]:
	var paths: Array[String]=[]
	var prefix := path.get_file().get_basename()+"."
	for name in DirAccess.get_files_at(path.get_base_dir()):
		if name.begins_with(prefix) and name.ends_with(".json"):
			paths.append(path.get_base_dir().path_join(name))
	paths.sort()
	return paths


## JSON's parser keeps the last repeated object key. Detect duplicates before
## trusting that result, including escaped aliases such as "id" and "\u0069d".
## Syntax has already been validated by JSON.parse; this scans only structure.
static func _duplicate_object_key(text: String) -> String:
	var stack: Array=[]
	var cursor := 0
	while cursor<text.length():
		var token := text[cursor]
		if token=="\"":
			var first := cursor
			cursor+=1
			while cursor<text.length():
				if text[cursor]=="\\": cursor+=2; continue
				if text[cursor]=="\"": break
				cursor+=1
			if not stack.is_empty() and stack[-1].object and stack[-1].key_expected:
				var key: String=JSON.parse_string(text.substr(first,cursor-first+1))
				if stack[-1].keys.has(key): return "Repeated JSON key '%s' at line %d"%[key,text.left(first).count("\n")+1]
				stack[-1].keys[key]=true
				stack[-1].key_expected=false
		elif token=="{": stack.append({"object":true,"key_expected":true,"keys":{}})
		elif token=="[": stack.append({"object":false})
		elif token=="}" or token=="]": stack.pop_back()
		elif token=="," and not stack.is_empty() and stack[-1].object: stack[-1].key_expected=true
		cursor+=1
	return ""


## Inspect without logging so tools can test invalid fixtures without false engine errors.
## A failure rejects the whole logical catalog; no partial definitions escape.
static func catalog_report(path: String, key: String, keyed: bool=false) -> Dictionary:
	var errors: Array[String]=[]
	var paths := catalog_paths(path)
	var rows: Array=[]
	var definitions: Dictionary={}
	var origins: Dictionary={}
	if not FileAccess.file_exists(path): errors.append("Missing catalog main file: "+path)
	for source in paths:
		var file := FileAccess.open(source,FileAccess.READ)
		if file==null:
			errors.append("Cannot open "+source)
			continue
		var parser := JSON.new()
		var text := file.get_as_text()
		if parser.parse(text)!=OK:
			errors.append("Invalid JSON in %s line %d: %s"%[source,parser.get_error_line(),parser.get_error_message()])
			continue
		var duplicate := _duplicate_object_key(text)
		if not duplicate.is_empty():
			errors.append(duplicate+" in "+source)
			continue
		var obj: Variant=parser.data
		if not obj is Dictionary or not obj.has(key):
			errors.append("Missing catalog key %s in %s"%[key,source])
			continue
		var entries: Variant=obj[key]
		if (keyed and not entries is Dictionary) or (not keyed and not entries is Array):
			errors.append("Wrong catalog type for %s in %s"%[key,source])
			continue
		for value in entries:
			var entry: Variant=entries[value] if keyed else value
			var id: Variant=value if keyed else entry.get("id") if entry is Dictionary else null
			if not entry is Dictionary or not id is String or str(id).strip_edges().is_empty():
				errors.append("Invalid catalog entry or id in "+source)
				continue
			if origins.has(id):
				errors.append("Duplicate id '%s' in %s and %s"%[id,origins[id],source])
				continue
			origins[id]=source
			definitions[id]=entry
			rows.append(entry)
	return {"entries":rows if errors.is_empty() else [],"definitions":definitions if errors.is_empty() else {},"sources":paths,"errors":errors}


static func read_map_in(path: String, key: String) -> Dictionary:
	var report := catalog_report(path,key,true)
	for message in report.errors: push_error("[SimJson] "+message)
	return report.definitions


## Check every production catalog before opening saves or settling simulations.
static func core_catalog_errors() -> Array[String]:
	var errors: Array[String]=[]
	for spec in [["species","species"],["loci","loci"],["foods","foods"],
		["decorations","decorations"],["items","items"],["score_combos","combos"],
		["fishing_spots","spots"],["visit_pools","pools"],["pond_types","pond_types"],["pond_slots","pond_slots"],["shop_strains","strains"]]:
		var report := catalog_report("res://data/"+str(spec[0])+".json",spec[1])
		errors.append_array(report.errors)
		if report.errors.is_empty() and report.entries.is_empty(): errors.append("Empty production catalog: "+str(spec[0]))
	var traits := catalog_report("res://data/trait_effects.json","traits",true)
	errors.append_array(traits.errors)
	if traits.errors.is_empty() and traits.definitions.is_empty(): errors.append("Empty production trait catalog")
	# 商品的基因外键/默认品系也需在开档前校验，不能只接受语法正确的 JSON。
	errors.append_array(ShopStrainCodex.errors())
	return errors
