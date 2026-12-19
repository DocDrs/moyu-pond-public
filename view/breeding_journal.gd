class_name BreedingJournal
extends Control
signal completed(report: Dictionary)
signal source_pair_requested()
var state: GameState
var pond_id := ""
var _rows: VBoxContainer
var _notice: Label
var _timer := 0.0

func _ready() -> void:
	mouse_filter=Control.MOUSE_FILTER_STOP
	var shade := ColorRect.new()
	shade.color=Color(0.12,0.14,0.13,0.65)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(shade)
	var card := PanelContainer.new()
	card.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	card.offset_left=-370
	card.offset_right=370
	card.offset_top=-255
	card.offset_bottom=255
	card.add_theme_stylebox_override("panel",PondUI.panel(UIPalette.PAPER,20,6))
	add_child(card)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation",10)
	card.add_child(column)
	var header := HBoxContainer.new()
	column.add_child(header)
	var title := PondUI.heading("育种手记 · 第一尾丹顶组合",22)
	title.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	header.add_child(title)
	header.add_child(PondUI.action("返回配对",hide))
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical=Control.SIZE_EXPAND_FILL
	column.add_child(scroll)
	_rows=VBoxContainer.new()
	_rows.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	_rows.add_theme_constant_override("separation",12)
	scroll.add_child(_rows)
	_notice=PondUI.label("",13,UIPalette.WATER)
	_notice.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_notice)
	hide()

func open_for(game: GameState, id: String) -> void:
	state=game
	pond_id=id
	_notice.text=""
	rebuild()
	show()

func _text(parent: Node, text: String, color: Color=UIPalette.TEXT_MUTED) -> void:
	var label := PondUI.label(text,14,color)
	label.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(label)

func rebuild() -> void:
	for child in _rows.get_children():
		_rows.remove_child(child)
		child.queue_free()
	BreedingProgress.ensure(state)
	var progress := state.breeding_progress
	_text(_rows,"目标：亲自孵化一尾「三色块＋丹顶分布」锦鲤；不要求纯合。两条引种亲本分别提供一个目标性状，需由你选择并确认配对。",UIPalette.TEXT)
	_text(_rows,"累计繁殖 %d 窝 · 开始养锦鲤后经过 %.1f 天。离线照常累计，不必连续登录。" % [int(progress.broods),float(progress.hours)/24.0])
	if progress.legacy_ready: _text(_rows,"旧存档已有两条成年锦鲤，两项引种直接开放。",UIPalette.WATER)
	for stage in BreedingProgress.stages():
		var tile := PanelContainer.new()
		tile.add_theme_stylebox_override("panel",PondUI.panel(UIPalette.CARD,10,4))
		_rows.add_child(tile)
		var column := VBoxContainer.new()
		tile.add_child(column)
		column.add_child(PondUI.heading(str(stage.title),17))
		_text(column,"累计成功繁殖 %d 窝，或经过 %d 天。首次免费领取单目标座纯合成鱼。" % [int(stage.broods),int(float(stage.hours)/24)])
		var claimed: Dictionary=progress.claims.get(str(stage.id),{})
		if claimed.is_empty():
			var button := PondUI.action("领取成年亲本" if BreedingProgress.ready(state,stage) else "未达成 · 进度持续保留",_claim.bind(str(stage.id),false))
			button.disabled=not BreedingProgress.ready(state,stage)
			column.add_child(button)
		else:
			var fish := BreedingProgress.find_fish(state,str(claimed.uid))
			_text(column,"已领取 #%s · %s" % [str(claimed.uid).trim_prefix("fish_"),"共享仓库，需先入塘" if PondMarket.stored_fish(state,str(claimed.uid))!=null else "在塘中，可选用" if fish!=null else "已出售或不在库中"],UIPalette.WATER)
			if fish==null:
				var cost := PondMarket.seed_price(str(BreedingProgress.config().species))
				var button := PondUI.action("补充幼苗 · %.0f 金币（需养大）" % cost,_claim.bind(str(stage.id),true))
				button.disabled=state.gold<cost
				column.add_child(button)
	var pair := BreedingProgress.source_pair(state,pond_id)
	var select := PondUI.action("选用两条引种亲本，查看概率",func():
		hide()
		source_pair_requested.emit())
	select.disabled=pair.is_empty()
	select.tooltip_text="两条亲本需先放入同一口生产塘；本操作只选择亲本，繁殖仍需手动确认。"
	_rows.add_child(select)
	if not str(progress.completed_uid).is_empty():
		_text(_rows,"已达成：孵化出 #%s。接下来可选两尾同组合后代继续配对，向目标两座纯合选育；逐座详情可比较基因。" % str(progress.completed_uid).trim_prefix("fish_"),UIPalette.WATER)
	else:
		_text(_rows,"选用引种亲本可显著缩短首次组合等待；本窝基因在确认时固定，再等%.0f小时孵化。实际概率请看配对预览。" % Economy.val("breeding","hatch_hours",24))
	_text(_rows,"首次引种配对可抵扣超过第6天后的等待，最多%.0f小时；实际用时显示在配对预览，抵扣只用一次。" % float(BreedingProgress.config().get("first_hatch_credit_hours",0)))
	_text(_rows,"满塘时亲本收入共享仓库。首次成年奖励每项仅一次；后续补充为付费幼苗。组合品相保留，出售时组合加分按%.0f%%折算。" % (100*Economy.val("price","combo_bonus_weight",1)))

func _claim(id: String, replacement: bool) -> void:
	var report := BreedingProgress.claim(state,id,pond_id,replacement)
	completed.emit(report)
	_notice.text=str(report.message)
	rebuild()

func _process(delta: float) -> void:
	if state==null or not is_visible_in_tree(): return
	_timer+=delta
	if _timer>=30:
		_timer=0
		rebuild()

func _unhandled_key_input(event: InputEvent) -> void:
	if is_visible_in_tree() and event.is_action_pressed("ui_cancel"):
		hide()
		get_viewport().set_input_as_handled()
