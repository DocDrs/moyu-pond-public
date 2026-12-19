## No gameplay or save writes are enabled until an explicit recovery succeeds.
class_name SaveRecoveryDialog
extends ConfirmationDialog
signal resolved()
signal exit_requested()
var save_path := SaveManager.SAVE_PATH
var _new_game: ConfirmationDialog
var _error := ""
var _busy := false

func _ready() -> void:
	size=Vector2i(720,420)
	var font := SystemFont.new()
	font.font_names=PackedStringArray(["Microsoft YaHei","SimHei","Noto Sans CJK SC"])
	theme=PondUI.make_theme(font)
	title="存档需要处理"
	ok_button_text="从可用备份恢复"
	get_cancel_button().text="退出并保留文件"
	dialog_hide_on_ok=false
	get_label().autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	get_label().custom_minimum_size.x=620
	confirmed.connect(func(): _apply("backup"))
	canceled.connect(func(): exit_requested.emit())
	add_button("重新检查文件",true,"recheck")
	add_button("开始新游戏…",true,"new")
	custom_action.connect(func(action: StringName):
		if _busy: return
		if action=="recheck":
			if SaveManager.recheck_recovery(save_path):
				_busy=true
				resolved.emit()
			else:
				_error="文件仍无法使用，未进行任何覆盖。"
				_refresh()
		else: _new_game.popup_centered(Vector2i(580,220)))
	_new_game=ConfirmationDialog.new()
	_new_game.title="明确开始新游戏"
	_new_game.dialog_text="这会从初始池塘重新开始，不会合并旧进度。\n只有原文件副本保存并校验成功后才会替换主档；可用备份保留。\n如果保护或写入失败，将停留在恢复提示。"
	_new_game.ok_button_text="保护原档并开始"
	_new_game.get_cancel_button().text="返回恢复提示"
	_new_game.confirmed.connect(func(): _apply("new"))
	add_child(_new_game)
	_refresh()
	popup_centered.call_deferred(Vector2i(720,420))

func _refresh() -> void:
	var info := SaveManager.recovery_info(save_path)
	get_ok_button().disabled=not bool(info.backup_ok)
	dialog_text="当前存档无法使用：%s。\n尚未进入游戏，自动保存和退出保存均不会覆盖原文件。\n\n%s\n\n可以退出后检查文件，或先保护原档副本再明确开始新游戏。\n文件夹：%s\n保护副本将存入 save.json.recovery 文件夹。%s" % [info.reason,"检测到经过格式与字段校验的备份。可恢复到上次成功保存之前；之后的进度可能丢失。" if info.backup_ok else "没有可用备份。"+(" 现有备份也无法读取。" if info.backup_exists else ""),info.folder,"\n\n"+_error if not _error.is_empty() else ""]
	if info.temporary_exists: dialog_text+="\n另有临时文件，未视为可用备份；替换主档前也会先保护其副本。"

func _apply(choice: String) -> void:
	if _busy: return
	_busy=true
	var report := SaveManager.resolve_recovery(choice,save_path)
	if report.ok:
		hide()
		resolved.emit()
	else:
		_busy=false
		_error=str(report.message)
		_refresh()
