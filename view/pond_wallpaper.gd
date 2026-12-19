## One simulation process; a Win32-only bridge owns desktop parenting and tray.
class_name PondWallpaper
extends Node
enum Mode { WINDOW, ENTERING, WALLPAPER, LEAVING, RECOVERING }
var mode := Mode.WINDOW
var main: Control
var dialog: ConfirmationDialog
var failure_dialog: AcceptDialog
var screen_picker: OptionButton
var tier_picker: OptionButton
var frame_picker: OptionButton
var clock_toggle: CheckButton
var clock_label: Label
var status: Dictionary = {}
var bridge_path := ""
var channel := ""
var helper_pid := -1
var _command_id := 0
var _revision := -1
var _event_offset := 0
var _timer := 0.0
var _timeout := 0.0
var _saved: Dictionary = {}
var _pending: Dictionary = {}
var _recovery_pid := -1
var _failure_reason := ""
var force_failure := false # Test-only fault injection; not a player preference.
var force_ignore_cover := false # Diagnostic-only: never enabled by normal UI.
var _frame_sender := WallpaperFrameSender.new()

func setup(scene: Control, font: Font) -> void:
	main=scene
	bridge_path=ProjectSettings.globalize_path("res://platform/windows/wallpaper/bin/MoyuWallpaperHost.exe")
	# 导出态（内嵌 PCK）globalize_path 返回 CWD 相关的相对路径（探针实测），
	# 相对命中只是在开发目录启动时的巧合；壁纸桥接只认 exe 旁 wallpaper/ 磁盘文件。
	if bridge_path.is_relative_path() or not FileAccess.file_exists(bridge_path):
		bridge_path=OS.get_executable_path().get_base_dir().path_join("wallpaper/MoyuWallpaperHost.exe")
	var layer := CanvasLayer.new()
	layer.layer=45
	add_child(layer)
	dialog=ConfirmationDialog.new()
	dialog.title="设为桌面壁纸"
	dialog.ok_button_text="进入壁纸模式"
	dialog.get_cancel_button().text="取消"
	dialog.theme=PondUI.make_theme(font)
	dialog.theme.set_stylebox("panel","AcceptDialog",PondUI.panel(PondUI.PAPER,16,0))
	var window_border := PondUI.panel(PondUI.PAPER,16,0)
	window_border.content_margin_top=36
	window_border.expand_margin_top=30
	window_border.expand_margin_left=8
	window_border.expand_margin_right=8
	window_border.expand_margin_bottom=8
	dialog.theme.set_stylebox("embedded_border","Window",window_border)
	dialog.theme.set_color("title_color","Window",PondUI.INK)
	dialog.theme.set_color("title_outline_modulate","Window",Color.TRANSPARENT)
	layer.add_child(dialog)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation",14)
	dialog.add_child(box)
	box.add_child(PondUI.label("这口池塘会显示在桌面图标后方。",18))
	box.add_child(PondUI.label("双击系统托盘图标或按 Ctrl + Alt + P 返回管理。",14,PondUI.MUTED))
	screen_picker=OptionButton.new()
	_refresh_screen_picker(0)
	box.add_child(screen_picker)
	tier_picker=OptionButton.new()
	for title in ["低画质 · 壁纸省电","中画质 · 均衡","高画质 · 完整"]: tier_picker.add_item(title)
	box.add_child(tier_picker)
	frame_picker=OptionButton.new()
	frame_picker.add_item("30 FPS · 推荐")
	frame_picker.add_item("60 FPS")
	box.add_child(frame_picker)
	clock_toggle=CheckButton.new()
	clock_toggle.text="显示时间和日期"
	box.add_child(clock_toggle)
	box.add_child(PondUI.label("左键空白水面免费观赏投喂，右键逗鱼；图标点击不投喂。\n观赏投喂不耗饵料、不增加营养或成长；养成投喂请返回普通窗口。\n被全屏窗口覆盖时暂停绘制，养成继续。",14,PondUI.MUTED))
	dialog.confirmed.connect(func(): enter())
	failure_dialog=AcceptDialog.new()
	failure_dialog.title="壁纸模式未能保持"
	failure_dialog.theme=dialog.theme
	failure_dialog.ok_button_text="查看壁纸设置"
	layer.add_child(failure_dialog)
	failure_dialog.confirmed.connect(open_settings)
	clock_label=Label.new()
	clock_label.add_theme_font_override("font",font)
	clock_label.add_theme_font_size_override("font_size",23)
	clock_label.add_theme_color_override("font_outline_color",Color(0.03,0.07,0.08,0.85))
	clock_label.add_theme_constant_override("outline_size",4)
	clock_label.mouse_filter=Control.MOUSE_FILTER_IGNORE
	clock_label.position=Vector2(30,28)
	clock_label.hide()
	layer.add_child(clock_label)

func is_active() -> bool:
	return mode!=Mode.WINDOW

func resume_saved() -> void:
	var pond_id := str(main.state.preferences.get("wallpaper_pond_id",""))
	if pond_id=="" or main.state.pond_by_id(pond_id)==null:
		_fail("尚未指定壁纸池塘，或该池塘已不存在。请进入池塘后重新设置。")
		return
	main._enter_pond(pond_id)
	open_settings()
	dialog.hide()
	enter()

func _refresh_screen_picker(preferred: int) -> void:
	screen_picker.clear()
	for i in DisplayServer.get_screen_count():
		var size := DisplayServer.screen_get_size(i)
		screen_picker.add_item("显示器 %d · %d × %d" % [i+1,size.x,size.y])
	if screen_picker.item_count>0:
		screen_picker.select(clampi(preferred,0,screen_picker.item_count-1))

func open_settings() -> void:
	if is_active(): return
	if main.pond==null:
		_fail("请先从后院进入一口池塘。")
		return
	var prefs: Dictionary=main.state.preferences
	_refresh_screen_picker(int(prefs.get("wallpaper_screen",get_window().current_screen)))
	tier_picker.select(maxi(0,PondPresentation.TIERS.keys().find(str(prefs.get("wallpaper_tier","low")))))
	frame_picker.select(1 if int(prefs.get("wallpaper_fps",30))==60 else 0)
	clock_toggle.button_pressed=bool(prefs.get("wallpaper_clock",false))
	dialog.popup_centered(Vector2i(660,370))

func enter() -> void:
	if is_active(): return
	if OS.get_name()!="Windows" or DisplayServer.get_name()=="headless" or get_window().is_embedded():
		_fail("当前窗口环境不支持Windows桌面挂靠，请从独立游戏窗口进入。")
		return
	if main.pond==null:
		_fail("尚未选择池塘。请先进入一个池塘，再设置桌面壁纸。")
		return
	if not FileAccess.file_exists(bridge_path):
		_fail("壁纸组件缺失：游戏 EXE 旁边需要 wallpaper 文件夹（含 MoyuWallpaperHost.exe），请使用完整分发包。")
		return
	# The display topology may have changed while this dialog was open.
	_refresh_screen_picker(screen_picker.selected)
	if screen_picker.item_count==0:
		_fail("没有可用显示器，请连接显示器后重新打开壁纸设置。")
		return
	_pending={"wallpaper_pond_id":main.pond.id,"wallpaper_screen":screen_picker.selected,"wallpaper_tier":PondPresentation.TIERS.keys()[maxi(0,tier_picker.selected)],"wallpaper_fps":60 if frame_picker.selected==1 else 30,"wallpaper_clock":clock_toggle.button_pressed}
	_saved={"tier":main.presentation.tier,"fps":main.presentation.fps,"size":get_window().size,"position":get_window().position,"mode":get_window().mode,"menu":main._pond_menu.visible,"aspect":get_window().content_scale_aspect,"canvas":get_viewport().canvas_transform,"scale_size":get_window().content_scale_size,"scale_mode":get_window().content_scale_mode,"water_size":main.WATER.size}
	mode=Mode.ENTERING
	if main._codex_notice!=null: main._codex_notice.observe(main.state,false)
	main.presentation.wallpaper_active=true
	main.presentation.set_minimized(false)
	main.close_backyard()
	main._close_pond_menu()
	main._management.hide()
	main._visit_dialog.hide()
	main.presentation.set_observing(true)
	main.get_node("Interface").hide()
	get_window().content_scale_aspect=Window.CONTENT_SCALE_ASPECT_EXPAND
	get_window().content_scale_mode=Window.CONTENT_SCALE_MODE_DISABLED
	get_window().content_scale_size=Vector2i.ZERO
	get_viewport().canvas_transform=Transform2D.IDENTITY
	main.presentation.apply_budget(str(_pending.wallpaper_tier),int(_pending.wallpaper_fps),false)
	dialog.hide()
	_timeout=0.0
	if not _start_bridge():
		_fail("桌面桥接程序无法启动。")
		return
	var pos := DisplayServer.screen_get_position(int(_pending.wallpaper_screen))
	var args := OS.get_cmdline_args() + OS.get_cmdline_user_args()
	_send({"op":"attach","screen":_pending.wallpaper_screen,"x":pos.x,"y":pos.y,"force_fail":force_failure,
		"force_bitmap_proxy":args.has("--wallpaper-bitmap"),"force_direct":args.has("--wallpaper-direct"),"test_ignore_cover":force_ignore_cover})

func _start_bridge() -> bool:
	if helper_pid>0 and OS.is_process_running(helper_pid): return true
	_cleanup_orphan_sessions()
	channel=ProjectSettings.globalize_path("user://wallpaper/session-%d-%d" % [OS.get_process_id(),Time.get_ticks_msec()])
	DirAccess.make_dir_recursive_absolute(channel)
	_command_id=0
	_revision=-1
	_event_offset=0
	var hwnd := DisplayServer.window_get_native_handle(DisplayServer.WINDOW_HANDLE)
	helper_pid=OS.create_process(bridge_path,PackedStringArray([str(hwnd),str(OS.get_process_id()),channel]))
	return helper_pid>0

func _send(command: Dictionary) -> void:
	_command_id+=1
	var base := channel.path_join("command-%08d" % _command_id)
	var f := FileAccess.open(base+".tmp",FileAccess.WRITE)
	if f==null:
		_fail("无法写入桌面控制请求。")
		return
	f.store_string(JSON.stringify(command))
	f.close()
	DirAccess.rename_absolute(base+".tmp",base+".json")

func restore() -> void:
	if not is_active(): return
	mode=Mode.LEAVING
	_timeout=0.0
	_send({"op":"restore"})

func _restore_view() -> void:
	_frame_sender.close()
	mode=Mode.WINDOW
	if main._codex_notice!=null: main._codex_notice.observe(main.state)
	main.presentation.wallpaper_active=false
	main.presentation.set_minimized(false)
	main.presentation.set_observing(false)
	main.get_node("Interface").show()
	if not _saved.is_empty():
		get_window().content_scale_mode=int(_saved.scale_mode)
		get_window().content_scale_size=_saved.scale_size
		get_window().content_scale_aspect=int(_saved.aspect)
		get_viewport().canvas_transform=_saved.canvas
		main.set_water_extent(_saved.water_size,false)
		main.presentation.apply_budget(str(_saved.tier),int(_saved.fps),false)
		get_window().mode=int(_saved.mode)
		if get_window().mode==Window.MODE_WINDOWED:
			get_window().size=_saved.size
			get_window().position=_saved.position
		if bool(_saved.menu): main._pond_menu.show()
	clock_label.hide()
	_saved.clear()
	shutdown()

func _fail(reason: String) -> void:
	if is_active():
		if mode==Mode.RECOVERING: return
		_failure_reason=reason
		mode=Mode.RECOVERING
		_timeout=0.0
		_recover_native()
		return
	_show_failure(reason)

func _show_failure(reason: String) -> void:
	failure_dialog.dialog_text="桌面壁纸挂靠失败，已恢复普通窗口。\n\n"+reason
	failure_dialog.popup_centered(Vector2i(620,200))

func _recover_native() -> void:
	if helper_pid>0 and OS.is_process_running(helper_pid): OS.kill(helper_pid)
	helper_pid=-1
	if channel!="" and FileAccess.file_exists(channel.path_join("snapshot.json")):
		var hwnd := DisplayServer.window_get_native_handle(DisplayServer.WINDOW_HANDLE)
		# Win32 parenting sends synchronous messages to the game's thread.
		# Never block that thread with OS.execute or a waiting sleep here.
		_recovery_pid=OS.create_process(bridge_path,PackedStringArray([str(hwnd),str(OS.get_process_id()),channel,"--restore-once"]))

func _process(delta: float) -> void:
	if mode == Mode.WALLPAPER:
		var endpoint: Variant = status.get("frame_endpoint")
		_frame_sender.update(endpoint if endpoint is Dictionary else {}, get_viewport(), main.presentation.minimized)
		if not _frame_sender.last_error.is_empty():
			_fail(_frame_sender.last_error)
			return
	_timer+=delta
	if _timer<0.1: return
	var elapsed := _timer
	_timer=0.0
	if not is_active(): return
	_timeout+=elapsed
	if mode==Mode.RECOVERING:
		if _recovery_pid>0 and OS.is_process_running(_recovery_pid) and _timeout<5.0: return
		if _recovery_pid>0 and OS.is_process_running(_recovery_pid):
			OS.kill(_recovery_pid)
			_failure_reason+="（原生恢复超时）"
		_recovery_pid=-1
		_restore_view()
		_show_failure(_failure_reason)
		return
	if helper_pid<=0 or not OS.is_process_running(helper_pid):
		_fail("桌面桥接程序已停止。")
		return
	if (mode==Mode.ENTERING or mode==Mode.LEAVING) and _timeout>6.0:
		_fail("桌面切换超时。")
		return
	var f := FileAccess.open(channel.path_join("status.json"),FileAccess.READ)
	if f!=null:
		var data: Variant=JSON.parse_string(f.get_as_text())
		if data is Dictionary and int(data.get("revision",-1))>_revision:
			status=data
			_revision=int(data.revision)
			if str(data.phase)=="error":
				_fail(str(data.error))
				return
			if bool(data.attached):
				if mode==Mode.ENTERING:
					mode=Mode.WALLPAPER
					main.state.preferences.merge(_pending,true)
					if main.persistence_enabled: SaveManager.save(main.state)
				main.presentation.set_minimized(bool(data.covered))
			elif mode==Mode.WALLPAPER or mode==Mode.LEAVING:
				_restore_view()
				return
	if mode!=Mode.WALLPAPER: return
	_fit_canvas()
	clock_label.visible=bool(_pending.get("wallpaper_clock",false))
	if clock_label.visible:
		var now := Time.get_datetime_dict_from_system()
		clock_label.text="%02d:%02d\n%d年%d月%d日" % [now.hour,now.minute,now.year,now.month,now.day]
	_read_events()

func _read_events() -> void:
	var f := FileAccess.open(channel.path_join("events.ndjson"),FileAccess.READ)
	if f==null: return
	f.seek(_event_offset)
	while f.get_position()<f.get_length():
		var start := f.get_position()
		var line := f.get_line()
		var end := f.get_position()
		f.seek(end-1)
		if f.get_8()!=10:
			f.seek(start)
			break # Writer has not finished this record; retry on the next poll.
		f.seek(end)
		var event: Variant=JSON.parse_string(line)
		if event is Dictionary: _desktop_event(event)
	_event_offset=f.get_position()

func _fit_canvas() -> void:
	get_viewport().canvas_transform=Transform2D.IDENTITY
	# During native restore WM_SIZE arrives before the final detached status.
	# Keep the current world stable until the bridge completes that transition.
	var extent := Vector2(float(status.get("width",get_window().size.x)),float(status.get("height",get_window().size.y)))
	main.set_water_extent(extent,true)

func _desktop_event(event: Dictionary) -> void:
	if mode!=Mode.WALLPAPER or main.presentation.minimized: return
	var size := Vector2(float(status.get("width",0)),float(status.get("height",0)))
	if size.x<=0 or size.y<=0: return
	# Wallpaper world units are physical monitor pixels; there is no design-canvas zoom.
	var point: Vector2=Vector2(float(event.get("x",0)),float(event.get("y",0)))-main.WATER.position
	if not PondLandscape.is_water(point,main.WATER.size): return
	if str(event.get("type",""))=="feed": main._try_feed(point)
	elif str(event.get("type",""))=="poke":
		main.school.startle_at(point)
		main._add_ripple(point)

## IPC 会话目录（user://wallpaper/session-<pid>-<msec>）：
## ① 启动桥接前清理孤儿目录（残留 PID 已死的会话，含上次崩溃残留）；
## ② 自己退出时尽力删除；桥接尚在写导致删不掉的，留待下次孤儿清理兜底。
func _cleanup_orphan_sessions() -> void:
	var root := ProjectSettings.globalize_path("user://wallpaper")
	if not DirAccess.dir_exists_absolute(root): return
	var dir := DirAccess.open(root)
	if dir==null: return
	dir.list_dir_begin()
	var name := dir.get_next()
	while name!="":
		if dir.current_is_dir() and name.begins_with("session-"):
			var parts := name.split("-")
			var pid := int(parts[1]) if parts.size()>1 else -1
			if pid>0 and pid!=OS.get_process_id() and not OS.is_process_running(pid):
				_remove_tree_recursive(root.path_join(name))
		name=dir.get_next()
	dir.list_dir_end()

func _remove_tree_recursive(path: String) -> void:
	var dir := DirAccess.open(path)
	if dir==null:
		return
	dir.list_dir_begin()
	var name := dir.get_next()
	while name!="":
		var full := dir.get_current_dir().path_join(name)
		if dir.current_is_dir(): _remove_tree_recursive(full)
		else: DirAccess.remove_absolute(full)
		name=dir.get_next()
	dir.list_dir_end()
	DirAccess.remove_absolute(path)

func _remove_channel() -> void:
	if channel=="": return
	_remove_tree_recursive(channel)
	channel=""

func shutdown() -> void:
	_frame_sender.close()
	if helper_pid<=0:
		_remove_channel()
		return
	if OS.is_process_running(helper_pid):
		_send({"op":"shutdown"})
	helper_pid=-1
	_remove_channel()
	RenderingServer.render_loop_enabled=true

func _exit_tree() -> void:
	shutdown()
