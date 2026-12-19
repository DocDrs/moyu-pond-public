## 存档管理 —— 落盘 / 读取 / 迁移（07 §6）。
##
## 迁移四铁律：实例存档全量读入；迁移幂等补默认；禁删枚举值与清单条目；
## 迁移后跑全量自检（selftest 里验）。
class_name SaveManager
extends RefCounted

const CURRENT_VERSION := 6
const SAVE_PATH := "user://save.json"
static var _recovery: Dictionary = {}
static var _instance_lock: TCPServer

## Keep the same writer lock alive across main/fishing scene replacement.
static func acquire_instance(port: int=61920) -> bool:
	if DisplayServer.get_name()=="headless" or OS.get_cmdline_args().has("--script") or OS.get_cmdline_args().has("-s"): return true
	if _instance_lock!=null and _instance_lock.is_listening(): return true
	var server := TCPServer.new()
	if server.listen(port,"127.0.0.1")!=OK: return false
	_instance_lock=server
	return true

## 运行状态全集的键（07 §6.1 清单）。迁移按此补缺省。
const STATE_KEYS := [
	"gold", "food_stock", "item_stock", "ponds", "fish_stock",
	"codex_species", "codex_alleles", "unlocks", "preferences", "since_rare",
	"settled_at", "offline_feed_hours", "unlocked_slots", "current_pond_id", "breeding_progress",
]


static func migrate(data: Dictionary) -> Dictionary:
	var d := data.duplicate(true)
	d["schema_version"] = CURRENT_VERSION
	for key in STATE_KEYS:
		if not d.has(key):
			match key:
				"gold", "settled_at", "offline_feed_hours":
					d[key] = 0.0
				"breeding_progress":
					d[key] = null # Preserve the distinction between legacy saves and new journals.
				"ponds", "fish_stock":
					d[key] = []
				"unlocked_slots":
					# 塘位制引入（05 §4.5）：旧档缺失时按实例数补齐解锁坑（顺序白送，保一致性不倒扣）
					var need: int = maxi(1, (d.get("ponds", []) as Array).size())
					var arr: Array = []
					for sid in PondSlotCodex.ids():
						var ut := str(PondSlotCodex.get_def(str(sid)).get("unlock", {}).get("type", ""))
						if ut == "start" or arr.size() < need:
							arr.append(str(sid))
					d[key] = arr
				"current_pond_id":
					# 当前塘（后院「返回」目标）：旧档缺省空 = 未进过塘
					d[key] = ""
				_:
					d[key] = {}
	for pond in d.get("ponds", []):
		if not pond is Dictionary: continue
		if not pond.has("pending_broods"): pond["pending_broods"] = []
		if str(pond.get("slot_id", "")).is_empty():
			# 实例坑位补齐：占用已解锁坑中第一个空闲坑
			var used: Array = []
			for other in d.get("ponds", []):
				if other is Dictionary and str(other.get("slot_id", "")) != "":
					used.append(str(other["slot_id"]))
			for sid in d.get("unlocked_slots", []):
				if not used.has(str(sid)):
					pond["slot_id"] = str(sid)
					used.append(str(sid))
					break
		if int(pond.get("landscape_seed",0)) <= 0:
			pond["landscape_seed"] = Pond.legacy_landscape_seed(str(pond.get("id","")),str(pond.get("type_id","")),str(pond.get("slot_id","")))
		if not pond.has("landscape_version"): pond["landscape_version"] = 1
		for ind in pond.get("individuals", []):
			if ind is Dictionary: _migrate_individual(ind)
		for brood in pond.get("pending_broods", []):
			for ind in brood.get("children", []):
				if ind is Dictionary: _migrate_individual(ind)
	for fish in d.get("fish_stock", []):
		if fish is Dictionary: _migrate_individual(fish)
	return d


static func _migrate_individual(ind: Dictionary) -> void:
	for key in ["breed_cooldown_hours", "chroma_supply", "fertility_supply"]:
		if not ind.has(key): ind[key] = 0.0
	if not ind.has("mutation_supply"): ind["mutation_supply"] = {}
	if not ind.has("genotype"): ind["genotype"] = {}
	if not ind.genotype is Dictionary: return
	for locus in SpeciesCodex.get_def(str(ind.get("species_id", ""))).get("gene_template", []):
		if not ind.genotype.has(str(locus)):
			var wild := LociCodex.wild_type(str(locus))
			ind.genotype[str(locus)] = [wild, wild]


static func save(state: GameState, path: String = SAVE_PATH) -> bool:
	if needs_recovery(path): return false
	var current := _read_checked(path)
	if current.exists and not current.ok:
		_recovery[path]=current
		return false
	var payload := state.to_dict()
	payload["schema_version"] = CURRENT_VERSION
	var bytes := JSON.stringify(payload,"  ").to_utf8_buffer()
	if not SaveValidation.issue(payload,CURRENT_VERSION).is_empty(): return false
	# Only a validated committed save becomes the previous-save backup.
	# Temporary files are never assumed to be recovery candidates.
	if not _write_temp(path,bytes): return false
	if current.ok and not _atomic_write(path+".bak",current.bytes): return false
	return DirAccess.rename_absolute(path+".tmp",path)==OK

static func _write_temp(path: String, bytes: PackedByteArray) -> bool:
	var f := FileAccess.open(path + ".tmp", FileAccess.WRITE)
	if f == null:
		push_error("[SaveManager] 存档写失败：%s" % path)
		return false
	f.store_buffer(bytes)
	f.flush()
	var write_error := f.get_error()
	f.close()
	return write_error==OK and FileAccess.get_file_as_bytes(path+".tmp")==bytes

static func _atomic_write(path: String, bytes: PackedByteArray) -> bool:
	return _write_temp(path,bytes) and DirAccess.rename_absolute(path+".tmp",path)==OK

static func _read_checked(path: String) -> Dictionary:
	var exists := FileAccess.file_exists(path) or DirAccess.dir_exists_absolute(path)
	var result := {"exists":exists,"ok":false,"readable":false,"bytes":PackedByteArray(),"reason":"文件不存在"}
	if not exists: return result
	if DirAccess.dir_exists_absolute(path):
		result.reason="存档路径是目录，无法作为文件读取"
		return result
	var f := FileAccess.open(path,FileAccess.READ)
	if f==null:
		result.reason="文件无法读取"
		return result
	var length := f.get_length()
	result.bytes=f.get_buffer(length)
	result.readable=result.bytes.size()==length and f.get_error()==OK
	f.close()
	if not result.readable:
		result.reason="文件未能完整读取"
		return result
	var parser := JSON.new()
	if parser.parse(result.bytes.get_string_from_utf8())!=OK:
		result.reason="文件为空、不完整或JSON格式损坏"
		return result
	result.reason=SaveValidation.issue(parser.data,CURRENT_VERSION)
	if not result.reason.is_empty(): return result
	result.ok=true
	result.data=parser.data
	return result

static func needs_recovery(path: String=SAVE_PATH) -> bool:
	return _recovery.has(path)

static func recovery_info(path: String=SAVE_PATH) -> Dictionary:
	var backup := _read_checked(path+".bak")
	return {"pending":needs_recovery(path),"reason":str(_recovery.get(path,{}).get("reason","")),"backup_ok":backup.ok,"backup_exists":backup.exists,"backup_reason":backup.reason,"temporary_exists":_read_checked(path+".tmp").exists,"folder":ProjectSettings.globalize_path(path).get_base_dir()}

static func recheck_recovery(path: String=SAVE_PATH) -> bool:
	var current := _read_checked(path)
	if current.ok:
		_recovery.erase(path)
		return true
	_recovery[path]=current
	return false

static func _archive_copy(path: String, role: String, bytes: PackedByteArray) -> Dictionary:
	var folder := path+".recovery"
	if DirAccess.make_dir_recursive_absolute(folder)!=OK: return {"ok":false,"message":"无法创建原档保护目录；原文件未覆盖。请检查空间与权限后重试，或退出保留文件。"}
	var archive := folder+"/%s-%d.json" % [role,Time.get_ticks_usec()]
	while FileAccess.file_exists(archive): archive+=".copy"
	if not _atomic_write(archive,bytes): return {"ok":false,"message":"原档副本保存或校验失败，原文件未覆盖；请检查空间与权限后重试。"}
	return {"ok":true,"archive":ProjectSettings.globalize_path(archive)}

## Copy and verify original bytes before any deliberate replacement; failure
## keeps both the primary and the write gate intact. Backups are never consumed.
static func resolve_recovery(choice: String, path: String=SAVE_PATH) -> Dictionary:
	if not needs_recovery(path) or choice not in ["backup","new"]: return {"ok":false,"message":"恢复选择已失效，请重新检查文件。"}
	var original: Dictionary=_recovery[path]
	var current := _read_checked(path)
	if current.bytes!=original.bytes or current.exists!=original.exists or current.ok:
		return {"ok":false,"message":"存档文件已变化，请先重新检查文件，再做选择。"}
	var bytes: PackedByteArray
	if choice=="backup":
		var backup := _read_checked(path+".bak")
		if not backup.ok: return {"ok":false,"message":"备份不可读取，未替换原存档。请重新检查文件。"}
		bytes=backup.bytes
	else:
		var payload := GameState.new_game().to_dict()
		payload.schema_version=CURRENT_VERSION
		payload.settled_at=Time.get_unix_time_from_system()
		bytes=JSON.stringify(payload,"  ").to_utf8_buffer()
	var archive := ""
	if original.exists:
		# An unreadable original cannot be safely archived, including an empty
		# byte read caused by permissions. A genuinely empty file is readable.
		if not current.readable: return {"ok":false,"message":"无法完整读取原文件，不能保护它；未开始新游戏或覆盖存档。请退出后检查文件权限。"}
		var protected := _archive_copy(path,"original",original.bytes)
		if not protected.ok: return protected
		archive=protected.archive
	# A temporary file is not a committed backup. Preserve it too before the
	# selected replacement uses .tmp, including an orphan after a failed rename.
	var temporary_archive := ""
	if FileAccess.file_exists(path+".tmp"):
		var temporary := _read_checked(path+".tmp")
		if not temporary.readable: return {"ok":false,"message":"临时文件无法完整读取，已停止替换以保留它。请检查权限后重试。"}
		var protected := _archive_copy(path,"temporary",temporary.bytes)
		if not protected.ok: return protected
		temporary_archive=protected.archive
	# Recheck after archival too; do not overwrite an externally changed file.
	var latest := _read_checked(path)
	if latest.bytes!=original.bytes or latest.exists!=original.exists: return {"ok":false,"message":"保护期间原文件发生变化，已停止替换，请重新检查。"}
	if not _atomic_write(path,bytes): return {"ok":false,"message":"写入恢复结果失败；原文件和已保存的副本仍保留，请修复空间与权限后重试。"}
	_recovery.erase(path)
	return {"ok":true,"archive":archive,"temporary_archive":temporary_archive,"message":"已恢复备份" if choice=="backup" else "已明确开始新游戏"}


## A blocked load returns only a placeholder. Callers must show recovery before
## entering gameplay; every save path is also guarded against replacing it.
static func load_or_new(path: String = SAVE_PATH, now: float = -1.0) -> GameState:
	if now < 0.0: now = Time.get_unix_time_from_system()
	var current := _read_checked(path)
	if not current.exists and not _read_checked(path+".bak").exists and not _read_checked(path+".tmp").exists and not needs_recovery(path):
		var fresh := GameState.new_game()
		fresh.settled_at = now
		return fresh
	if not current.ok:
		_recovery[path]=current
		return GameState.new_game()
	_recovery.erase(path)
	var state := GameState.from_dict(migrate(current.data))
	OfflineGrowth.settle(state, now)
	return state


## selftest 用：临时替换存档路径做往返，不碰真实存档。
static func _write_for_test(data: Dictionary, path: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(data))
