## Explicit Apply is the only entry point that changes the startup registration.
class_name PondStartupSettings
extends ConfirmationDialog
const Service = preload("res://view/startup_service.gd")
var service: Service=Service.new()
var preferences: Dictionary
var persist: Callable
var picker: OptionButton
var saved_label: Label
var actual_label: Label
var notice: Label
var _applying := false

func setup(prefs: Dictionary, save_callback: Callable, font: Font) -> void:
	preferences=prefs
	persist=save_callback
	title="启动"
	ok_button_text="应用启动设置"
	get_cancel_button().text="关闭"
	dialog_hide_on_ok=false
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation",12)
	add_child(box)
	var lead := Label.new()
	lead.text="Windows 登录后启动摸鱼池（仅当前用户）"
	box.add_child(lead)
	picker=OptionButton.new()
	for choice in Service.TITLES: picker.add_item(choice)
	box.add_child(picker)
	saved_label=Label.new()
	actual_label=Label.new()
	notice=Label.new()
	for label in [saved_label,actual_label,notice]:
		label.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
		label.custom_minimum_size.x=560
		if font!=null: label.add_theme_font_override("font",font)
		box.add_child(label)
	var detail := Label.new()
	detail.text="壁纸启动沿用上次池塘、显示器和画面配置；失败回到普通窗口并说明原因。\n只在点击“应用启动设置”时修改登记。关闭、Esc 或取消选择不会应用。\n登记不代表 Windows 已允许启动；任务管理器可能禁用或延迟启动。"
	detail.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	detail.custom_minimum_size.x=560
	box.add_child(detail)
	add_button("刷新本机登记",true,"refresh")
	custom_action.connect(func(action: StringName):
		if action=="refresh" and not _applying: _refresh_actual())
	confirmed.connect(_apply)
	visibility_changed.connect(func():
		if visible:
			picker.select(Service.MODES.find(Service.preferred_mode(preferences)))
			notice.text=""
			_refresh_actual())

func open() -> void:
	popup_centered(Vector2i(620,390))

func _refresh_actual() -> void:
	saved_label.text="游戏保存偏好："+Service.title(Service.preferred_mode(preferences))
	var actual: Dictionary=service.inspect()
	if bool(actual.get("ok",false)):
		actual_label.text="本机登记（已读取）："+Service.title(str(actual.get("mode","unknown")))
	else:
		actual_label.text="本机登记：无法确认。"+str(actual.get("reason",""))
	get_ok_button().disabled=not service.available() or _applying

func _apply() -> void:
	if _applying: return
	_applying=true
	get_ok_button().disabled=true
	var result: Dictionary=service.apply(str(Service.MODES[picker.selected]),preferences,persist)
	notice.text=str(result.get("reason","未返回结果。"))
	_applying=false
	_refresh_actual()
