## Per-user startup registration. Saved preferences are never the OS truth.
class_name PondStartupService
extends RefCounted

const MODES := ["off", "window", "wallpaper"]
const TITLES := ["不自启", "普通窗口启动", "直接进入壁纸模式"]
var backend: Callable # Tests provide an in-memory backend; never a player preference.
var executable_path := OS.get_executable_path()
var helper_path := ""

func _init() -> void:
	helper_path=ProjectSettings.globalize_path("res://platform/windows/wallpaper/bin/MoyuWallpaperHost.exe")
	if helper_path.is_relative_path() or not FileAccess.file_exists(helper_path):
		helper_path=executable_path.get_base_dir().path_join("wallpaper/MoyuWallpaperHost.exe")

static func preferred_mode(preferences: Dictionary) -> String:
	var value: Variant=preferences.get("startup_mode","off")
	return str(value) if value is String and MODES.has(value) else "off"

static func title(mode: String) -> String:
	var index := MODES.find(mode)
	return str(TITLES[index]) if index>=0 else "未知"

func available() -> bool:
	return backend.is_valid() or (OS.get_name()=="Windows" and not OS.has_feature("editor"))

func inspect() -> Dictionary:
	return _request("inspect","off")

## Apply requires an explicit UI action. Loading a save or opening this panel
## never repairs/re-enables registration or writes any operating-system setting.
func apply(mode: String, preferences: Dictionary, persist: Callable) -> Dictionary:
	if not MODES.has(mode): return _error("未知的启动选项，未修改任何登记。")
	var previous := inspect()
	# A known own registration can be disabled even when unusable (e.g. too long).
	# Unknown/foreign entries still cannot be changed; the helper revalidates ownership.
	var can_disable := mode=="off" and bool(previous.get("registered",false)) and str(previous.get("mode","unknown")) in ["window","wallpaper"] and not bool(previous.get("conflict",false))
	if not bool(previous.get("ok",false)) and not can_disable: return previous
	if bool(previous.get("conflict",false)):
		return _error(str(previous.get("reason","同名登记不属于当前游戏副本，未修改。")))
	var changed := _request("apply",mode)
	if not bool(changed.get("ok",false)): return changed
	var actual := inspect()
	if not bool(actual.get("ok",false)) or str(actual.get("mode","unknown"))!=mode:
		return {"ok":false,"mode":actual.get("mode","unknown"),"registered":actual.get("registered",false),
			"reason":"登记操作已执行，但未能确认最终状态。请刷新后再检查。"+str(actual.get("reason","")),"uncertain":true}
	var had_preference := preferences.has("startup_mode")
	var old_preference: Variant=preferences.get("startup_mode")
	preferences["startup_mode"]=mode
	if not persist.is_valid() or not bool(persist.call()):
		if had_preference: preferences["startup_mode"]=old_preference
		else: preferences.erase("startup_mode")
		actual["ok"]=false
		actual["system_changed"]=str(previous.get("mode","unknown"))!=mode
		actual["reason"]="本机登记已核实为“%s”，但游戏偏好未能保存。请修复存档后再次应用；当前系统登记不会因关闭面板撤销。" % title(mode)
		return actual
	actual["reason"]="已核实本机登记为“%s”，并保存游戏偏好。Windows 是否允许运行还取决于任务管理器的启动应用设置。" % title(mode)
	return actual

func _request(action: String, mode: String) -> Dictionary:
	var reply: Variant=backend.call(action,mode,executable_path) if backend.is_valid() else _native_request(action,mode)
	if not reply is Dictionary: return _error("启动组件未返回有效状态，未确认成功。")
	if not reply.get("ok") is bool: return _error("启动组件返回格式错误，未确认成功。")
	if bool(reply.ok) and (not reply.get("registered") is bool or not MODES.has(reply.get("mode"))):
		return _error("启动组件返回的登记状态不完整，未确认成功。")
	if bool(reply.ok) and bool(reply.registered)!=(str(reply.mode)!="off"):
		return _error("启动组件返回的登记状态不一致，未确认成功。")
	return reply

func _native_request(action: String, mode: String) -> Dictionary:
	if not available(): return _error("仅 Windows 导出游戏支持开机启动；开发版和其他平台不会修改系统登记。")
	if not FileAccess.file_exists(helper_path): return _error("启动组件缺失，请使用带 wallpaper 文件夹的完整新版游戏包。")
	var response_path := OS.get_user_data_dir().path_join("startup-response-%d-%d.json" % [OS.get_process_id(),Time.get_ticks_usec()])
	var output: Array=[]
	# No shell: executable, action, game path, mode and reply path are separate argv.
	var code := OS.execute(helper_path,PackedStringArray(["--startup",action,executable_path,mode,response_path]),output,true,false)
	var parsed: Variant=null
	if FileAccess.file_exists(response_path):
		parsed=JSON.parse_string(FileAccess.get_file_as_string(response_path))
		DirAccess.remove_absolute(response_path)
	if FileAccess.file_exists(response_path+".tmp"): DirAccess.remove_absolute(response_path+".tmp")
	return interpret_response(code,parsed)

static func interpret_response(code: int, parsed: Variant) -> Dictionary:
	if parsed is Dictionary and parsed.get("ok") is bool:
		var report: Dictionary=parsed.duplicate(true)
		if code!=0:
			report["ok"]=false
			report["exit_code"]=code
			if bool(parsed.ok):
				report["uncertain"]=true
				report["reason"]="启动组件退出异常，实际状态需刷新核实。"+str(report.get("reason",""))
		return report
	if code!=0: return _error("启动登记失败（组件退出码 %d），实际状态未确认。请检查文件权限或完整游戏包。" % code)
	return _error("启动组件未返回有效结果，登记状态未确认。请刷新检查。")

static func _error(reason: String) -> Dictionary:
	return {"ok":false,"mode":"unknown","registered":false,"reason":reason}
