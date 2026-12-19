## Home navigation. Economy and save changes remain in PondMarket.
class_name BackyardView
extends PanelContainer
signal pond_entered(pond_id: String)
signal fishing_requested()
signal codex_requested()          # 图鉴入口（docs/33）：面板本体在 main 侧挂接
signal shop_requested()
signal warehouse_requested()
signal close_requested()
signal transaction_completed(report: Dictionary)
signal destruction_requested(pond_id: String)
var state: GameState
var can_leave := false
var _grid: GridContainer
var _scroll: ScrollContainer
var _layout_queued := false
var _gold: Label
var _notice: Label
var _leave: Button
var _dialog: ConfirmationDialog
var _destroy_pond_id := ""
var _last_gold := 0.0     # 事务飘字基准（docs/32 阶段4）
var _busy := false
var _processing: Window
var _processing_status: Label
var _processing_progress: ProgressBar

func setup(p_state: GameState, font: SystemFont) -> void:
	state = p_state
	theme = PondUI.make_theme(font)

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_theme_stylebox_override("panel", PondUI.panel(UIPalette.BG, 0, 0))
	InkSurface.apply(self)
	var margin := MarginContainer.new()
	for side in ["left", "right"]: margin.add_theme_constant_override("margin_"+side, 42)
	for side in ["top", "bottom"]: margin.add_theme_constant_override("margin_"+side, 24)
	add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 16)
	margin.add_child(column)
	# Keep navigation together; wrap the groups instead of widening the page.
	var header := HFlowContainer.new()
	header.add_theme_constant_override("h_separation", 18)
	header.add_theme_constant_override("v_separation", 10)
	column.add_child(header)
	var brand := HBoxContainer.new()
	brand.add_theme_constant_override("separation",18)
	brand.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	header.add_child(brand)
	brand.add_child(PondUI.heading("摸鱼塘", 32))
	brand.add_child(PondUI.label("一方小院 · 半日闲情", 14, PondUI.MUTED))
	var gold_box := HBoxContainer.new()
	gold_box.add_theme_constant_override("separation", 6)
	gold_box.add_child(PondIcon.new("coin", 20.0))
	_gold = PondUI.label("",18)
	gold_box.add_child(_gold)
	header.add_child(gold_box)
	var navigation := HBoxContainer.new()
	navigation.add_theme_constant_override("separation",18)
	header.add_child(navigation)
	var shop := _card_button("商店",true)
	shop.pressed.connect(func(): shop_requested.emit())
	navigation.add_child(shop)
	var warehouse := _card_button("我的仓库",true)
	warehouse.pressed.connect(func(): warehouse_requested.emit())
	navigation.add_child(warehouse)
	var codex := _card_button("图鉴", true)
	codex.tooltip_text = "收录图鉴：物种与稀有花色"
	codex.pressed.connect(func(): codex_requested.emit())
	navigation.add_child(codex)
	_leave = _card_button("返回池塘  →",true)
	_leave.pressed.connect(func(): close_requested.emit())
	navigation.add_child(_leave)
	column.add_child(HSeparator.new())
	var intro := HBoxContainer.new()
	column.add_child(intro)
	var words := VBoxContainer.new()
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	intro.add_child(words)
	words.add_child(PondUI.heading("我的后院",26))
	words.add_child(PondUI.label("养几尾鱼，等一池春水。",14,PondUI.MUTED))
	intro.add_child(PondUI.label("养鱼 · 扩建 · 垂钓",14,PondUI.MUTED))
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(_scroll)
	_grid = GridContainer.new()
	# A single initial column prevents minimum widths from stretching the root
	# before the available scroll width and themed card sizes have settled.
	_grid.columns = 1
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.add_theme_constant_override("h_separation",16)
	_grid.add_theme_constant_override("v_separation",16)
	_scroll.add_child(_grid)
	_scroll.resized.connect(_queue_layout)
	_grid.minimum_size_changed.connect(_queue_layout)
	_notice = PondUI.label("进入池塘后按 Esc 呼出菜单，点击水面投喂。",14,PondUI.MUTED)
	_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_notice)
	_dialog = ConfirmationDialog.new()
	_dialog.title = "确认销毁"
	_dialog.ok_button_text = "销毁"
	_dialog.get_cancel_button().text = "取消"
	_dialog.confirmed.connect(_on_destroy_confirmed)
	_dialog.canceled.connect(func(): _destroy_pond_id="")
	add_child(_dialog)
	_processing = Window.new()
	_processing.title = "正在销毁池塘"
	_processing.transient = true
	_processing.exclusive = true
	_processing.unresizable = true
	_processing.size = Vector2i(420,150)
	_processing.visible = false
	_processing.theme = theme
	add_child(_processing)
	var processing_panel := PanelContainer.new()
	processing_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	processing_panel.add_theme_stylebox_override("panel",PondUI.panel(UIPalette.CARD,16,20))
	_processing.add_child(processing_panel)
	var processing_box := VBoxContainer.new()
	processing_box.add_theme_constant_override("separation",12)
	processing_panel.add_child(processing_box)
	_processing_status = PondUI.label("正在处理池塘…",18)
	processing_box.add_child(_processing_status)
	_processing_progress = ProgressBar.new()
	_processing_progress.max_value = 3
	_processing_progress.show_percentage = false
	_processing_progress.custom_minimum_size.y = 12
	processing_box.add_child(_processing_progress)
	processing_box.add_child(PondUI.label("完成后将自动返回后院。",14,PondUI.MUTED))

func open() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	visible = true
	rebuild()

func close() -> void:
	if _busy: return
	visible = false

func is_busy() -> bool:
	return _busy

func begin_destruction() -> void:
	_busy = true
	_dialog.hide()
	set_destruction_progress(0,"正在处理池塘…")
	_processing.popup_centered()

func set_destruction_progress(step: int, message: String) -> void:
	_processing_progress.value = step
	_processing_status.text = message

func end_destruction(report: Dictionary) -> void:
	set_destruction_progress(3,"处理完成")
	_finish(report,false)
	_processing.hide()
	_busy = false

func is_open() -> bool:
	return visible

func rebuild() -> void:
	if state == null or _grid == null: return
	_last_gold = state.gold
	for child in _grid.get_children():
		_grid.remove_child(child)
		child.queue_free()
	_gold.text = "金币  %.1f" % state.gold
	_leave.visible = can_leave and not state.ponds.is_empty()
	for slot_id in visible_slot_ids(): _grid.add_child(_make_card(str(slot_id)))
	_grid.add_child(_make_fishing_card())
	_queue_layout()

func _queue_layout() -> void:
	if _layout_queued: return
	_layout_queued=true
	_update_columns.call_deferred()

func _update_columns() -> void:
	_layout_queued=false
	if _grid==null or _scroll==null: return
	var card_width := 1.0
	for card in _grid.get_children():
		card_width=maxf(card_width,(card as Control).get_combined_minimum_size().x)
	var gap := _grid.get_theme_constant("h_separation")
	# Reserve the vertical scrollbar even before it becomes visible, so adding
	# more pond slots cannot push the last column underneath it.
	var available := _scroll.size.x-_scroll.get_v_scroll_bar().get_combined_minimum_size().x
	var columns := clampi(int(floor((available+gap)/(card_width+gap))),1,3)
	if _grid.columns!=columns: _grid.columns=columns

## All owned/open slots remain accessible, including gaps in legacy saves.
## Reveal the next three expansion choices regardless of the layout column count.
func visible_slot_ids() -> Array:
	var result: Array = []
	if state == null: return result
	var occupied: Dictionary = {}
	for pond in state.ponds: occupied[str(pond.slot_id)] = true
	var remaining := 3
	for value in PondSlotCodex.ids():
		var slot_id := str(value)
		var opened := occupied.has(slot_id) or state.unlocked_slots.has(slot_id) or str(PondSlotCodex.get_def(slot_id).get("unlock",{}).get("type","")) == "start"
		if opened:
			result.append(slot_id)
		elif remaining > 0:
			result.append(slot_id)
			remaining -= 1
	return result

func _card_box(color: Color = UIPalette.CARD) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(0,218)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", PondUI.panel(color,16,12))
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation",8)
	panel.add_child(box)
	return box

func _make_card(slot_id: String) -> Control:
	var slot := PondSlotCodex.get_def(slot_id)
	var pond := _pond_on_slot(slot_id)
	var locked := pond == null and not state.unlocked_slots.has(slot_id) and str(slot.get("unlock",{}).get("type","")) != "start"
	var box := _card_box(UIPalette.CARD_DIM if locked else UIPalette.CARD)
	var panel := box.get_parent() as PanelContainer
	var number := PondSlotCodex.ids().find(slot_id)+1
	var row := HBoxContainer.new()
	box.add_child(row)
	var title := PondUI.heading("%02d  ·  %s" % [number, str(PondTypeCodex.get_def(pond.type_id).get("title","池塘")) if pond != null else "待辟新塘" if locked else "空闲塘位"],21)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(title)
	row.add_child(PondUI.label("已建成" if pond != null else "未解锁" if locked else "可建造",12,PondUI.MUTED))
	var art := PondCardArt.new()
	art.custom_minimum_size.y = 77
	art.size_flags_vertical = Control.SIZE_EXPAND_FILL
	art.variant = number
	if pond != null:
		art.variant = pond.ensure_landscape_seed()
		art.kind = str(PondTypeCodex.get_def(pond.type_id).get("environment_id","garden"))
		art.mode = "built"
	else:
		art.kind = "wild"
		art.mode = "locked" if locked else "empty"
	box.add_child(art)
	var info := PondUI.label("",14,PondUI.MUTED)
	box.add_child(info)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation",8)
	box.add_child(actions)
	if pond != null:
		info.text = "%d / %d 尾游鱼    ·    %s" % [pond.individuals.size(),pond.capacity(),"有野生鱼到访" if not pond.pending_visit.is_empty() else "待你照料"]
		var enter := _card_button("进入池塘  →",true)
		enter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		PondUI.primary(enter)
		enter.pressed.connect(func(): pond_entered.emit(str(pond.id)))
		actions.add_child(enter)
		var destroy := _card_button("销毁…",true)
		destroy.tooltip_text = "清空池塘后可销毁，腾出塘位"
		destroy.pressed.connect(_on_destroy_pressed.bind(str(pond.id)))
		actions.add_child(destroy)
		panel.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		panel.gui_input.connect(func(ev: InputEvent):
			if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT: pond_entered.emit(str(pond.id)))
	elif locked:
		var price := float(slot.get("unlock",{}).get("price",0.0))
		info.text = "留一片空地，添一方新景。"
		var unlock := _card_button("扩建塘位   ·   %.0f 金币" % price,state.gold >= price)
		unlock.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		unlock.tooltip_text = "还需 %.0f 金币" % maxf(price-state.gold,0.0)
		unlock.pressed.connect(_run_unlock.bind(slot_id))
		actions.add_child(unlock)
	else:
		info.text = "先选类型再建造，每口塘都有独立的岸线与池底。"
		info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		var choices := GridContainer.new()
		choices.columns = 2
		choices.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		choices.add_theme_constant_override("h_separation",8)
		choices.add_theme_constant_override("v_separation",6)
		actions.add_child(choices)
		for type_id in PondTypeCodex.ids():
			var pt := PondTypeCodex.get_def(str(type_id))
			var available := PondMarket.progress_unlocked(state, pt)
			var price := float(pt.get("purchase", {}).get("price", 0.0))
			var tname := str(pt.get("title", type_id))
			var req := PondMarket.progress_requirement_text(pt,state)
			var build := _card_button("建造%s\n%.0f 金币 · %d 尾" % [tname,price,int(pt.get("capacity",0))] if available else "%s\n%s" % [tname, req], available and state.gold >= price)
			build.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			build.tooltip_text = ("%s · 容纳 %d 尾鱼 · %.0f 金币\n%s\n建造后主题固定，自动形成独立景观。" % [tname,int(pt.get("capacity",0)),price,str(pt.get("description","每口塘都有独立的岸线与池底。"))]) if available else "%s\n建造需 %.0f 金币；还差 %d 种图鉴收录。" % [req,price,maxi(0,int(pt.get("unlock",{}).get("threshold",0))-state.codex_species.size())]
			if available and state.gold < price: build.tooltip_text += "\n还需 %.0f 金币" % (price-state.gold)
			build.pressed.connect(_run_build.bind(str(type_id),slot_id))
			choices.add_child(build)
	_attach_hover(panel)
	return panel

func _make_fishing_card() -> Control:
	var box := _card_box(UIPalette.CARD_WATER)
	box.add_child(PondUI.heading("去水边坐坐",23))
	var art := PondCardArt.new()
	art.kind = "fishing"
	art.variant = 11
	art.custom_minimum_size.y = 77
	art.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(art)
	box.add_child(PondUI.label("一竿风月，等一尾惊喜。",14,PondUI.MUTED))
	var button := _card_button("出门钓鱼  →",true)
	PondUI.primary(button)
	button.pressed.connect(func(): fishing_requested.emit())
	box.add_child(button)
	_attach_hover(box.get_parent() as PanelContainer)
	return box.get_parent()

func _card_button(text: String, enabled: bool) -> Button:
	var button := Button.new()
	button.text = text
	InkIcons.apply(button, InkIcons.for_action(text))
	button.disabled = not enabled
	button.add_theme_font_size_override("font_size",14)
	button.custom_minimum_size.y = 38
	return button

## 悬停动效（docs/32 阶段2）：微缩放 + 提亮，Tween 只在鼠标进出卡时触发；
## 后院关闭（含壁纸态）卡片不在屏，动效零开销。
func _attach_hover(card: PanelContainer) -> void:
	card.pivot_offset = card.size * 0.5
	card.resized.connect(func(): card.pivot_offset = card.size * 0.5)
	var lift := func(to_scale: Vector2, to_tint: Color):
		var tween := card.create_tween().set_parallel(true)
		tween.tween_property(card, "scale", to_scale, 0.14).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tween.tween_property(card, "modulate", to_tint, 0.14).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	card.mouse_entered.connect(func(): lift.call(Vector2.ONE * 1.02, Color(1.08, 1.08, 1.03)))
	card.mouse_exited.connect(func(): lift.call(Vector2.ONE, Color.WHITE))


func _pond_on_slot(slot_id: String) -> Pond:
	for pond in state.ponds:
		if pond is Pond and str(pond.slot_id) == slot_id:
			return pond
	return null


# ------------------------------------------------------------ 事务（sim 校验唯一出处）

func _run_unlock(slot_id: String) -> void:
	if _busy: return
	var report := PondMarket.unlock_pond_slot(state, slot_id)
	_finish(report)


func _run_build(type_id: String, slot_id: String) -> void:
	if _busy: return
	var report := PondMarket.buy_pond(state, type_id, slot_id)
	_finish(report)


func _on_destroy_pressed(pond_id: String) -> void:
	if _busy: return
	_destroy_pond_id = pond_id
	var pond := state.pond_by_id(pond_id)
	var pt := PondTypeCodex.get_def(str(pond.type_id)) if pond != null else {}
	_dialog.dialog_text = "销毁「%s」不可恢复，坑位释放且不返还金币。\n销毁前需清空塘内的鱼、待产鱼苗、到访与装饰。\n\n确定销毁吗？" % str(pt.get("title", "池塘"))
	_dialog.popup_centered()


func _on_destroy_confirmed() -> void:
	if _busy or _destroy_pond_id.is_empty():
		return
	var pond_id := _destroy_pond_id
	_destroy_pond_id = ""
	destruction_requested.emit(pond_id)


func _finish(report: Dictionary, notify_transaction: bool=true) -> void:
	_notice.text = str(report.get("message", ""))
	# 金币飘字：事务后与基准比对（docs/32 阶段4）
	if state != null and absf(state.gold - _last_gold) >= 0.05:
		var delta := state.gold - _last_gold
		FloatText.spawn(_gold.get_parent(),
			("+%.0f" if delta > 0.0 else "-%.0f") % absf(delta),
			UIPalette.ACCENT if delta > 0.0 else UIPalette.DANGER,
			Vector2(_gold.get_parent().size.x, -10.0))
	if notify_transaction and bool(report.get("ok", false)):
		transaction_completed.emit(report)
	_notice.text = str(report.get("message", ""))
	rebuild()
