## Pond management: shared stock placement, per-fish care and sale confirmation.
class_name PondManagement
extends PanelContainer
signal transaction_completed(report: Dictionary)
signal shop_requested()

# 增益说明文案（view 侧映射：buff_tags 只住标记 id，数值住消费方效果表——05 §5）
const BUFF_TEXT := {
	"water_quality": "水质回升加速",
	"fishing_luck": "稀有鱼上钩率提升",
	"fertility_aura": "繁殖率提升",
	"wild_lure": "到访更频繁",
}
const DECO_ZONE_TEXT := {"shore": "岸上", "water": "塘内"}

var state: GameState
var pond_id := ""
var _summary: Label
var _notice: Label
var _tabs: TabContainer
var _shop_rows: VBoxContainer
var _fish_rows: VBoxContainer
var _deco_rows: VBoxContainer
var _sale_box: PanelContainer
var _sale_text: Label
var _pending_uid := ""
var _pending_price := 0.0
var _move_box: PanelContainer
var _move_text: Label
var _move_targets: HBoxContainer
var _pending_move_uid := ""
var _breeding: BreedingPanel
var _journal: BreedingJournal
var _last_gold := 0.0     # 事务飘字基准（docs/32 阶段4）
var portraits: SpeciesPortraits
var _hatch_button: Button
var _recent_hatches: Dictionary = {}
var _care_timer := 0.0

func _ready() -> void:
	position = Vector2(120,55)
	size = Vector2(1040,610)
	var background := StyleBoxFlat.new()
	background.bg_color = PondUI.PAPER
	background.border_color = PondUI.LINE
	background.set_border_width_all(1)
	background.set_corner_radius_all(10)
	background.content_margin_left = 22
	background.content_margin_right = 22
	background.content_margin_top = 18
	background.content_margin_bottom = 18
	add_theme_stylebox_override("panel",background)
	InkSurface.apply(self)
	if portraits == null:
		portraits = SpeciesPortraits.new()
		add_child(portraits)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation",12)
	add_child(column)
	var header := HBoxContainer.new()
	column.add_child(header)
	var title := PondUI.heading("鱼塘管理",24)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	var close := _button("返回池塘",func(): hide())
	header.add_child(close)
	var summary_row := HBoxContainer.new()
	summary_row.add_theme_constant_override("separation", 6)
	summary_row.add_child(PondIcon.new("coin", 16.0))
	_summary = Label.new()
	summary_row.add_child(_summary)
	var summary_space := Control.new()
	summary_space.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	summary_row.add_child(summary_space)
	_hatch_button=_button("查看新鱼",show_hatched_fish)
	_hatch_button.tooltip_text="切换到「我的鱼」，定位最近孵化的个体。"
	_hatch_button.hide()
	summary_row.add_child(_hatch_button)
	column.add_child(summary_row)
	_tabs = TabContainer.new()
	_tabs.tab_changed.connect(func(_index: int):
		cancel_sale()
		cancel_move())
	_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(_tabs)
	_shop_rows = _scroll_tab("仓库入塘")
	_fish_rows = _scroll_tab("我的鱼")
	_deco_rows = _scroll_tab("装饰")
	_breeding = BreedingPanel.new()
	_breeding.portraits = portraits
	_breeding.name = "配对繁殖"
	_tabs.add_child(_breeding)
	_breeding.completed.connect(_finish)
	_journal=BreedingJournal.new()
	add_child(_journal)
	_breeding.journal_requested.connect(func(): _journal.open_for(state,pond_id))
	_journal.completed.connect(_finish)
	_journal.source_pair_requested.connect(func():
		_show_notice("")
		_breeding.select_source_pair())
	for i in 4: _tabs.set_tab_icon(i, InkIcons.texture(["bag", "fish", "deco", "roe"][i], UIPalette.TEXT))
	_tabs.current_tab = 1
	_sale_box = PanelContainer.new()
	_sale_box.visible = false
	column.add_child(_sale_box)
	var sale_style := StyleBoxFlat.new()
	sale_style.bg_color = UIPalette.INSET
	sale_style.border_color = UIPalette.LINE
	sale_style.set_border_width_all(1)
	sale_style.set_corner_radius_all(8)
	sale_style.content_margin_left = 12
	sale_style.content_margin_right = 12
	sale_style.content_margin_top = 10
	sale_style.content_margin_bottom = 10
	_sale_box.add_theme_stylebox_override("panel",sale_style)
	var sale_column := VBoxContainer.new()
	_sale_box.add_child(sale_column)
	_sale_text = Label.new()
	_sale_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sale_column.add_child(_sale_text)
	var sale_actions := HBoxContainer.new()
	sale_column.add_child(sale_actions)
	sale_actions.add_child(_button("确认出售",_confirm_sale))
	sale_actions.add_child(_button("留下这条鱼",cancel_sale))
	_notice = Label.new()
	_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_notice)
	_move_box = PanelContainer.new()
	_move_box.visible = false
	column.add_child(_move_box)
	var move_style := StyleBoxFlat.new()
	move_style.bg_color = UIPalette.INSET
	move_style.border_color = UIPalette.LINE
	move_style.set_border_width_all(1)
	move_style.set_corner_radius_all(8)
	move_style.content_margin_left = 12
	move_style.content_margin_right = 12
	move_style.content_margin_top = 10
	move_style.content_margin_bottom = 10
	_move_box.add_theme_stylebox_override("panel",move_style)
	var move_column := VBoxContainer.new()
	_move_box.add_child(move_column)
	_move_text = Label.new()
	_move_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	move_column.add_child(_move_text)
	_move_targets = HBoxContainer.new()
	_move_targets.add_theme_constant_override("separation",8)
	move_column.add_child(_move_targets)
	move_column.add_child(_button("先不转移",cancel_move))
	visibility_changed.connect(func():
		if not visible:
			_journal.hide()
			cancel_sale()
			cancel_move())
	hide()

func _show_notice(message: String) -> void:
	_notice.text = message
	_notice.visible = not message.is_empty()

## Session-only hatch information: online and offline settlement use the same IDs.
func note_hatched(hatches: Dictionary) -> void:
	for id in hatches: _recent_hatches[str(id)]=(hatches[id] as Array).duplicate()
	_refresh_hatch_button()

func _recent_uids() -> Array:
	var result: Array=[]
	if state==null: return result
	for uid in _recent_hatches.get(pond_id,[]):
		if PondMarket.fish_by_id(state,pond_id,str(uid))!=null: result.append(str(uid))
	return result

func recent_hatch_count(game: GameState, id: String) -> int:
	var count := 0
	for uid in _recent_hatches.get(id,[]):
		if PondMarket.fish_by_id(game,id,str(uid))!=null: count+=1
	return count

func _refresh_hatch_button() -> void:
	if _hatch_button==null: return
	var count := _recent_uids().size()
	_hatch_button.visible=count>0
	_hatch_button.text="查看新鱼（%d）" % count

func show_hatched_fish() -> void:
	_tabs.current_tab=1
	# Recent hatch cards are first; scroll only on the player's explicit action.
	var scroll := _fish_rows.get_parent() as ScrollContainer
	scroll.set_deferred("scroll_vertical",0)

func _button(text: String, action: Callable) -> Button:
	var b := PondUI.action(text, action)
	b.custom_minimum_size.x = maxf(100, b.custom_minimum_size.x)
	return b

func _scroll_tab(title: String) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.name = title
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_tabs.add_child(scroll)
	var rows := VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation",10)
	scroll.add_child(rows)
	return rows

func open_for(p_state: GameState, p_pond_id: String) -> void:
	_journal.hide()
	state = p_state
	pond_id = p_pond_id
	_last_gold = state.gold
	cancel_sale()
	_show_notice("")
	rebuild()
	show()

func _clear(rows: VBoxContainer) -> void:
	for child in rows.get_children():
		rows.remove_child(child)
		child.queue_free()

func _row(rows: VBoxContainer, text: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation",12)
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	rows.add_child(row)
	return row

func _fish_card(rows: VBoxContainer, ind: Individual, display: bool = false) -> HBoxContainer:
	var card := PanelContainer.new()
	card.set_meta("fish_uid",ind.uid)
	card.add_theme_stylebox_override("panel", PondUI.panel(UIPalette.CARD, 12, 4))
	rows.add_child(card)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	card.add_child(row)
	var portrait := PondUI.fish_portrait(ind, portraits)
	portrait.custom_minimum_size = Vector2(160, 106)
	row.add_child(portrait)
	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 7)
	row.add_child(body)
	var top := HBoxContainer.new()
	body.add_child(top)
	var name_label := PondUI.heading(str(SpeciesCodex.get_def(ind.species_id).get("title", ind.species_id)), 21)
	top.add_child(name_label)
	top.add_child(PondUI.label("  #" + ind.uid.trim_prefix("fish_"), 12, UIPalette.TEXT_MUTED))
	if _recent_uids().has(ind.uid): top.add_child(PondUI.label("最近孵化",12,UIPalette.WATER))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(spacer)
	top.add_child(PondUI.label("品相 %.1f" % ind.score(), 14, UIPalette.WATER))
	var price: Label
	if not display:
		price=PondUI.label("  %.1f 金币" % GameState.sell_price(ind),16,UIPalette.GOLD)
		price.tooltip_text="座评分与成长决定售价；组合观赏加分按%.0f%%折算交易价值，品相展示保留完整加分。" % (100*Economy.val("price","combo_bonus_weight",1.0))
		top.add_child(price)
	var traits := PondUI.label(_appearance_text(ind), 13, UIPalette.TEXT_MUTED)
	traits.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	traits.tooltip_text = _appearance_text(ind)
	if ind.parents.size() == 2: traits.tooltip_text += "\n亲代 #%s × #%s" % [str(ind.parents[0]).trim_prefix("fish_"), str(ind.parents[1]).trim_prefix("fish_")]
	body.add_child(traits)
	var genes := FishGeneInfo.new()
	genes.individual=ind
	body.add_child(genes)
	var progress_row := HBoxContainer.new()
	body.add_child(progress_row)
	var care_pond: Pond=state.pond_by_id(pond_id) if rows==_fish_rows else null
	var stage := PondUI.label(_growth_text(ind,display,care_pond),12,UIPalette.TEXT_MUTED)
	stage.tooltip_text=BreedingGuidance.growth_tooltip(ind)
	progress_row.add_child(stage)
	var growth := ProgressBar.new()
	growth.value=(ind.growth if display else BreedingGuidance.maturity(ind))*100.0
	growth.show_percentage = false
	growth.custom_minimum_size = Vector2(110, 5)
	growth.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	progress_row.add_child(growth)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 8)
	body.add_child(actions)
	var live := {"individual":ind,"display":display,"pond":care_pond,"stage":stage,"growth":growth,"price":price,"retire":null,"has_hall":false}
	card.set_meta("live_card",live)
	actions.set_meta("live_card",live)
	return actions

func _growth_text(ind: Individual, display: bool, pond: Pond=null) -> String:
	return BreedingGuidance.growth_text(ind,pond,display)

func _process(delta: float) -> void:
	if state==null or not is_visible_in_tree(): return
	_care_timer+=delta
	if _care_timer<1.0: return
	_care_timer=0.0
	# Keep progress/current-stage text live without rebuilding cards or losing
	# scroll position, expanded genetics, focus, or a pending transaction.
	for rows in [_fish_rows,_shop_rows]:
		for card in rows.get_children():
			if not card.has_meta("live_card"): continue
			var live: Dictionary=card.get_meta("live_card")
			var ind: Individual=live.individual
			live.stage.text=_growth_text(ind,bool(live.display),live.pond)
			live.growth.value=(ind.growth if live.display else BreedingGuidance.maturity(ind))*100.0
			if live.price!=null: live.price.text="  %.1f 金币" % GameState.sell_price(ind)
			if live.retire!=null:
				live.retire.disabled=ind.stage()!="adult" or not bool(live.has_hall)
				live.retire.tooltip_text="荣誉塘只收成年鱼" if ind.stage()!="adult" else "还没有展示塘，先在后院购置一口展示塘·淡水馆" if not live.has_hall else "送入荣誉堂退休：不再成长、不可出售，可随时撤回"

func rebuild() -> void:
	if state == null: return
	_last_gold = state.gold
	var pond := state.pond_by_id(pond_id)
	if pond == null: return
	_refresh_hatch_button()
	var is_display := bool(PondTypeCodex.get_def(pond.type_id).get("display", false))
	# Shared stock can place eligible adults into a display pond too.
	_tabs.set_tab_disabled(0, false)
	_tabs.set_tab_disabled(2, is_display)
	_tabs.set_tab_disabled(3, is_display)
	if is_display and _tabs.current_tab > 1:
		_tabs.current_tab = 1
	if is_display:
		_summary.text = "荣誉堂  ·  零维护  ·  在册 %d / %d 位" % [pond.individuals.size(),pond.capacity()]
	else:
		_summary.text = "金币 %.1f  ·  鱼 %d / %d 条  ·  空位 %d" % [state.gold,pond.individuals.size(),pond.capacity(),pond.free_capacity()]
	_clear(_shop_rows)
	_clear(_fish_rows)
	_rebuild_shop_rows(pond)
	if pond.individuals.is_empty():
		var empty := _row(_fish_rows,"荣誉塘只接收成年鱼；幼苗需先在生产塘养成。" if is_display else "塘里还没有鱼，可从共享仓库放入，或去商店购买。")
		empty.add_child(_button("从仓库放鱼",func(): _tabs.current_tab=0))
		empty.add_child(_button("去商店买鱼",func(): shop_requested.emit()))
	var recent := _recent_uids()
	var fish_order: Array=[]
	for ind in pond.individuals:
		if recent.has(ind.uid): fish_order.append(ind)
	for ind in pond.individuals:
		if not recent.has(ind.uid): fish_order.append(ind)
	for ind in fish_order:
		if is_display:
			var row := _fish_card(_fish_rows, ind, true)
			row.add_child(_button("撤回…",request_recall.bind(ind.uid)))
			row.add_child(_button("收入仓库",_store_fish.bind(ind.uid)))
		else:
			var row := _fish_card(_fish_rows, ind)
			row.add_child(_button("出售…",request_sale.bind(ind.uid)))
			row.add_child(_button("转移…",request_move.bind(ind.uid)))
			row.add_child(_button("收入仓库",_store_fish.bind(ind.uid)))
			# 入册（docs/36 §6）：荣誉塘只收成年鱼；无展示塘时禁用并提示
			var retire := _button("入册…",request_retire.bind(ind.uid))
			var has_hall := false
			for p in state.ponds:
				if str(p.id) != pond_id and bool(PondTypeCodex.get_def(str(p.type_id)).get("display",false)):
					has_hall = true
					break
			if ind.stage() != "adult":
				retire.disabled = true
				retire.tooltip_text = "荣誉塘只收成年鱼"
			elif not has_hall:
				retire.disabled = true
				retire.tooltip_text = "还没有展示塘，先在后院购置一口展示塘·淡水馆"
			else:
				retire.tooltip_text = "送入荣誉堂退休：不再成长、不可出售，可随时撤回"
			row.add_child(retire)
			var live: Dictionary=row.get_meta("live_card")
			live.retire=retire
			live.has_hall=has_hall
	if is_display:
		_row(_fish_rows,"荣誉堂零维护：在册的鱼不成长、不繁殖、不可出售；撤回可回普通塘恢复正常生长，收录保留。")
		_tabs.set_tab_hidden(3,true)
	else:
		_tabs.set_tab_hidden(3,false)
		_breeding.open_for(state, pond_id)
	if not is_display:
		_rebuild_deco_rows(pond)

## Shared stock, never a per-pond shop.
func _rebuild_shop_rows(pond: Pond) -> void:
	var intro := _row(_shop_rows,"所有池塘共用同一仓库；放入后从仓库移出，不复制个体。")
	intro.add_child(_button("去后院商店",func(): shop_requested.emit()))
	var uids: Array=state.fish_stock.map(func(fish: Individual): return fish.uid)
	var preview := PondMarket.stock_batch_preview(state,uids,pond.id)
	var batch_row := _row(_shop_rows,"空位 %d（已扣除待孵化预留） · 可放入 %d / %d 条；按仓库顺序，其余留在仓库。" % [preview.free_slots,preview.uids.size(),uids.size()])
	var all := _button("全部放入本塘（%d）" % preview.uids.size(),_place_all_stored_fish.bind(uids))
	all.disabled=preview.uids.is_empty()
	all.tooltip_text=PondMarket.stock_batch_reasons(preview.skipped)
	batch_row.add_child(all)
	if state.fish_stock.is_empty(): _row(_shop_rows,"仓库还没有鱼或水生生物。")
	for fish in state.fish_stock:
		var row := _fish_card(_shop_rows, fish)
		var button := _button("放入本塘",_place_stored_fish.bind(fish.uid))
		var reason := PondMarket.stock_placement_rejection(state,fish.uid,pond.id)
		button.disabled=not reason.is_empty()
		button.tooltip_text=reason
		row.add_child(button)
	_row(_shop_rows,"共享饲料 · 在池塘选择饲料后点击水面投喂")
	for fid in FoodsCodex.ids():
		var food := FoodsCodex.get_def(str(fid))
		_row(_shop_rows,"%s · 库存 %d" % [str(food.get("title",fid)),int(state.food_stock.get(fid,0))])

func _place_stored_fish(uid: String) -> void:
	_finish(PondMarket.place_stored_fish(state,uid,pond_id))
func _place_all_stored_fish(uids: Array) -> void:
	_finish(PondMarket.place_stored_fish_batch(state,uids,pond_id))
func _store_fish(uid: String) -> void:
	_finish(PondMarket.store_fish(state,pond_id,uid))

## 装饰 tab（05 §5/§6）：槽位余量 + 商店 + 库房摆入 + 塘内收回。
## 成败都走 _finish：成功 emit transaction_completed → main 侧存档链。
func _rebuild_deco_rows(pond: Pond) -> void:
	_clear(_deco_rows)
	_row(_deco_rows, "槽位  岸上 %d/%d · 塘内 %d/%d" % [
		pond.decorations_in("shore"), pond.decoration_slots("shore"),
		pond.decorations_in("water"), pond.decoration_slots("water")])
	_row(_deco_rows, "共享仓库 · 摆入后增益生效，收回后其他池塘也可使用")
	var stock_any := false
	for deco_id in DecorationCodex.ids():
		var count := int(state.decoration_stock.get(str(deco_id), 0))
		if count <= 0:
			continue
		stock_any = true
		var zone := DecorationCodex.zone(str(deco_id))
		var row := _row(_deco_rows, "%s × %d   ·   %s" % [
			str(DecorationCodex.get_def(str(deco_id)).get("title", deco_id)), count,
			str(DECO_ZONE_TEXT.get(zone, "?"))])
		var art := SpeciesPortrait.new(str(deco_id), true, portraits, "decoration")
		art.custom_minimum_size = Vector2(112, 68)
		row.add_child(art)
		row.move_child(art, 0)
		var place := _button("摆入", _place_deco.bind(str(deco_id)))
		if pond.decorations_in(zone) >= pond.decoration_slots(zone):
			place.disabled = true
			place.tooltip_text = "这个区域的装饰位已满"
		row.add_child(place)
	if not stock_any:
		_row(_deco_rows, "仓库是空的，可去后院商店购买，钓鱼也可能捞到装饰。")
	_row(_deco_rows, "塘内已摆")
	if pond.decorations.is_empty():
		_row(_deco_rows, "塘里还没有装饰，摆一件添点景致吧。")
	for deco_id in pond.decorations:
		var row := _row(_deco_rows, "%s · %s" % [
			str(DecorationCodex.get_def(str(deco_id)).get("title", deco_id)),
			str(DECO_ZONE_TEXT.get(DecorationCodex.zone(str(deco_id)), "?"))])
		var art := SpeciesPortrait.new(str(deco_id), true, portraits, "decoration")
		art.custom_minimum_size = Vector2(112, 68)
		row.add_child(art)
		row.move_child(art, 0)
		row.add_child(_button("收回", _remove_deco.bind(str(deco_id))))

func _place_deco(deco_id: String) -> void:
	_finish(PondMarket.place_decoration(state,pond_id,deco_id))

func _remove_deco(deco_id: String) -> void:
	_finish(PondMarket.remove_decoration(state,pond_id,deco_id))

func _appearance_text(ind: Individual) -> String:
	return Phenotype.trait_summary(ind.genotype)

func _finish(report: Dictionary) -> void:
	var selected_tab := _tabs.current_tab
	var scroll: ScrollContainer=_tabs.get_child(selected_tab) as ScrollContainer
	var offset := scroll.scroll_vertical if scroll!=null else 0
	# 金币飘字：事务后与基准比对（docs/32 阶段4）
	if state != null and absf(state.gold - _last_gold) >= 0.05:
		var delta := state.gold - _last_gold
		FloatText.spawn(_summary.get_parent(),
			("+%.0f" if delta > 0.0 else "-%.0f") % absf(delta),
			UIPalette.ACCENT if delta > 0.0 else UIPalette.DANGER,
			Vector2(26.0, -10.0))
	_show_notice(str(report.message))
	rebuild()
	if bool(report.ok): transaction_completed.emit(report)
	if _tabs.current_tab==selected_tab and scroll!=null: scroll.set_deferred("scroll_vertical",offset)

func request_sale(uid: String) -> void:
	var ind := PondMarket.fish_by_id(state,pond_id,uid)
	if ind == null:
		_show_notice("这条鱼已不在塘中")
		return
	_pending_uid = uid
	_pending_price = snappedf(GameState.sell_price(ind), 0.1)
	_sale_text.text = "出售 #%s，获得 %.1f 金币？出售后无法撤回。%s" % [uid.trim_prefix("fish_"),_pending_price,"这条鱼尚未成年，养大后售价会提高。" if ind.stage() != "adult" else ""]
	_sale_box.show()

func cancel_sale() -> void:
	_pending_uid = ""
	if _sale_box != null: _sale_box.hide()

func _confirm_sale() -> void:
	if _pending_uid.is_empty(): return
	var uid := _pending_uid
	var ind := PondMarket.fish_by_id(state,pond_id,uid)
	if ind != null and not is_equal_approx(snappedf(GameState.sell_price(ind), 0.1),_pending_price):
		request_sale(uid)
		_show_notice("成长使售价发生变化，请确认最新价格。")
		return
	cancel_sale()
	_finish(PondMarket.sell_fish(state,pond_id,uid))

func request_move(uid: String) -> void:
	var ind := PondMarket.fish_by_id(state,pond_id,uid)
	if ind == null:
		_show_notice("这条鱼已不在塘中")
		return
	cancel_sale()
	var targets: Array = []
	for p in state.ponds:
		if str(p.id) == pond_id: continue
		if bool(PondTypeCodex.get_def(str(p.type_id)).get("display",false)): continue  # 展示塘入册归 v3
		targets.append(p)
	if targets.is_empty():
		_show_notice("没有其他生产塘可以接收，先在后院购置一口新塘。")
		return
	_pending_move_uid = uid
	_move_text.text = "把 #%s 转移到哪口塘？转移后适应期不变。" % uid.trim_prefix("fish_")
	for child in _move_targets.get_children():
		_move_targets.remove_child(child)
		child.queue_free()
	for p in targets:
		var b := _button("%s（%d/%d）" % [PondUI.pond_title(p),p.individuals.size(),p.capacity()],_confirm_move.bind(str(p.id)))
		var reason := "目标塘已满" if not p.can_accept(1) else PondMarket.habitat_rejection(p,ind.species_id)
		b.disabled=not reason.is_empty()
		b.tooltip_text=reason if not reason.is_empty() else "转移到"+PondUI.pond_title(p)
		b.set_meta("target_pond_id",p.id)
		_move_targets.add_child(b)
	_move_box.show()

func cancel_move() -> void:
	_pending_move_uid = ""
	if _move_box != null: _move_box.hide()

func _confirm_move(target_id: String) -> void:
	if _pending_move_uid.is_empty(): return
	var uid := _pending_move_uid
	cancel_move()
	_finish(PondMarket.move_individual(state,pond_id,uid,target_id))

# ------------------------------------------------------------ 入册 / 撤回（docs/36 §6）

## 入册：普通塘选成年鱼 → 选目标展示塘（复用转移弹窗结构）
func request_retire(uid: String) -> void:
	var ind := PondMarket.fish_by_id(state,pond_id,uid)
	if ind == null:
		_show_notice("这条鱼已不在塘中")
		return
	cancel_sale()
	var targets: Array = []
	for p in state.ponds:
		if str(p.id) == pond_id: continue
		if not bool(PondTypeCodex.get_def(str(p.type_id)).get("display",false)): continue
		targets.append(p)
	if targets.is_empty():
		_show_notice("还没有展示塘，先在后院购置一口展示塘·淡水馆。")
		return
	_pending_move_uid = uid
	_move_text.text = "把 #%s 送入荣誉堂退休？入册后不再成长、不繁殖、不可出售；撤回可回普通塘恢复正常生长。" % uid.trim_prefix("fish_")
	for child in _move_targets.get_children():
		_move_targets.remove_child(child)
		child.queue_free()
	for p in targets:
		var b := _button("%s（%d/%d 位）" % [PondUI.pond_title(p),p.individuals.size(),p.capacity()],_confirm_retire.bind(str(p.id)))
		b.set_meta("target_pond_id",p.id)
		b.disabled = not p.can_accept(1)
		b.tooltip_text = "展示塘鱼位已满" if not p.can_accept(1) else "入册到"+str(PondTypeCodex.get_def(str(p.type_id)).get("title",p.type_id))
		_move_targets.add_child(b)
	_move_box.show()

func _confirm_retire(target_id: String) -> void:
	if _pending_move_uid.is_empty(): return
	var uid := _pending_move_uid
	cancel_move()
	_finish(PondMarket.retire_to_display(state,pond_id,uid,target_id))

## 撤回：展示塘选鱼 → 回指定普通塘，解除退休恢复正常生长（收录保留）
func request_recall(uid: String) -> void:
	var ind := PondMarket.fish_by_id(state,pond_id,uid)
	if ind == null:
		_show_notice("这条鱼已不在塘中")
		return
	cancel_sale()
	var targets: Array = []
	for p in state.ponds:
		if str(p.id) == pond_id: continue
		if bool(PondTypeCodex.get_def(str(p.type_id)).get("display",false)): continue
		targets.append(p)
	if targets.is_empty():
		_show_notice("没有普通塘可以接收，先在后院购置一口新塘。")
		return
	_pending_move_uid = uid
	_move_text.text = "把 #%s 撤回到哪口塘？撤回后恢复正常生长，图鉴收录保留。" % uid.trim_prefix("fish_")
	for child in _move_targets.get_children():
		_move_targets.remove_child(child)
		child.queue_free()
	for p in targets:
		var b := _button("%s（%d/%d）" % [PondUI.pond_title(p),p.individuals.size(),p.capacity()],_confirm_recall.bind(str(p.id)))
		var reason := "目标塘已满" if not p.can_accept(1) else PondMarket.habitat_rejection(p,ind.species_id)
		b.disabled=not reason.is_empty()
		b.tooltip_text=reason if not reason.is_empty() else "撤回到"+PondUI.pond_title(p)
		b.set_meta("target_pond_id",p.id)
		_move_targets.add_child(b)
	_move_box.show()

func _confirm_recall(target_id: String) -> void:
	if _pending_move_uid.is_empty(): return
	var uid := _pending_move_uid
	cancel_move()
	_finish(PondMarket.recall_from_display(state,pond_id,uid,target_id))
