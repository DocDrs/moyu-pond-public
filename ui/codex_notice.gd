## Passive toast shared by pond/backyard and fishing; every Control ignores input.
class_name CodexNotice
extends CanvasLayer
signal discovery_shown(entries: Array)
var tracker := CodexDiscoveries.new()
var _pending: Array[Dictionary]=[]
var _panel: PanelContainer
var _detail: Label
var _tween: Tween

func _ready() -> void:
	layer=60
	_panel=PanelContainer.new()
	_panel.mouse_filter=Control.MOUSE_FILTER_IGNORE
	_panel.add_theme_stylebox_override("panel",UIPalette.panel_box(UIPalette.PANEL,14,10))
	add_child(_panel)
	var box := VBoxContainer.new()
	box.mouse_filter=Control.MOUSE_FILTER_IGNORE
	_panel.add_child(box)
	var heading := HBoxContainer.new()
	heading.mouse_filter=Control.MOUSE_FILTER_IGNORE
	box.add_child(heading)
	var icon := PondIcon.new("book",22,UIPalette.ACCENT)
	icon.mouse_filter=Control.MOUSE_FILTER_IGNORE
	heading.add_child(icon)
	var title := Label.new()
	title.text="图鉴新收录"
	title.mouse_filter=Control.MOUSE_FILTER_IGNORE
	title.add_theme_color_override("font_color",UIPalette.ACCENT)
	title.add_theme_font_size_override("font_size",17)
	heading.add_child(title)
	_detail=Label.new()
	_detail.mouse_filter=Control.MOUSE_FILTER_IGNORE
	_detail.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	_detail.add_theme_color_override("font_color",UIPalette.TEXT)
	_detail.add_theme_font_size_override("font_size",14)
	box.add_child(_detail)
	_panel.hide()
	get_viewport().size_changed.connect(_layout)
	_panel.resized.connect(_layout)
	_panel.minimum_size_changed.connect(_layout)
	_layout()

func observe(state: GameState, enabled: bool=true) -> void:
	_pending.append_array(tracker.poll(state,enabled))
	if not enabled:
		clear()
		return
	_show_next()

func clear() -> void:
	_pending.clear()
	if _tween!=null: _tween.kill()
	_tween=null
	if _panel!=null: _panel.hide()

func _layout() -> void:
	if _panel==null: return
	var extent := get_viewport().get_visible_rect().size
	_panel.size=Vector2(minf(460,maxf(0,extent.x-32)),_panel.get_combined_minimum_size().y)
	_panel.position=Vector2((extent.x-_panel.size.x)*.5,extent.y-_panel.size.y-24)

func _show_next() -> void:
	if _pending.is_empty() or _panel==null or (_tween!=null and _tween.is_running()): return
	var entries := _pending.duplicate(true)
	_pending.clear()
	var names: PackedStringArray=[]
	for entry in entries.slice(0,3):
		var category := "物种" if entry.kind=="species" else "装饰" if entry.kind=="decoration" else "花色"
		names.append(category+" · "+str(entry.title))
	_detail.text="　/　".join(names)
	if entries.size()>3: _detail.text+=" 等 %d 项"%entries.size()
	_panel.modulate.a=0
	_panel.show()
	_layout()
	_tween=create_tween()
	_tween.tween_property(_panel,"modulate:a",1.0,.18)
	_tween.tween_interval(3.0)
	_tween.tween_property(_panel,"modulate:a",0.0,.3)
	_tween.tween_callback(func():
		_panel.hide()
		_tween=null
		_show_next())
	discovery_shown.emit(entries)
