## Backyard shop and shared warehouse. Transactions remain in PondMarket.
class_name BackyardInventory
extends PanelContainer
signal close_requested()
signal transaction_completed(report: Dictionary)
signal pond_requested(pond_id: String)
var state: GameState
var shop := false
var _title: Label
var _summary: Label
var _notice: Label
var _tabs: TabContainer
var _rows: Array[GridContainer] = []
var portraits: SpeciesPortraits
var _search: LineEdit
var _switch: Button
var _destination: PanelContainer
var _picker: OptionButton
var _target_ids: Array[String] = []
var _pending_kind := ""
var _pending_id := ""
var _pending_uids: Array = []
var _preferred_pond_id := ""
var _warehouse_picker: OptionButton
var _warehouse_targets: Array[String] = []
var _warehouse_actions: HBoxContainer
var _batch_button: Button
var _return_button: Button
var _confirm_button: Button
var _preview: Label

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_theme_stylebox_override("panel",PondUI.panel(UIPalette.BG,32,0))
	InkSurface.apply(self)
	if portraits == null:
		portraits = SpeciesPortraits.new()
		add_child(portraits)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation",14)
	add_child(column)
	var header := HBoxContainer.new()
	column.add_child(header)
	_title=PondUI.heading("后院商店",28)
	_title.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	header.add_child(_title)
	_switch = _button("我的仓库", func(): open_for(state, not shop))
	header.add_child(_switch)
	_return_button=_button("返回池塘",_return_to_pond)
	header.add_child(_return_button)
	header.add_child(_button("返回后院",func(): close_requested.emit()))
	_summary=PondUI.label("",16)
	column.add_child(_summary)
	_search = LineEdit.new()
	_search.placeholder_text = "按名称查找鱼、饲料或装饰"
	_search.custom_minimum_size.y = 38
	_search.text_changed.connect(func(_text: String): rebuild())
	column.add_child(_search)
	_warehouse_actions=HBoxContainer.new()
	_warehouse_actions.add_theme_constant_override("separation",12)
	column.add_child(_warehouse_actions)
	_warehouse_actions.add_child(PondUI.label("放鱼到",16))
	_warehouse_picker=OptionButton.new()
	_warehouse_picker.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	_warehouse_picker.item_selected.connect(func(index: int):
		_preferred_pond_id=_warehouse_targets[index]
		cancel_destination()
		rebuild())
	_warehouse_actions.add_child(_warehouse_picker)
	_batch_button=_button("全部放入…",_request_destination.bind("batch",""))
	_warehouse_actions.add_child(_batch_button)
	_tabs=TabContainer.new()
	_tabs.size_flags_vertical=Control.SIZE_EXPAND_FILL
	column.add_child(_tabs)
	for title in ["鱼与水生生物","饲料","装饰","材料与杂物"]:
		var scroll := ScrollContainer.new()
		scroll.name=title
		scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
		_tabs.add_child(scroll)
		var rows := GridContainer.new()
		rows.columns = 3
		rows.size_flags_horizontal=Control.SIZE_EXPAND_FILL
		rows.add_theme_constant_override("h_separation",16)
		rows.add_theme_constant_override("v_separation",16)
		scroll.add_child(rows)
		_rows.append(rows)
	for i in 4: _tabs.set_tab_icon(i, InkIcons.texture(["fish", "food", "deco", "bag"][i], UIPalette.TEXT))
	_tabs.resized.connect(_fit_columns)
	_destination=PanelContainer.new()
	_destination.add_theme_stylebox_override("panel",PondUI.panel(UIPalette.INSET,10,12))
	_destination.hide()
	column.add_child(_destination)
	var destination_box := VBoxContainer.new()
	_destination.add_child(destination_box)
	var choices := HBoxContainer.new()
	choices.add_theme_constant_override("separation",12)
	destination_box.add_child(choices)
	choices.add_child(PondUI.label("选择池塘",16))
	_picker=OptionButton.new()
	_picker.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	choices.add_child(_picker)
	_picker.item_selected.connect(func(_index: int): _update_destination_preview())
	_confirm_button=_button("确认放入",_confirm_destination)
	choices.add_child(_confirm_button)
	choices.add_child(_button("取消",cancel_destination))
	_preview=PondUI.label("",14,PondUI.MUTED)
	_preview.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	destination_box.add_child(_preview)
	_notice=PondUI.label("",14,PondUI.MUTED)
	_notice.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_notice)
	_tabs.tab_changed.connect(func(index: int):
		cancel_destination()
		_warehouse_actions.visible=not shop and index==0)
	visibility_changed.connect(func():
		if not visible: cancel_destination())
	hide()

func _button(text: String, action: Callable) -> Button:
	var button := PondUI.action(text, action)
	button.custom_minimum_size.x = maxf(112, button.custom_minimum_size.x)
	return button

func _input(event: InputEvent) -> void:
	# LineEdit consumes Escape before unhandled-key navigation sees it.
	if not is_visible_in_tree() or get_viewport().gui_get_focus_owner()!=_search: return
	if _warehouse_picker.get_popup().visible or _picker.get_popup().visible: return
	if event is InputEventKey and event.pressed and not event.is_echo() and event.is_action_pressed("ui_cancel"):
		if _destination.visible: cancel_destination()
		else: close_requested.emit()
		get_viewport().set_input_as_handled()

func _fit_columns() -> void:
	for rows in _rows:
		rows.columns = 3 if _tabs.size.x >= 1000 else 2 if _tabs.size.x >= 650 else 1

func _matches(text: String) -> bool:
	return _search.text.strip_edges().is_empty() or text.to_lower().contains(_search.text.strip_edges().to_lower())

func _row(tab: int, text: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation",16)
	var label := PondUI.label(text,16)
	label.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	row.add_child(label)
	_rows[tab].add_child(row)
	return row

func open_for(p_state: GameState, is_shop: bool, preferred_pond_id: String = "") -> void:
	var reset := state!=p_state or shop!=is_shop
	state=p_state
	shop=is_shop
	if not preferred_pond_id.is_empty(): _preferred_pond_id=preferred_pond_id
	_switch.text = "我的仓库" if shop else "去商店"
	InkIcons.apply(_switch, "bag" if shop else "shop")
	if reset:
		_search.text=""
		for rows in _rows: (rows.get_parent() as ScrollContainer).scroll_vertical=0
	_title.text="后院商店" if shop else "我的仓库"
	_notice.text="基础品系具有明确基因；买入仓库后入塘养成，再配对选育。珍稀新基因需探索或少量突变获得。" if shop else "所有池塘共用。仓库中的鱼暂停成长与适应，入塘后继续。"
	cancel_destination()
	if reset: _tabs.current_tab=0
	rebuild()
	show()
	set_process_input(true)

func rebuild() -> void:
	if state==null: return
	var offsets: Array=[]
	for rows in _rows: offsets.append((rows.get_parent() as ScrollContainer).scroll_vertical)
	_summary.text="金币 %.1f  ·  仓库水生生物 %d  ·  所有池塘共享" % [state.gold,state.fish_stock.size()]
	_refresh_warehouse_target()
	for rows in _rows:
		for child in rows.get_children():
			rows.remove_child(child)
			child.queue_free()
	if shop:
		_build_shop()
	else:
		_build_warehouse()
	for i in _rows.size(): _rows[i].get_parent().set_deferred("scroll_vertical",offsets[i])

func _refresh_warehouse_target() -> void:
	_warehouse_actions.visible=not shop and _tabs.current_tab==0
	_warehouse_picker.clear()
	_warehouse_targets.clear()
	for pond in state.ponds:
		_warehouse_targets.append(pond.id)
		_warehouse_picker.add_item("%s · %s号塘 · 空位 %d" % [PondTypeCodex.get_def(pond.type_id).get("title","池塘"),pond.slot_id.trim_prefix("slot_"),maxi(0,pond.free_capacity())])
	if not _warehouse_targets.has(_preferred_pond_id):
		_preferred_pond_id=_warehouse_targets[0] if not _warehouse_targets.is_empty() else ""
	_warehouse_picker.select(_warehouse_targets.find(_preferred_pond_id))
	_return_button.disabled=_preferred_pond_id.is_empty()
	_return_button.tooltip_text="返回所选池塘，继续观鱼；不会自动放入仓库里的鱼。"
	var uids := _visible_fish_uids()
	var preview := PondMarket.stock_batch_preview(state,uids,_preferred_pond_id)
	_batch_button.text="全部放入…" if _search.text.strip_edges().is_empty() else "放入筛选结果…"
	_batch_button.disabled=preview.uids.is_empty()
	_batch_button.tooltip_text="可放入 %d / %d 条；按仓库顺序，未放入的保留在仓库。%s" % [preview.uids.size(),uids.size(),PondMarket.stock_batch_reasons(preview.skipped)]

func _visible_fish_uids() -> Array:
	var result: Array=[]
	if state==null: return result
	for fish in state.fish_stock:
		var title := str(SpeciesCodex.get_def(fish.species_id).get("title",fish.species_id))
		if _matches(title+" "+fish.uid+" "+Phenotype.trait_summary(fish.genotype)): result.append(fish.uid)
	return result

func _return_to_pond() -> void:
	if state.pond_by_id(_preferred_pond_id)!=null:
		cancel_destination()
		pond_requested.emit(_preferred_pond_id)

func _build_shop() -> void:
	for offer in PondMarket.stock_offers(state):
		var sid := str(offer.species_id)
		var strain_id := str(offer.id)
		var sp := SpeciesCodex.get_def(sid)
		var title := str(offer.title)
		if not _matches(title+" "+str(sp.get("title",sid))+" "+Phenotype.trait_summary(offer.genotype)): continue
		var price := float(offer.price)
		var layer := str({"surface":"上层游动", "mid":"中层游动", "bottom":"底栖生物"}.get(str(sp.get("layer", "mid")), "水生生物"))
		var sample := ShopStrainCodex.preview_individual(strain_id)
		var card := InkCatalogCard.new(title, layer+"  ·  纯合基础幼苗\n"+Phenotype.trait_summary(offer.genotype), PondUI.fish_portrait(sample,portraits))
		card.set_meta("strain_id",strain_id)
		card.tooltip_text = str(offer.get("description",""))+"\n"+str(offer.get("breeding_hint",""))+"\n成年后才能繁殖；商品图是该基因的成年外观示意，个体斑块位置可有细微差别。"
		_rows[0].add_child(card)
		card.price(price)
		var button := _button("买入仓库",_buy_strain.bind(strain_id))
		button.disabled=price<=0 or state.gold<price
		button.tooltip_text = "还需 %.0f 金币" % (price - state.gold) if button.disabled else str(offer.get("breeding_hint","购买基础幼苗，收入共享仓库"))
		PondUI.primary(button)
		card.actions.add_child(button)
	for id in FoodsCodex.ids():
		var fid := str(id)
		var price := PondMarket.food_price(fid)
		if price<0: continue
		var def := FoodsCodex.get_def(fid)
		if not _matches(str(def.get("title", fid))): continue
		var card := _food_card(fid, int(state.food_stock.get(fid, 0)))
		_rows[1].add_child(card)
		card.price(price, " / 把")
		var buy_row := HBoxContainer.new()
		buy_row.add_theme_constant_override("separation", 8)
		card.column.add_child(buy_row)
		for count in [1,10]:
			var button := _button("买入 %d 把" % count,_buy_food.bind(fid,count))
			button.disabled=state.gold<price*count
			button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			buy_row.add_child(button)
	for id in DecorationCodex.ids():
		var did := str(id)
		var price := PondMarket.decoration_price(did)
		if price<=0: continue
		var def := DecorationCodex.get_def(did)
		if not _matches(str(def.get("title", did))): continue
		var tags := PackedStringArray()
		for tag in DecorationCodex.buff_tags(did): tags.append(str(PondManagement.BUFF_TEXT.get(tag,tag)))
		var card := InkCatalogCard.new(str(def.get("title", did)), str(PondManagement.DECO_ZONE_TEXT.get(DecorationCodex.zone(did), "")) + "  ·  " + "、".join(tags), SpeciesPortrait.new(did, true, portraits, "decoration"))
		_rows[2].add_child(card)
		card.price(price)
		var button := _button("买入仓库",_buy_decoration.bind(did))
		button.disabled=state.gold<price
		PondUI.primary(button)
		card.actions.add_child(button)
	_row(3,"材料与杂物可在钓鱼时获得，统一收在「我的仓库」。")
	_show_empty_search()

func _food_card(fid: String, count: int) -> InkCatalogCard:
	var def := FoodsCodex.get_def(fid)
	var layer := str({"surface":"浮水", "mid":"悬浮中层", "bottom":"沉底"}.get(str(def.get("sink_layer", "")), ""))
	var nutrition: Dictionary = def.get("nutrition", {})
	var purpose := "成长" if float(nutrition.get("growth", 0)) >= maxf(float(nutrition.get("chroma", 0)), float(nutrition.get("fertility", 0))) else "发色" if float(nutrition.get("chroma", 0)) >= float(nutrition.get("fertility", 0)) else "繁殖营养"
	var card := InkCatalogCard.new(str(def.get("title", fid)), "%s  ·  %s\n库存 %d 把" % [layer, purpose, count], InkItemArt.new(fid))
	card.tooltip_text = "营养：成长 %.2f · 发色 %.2f · 繁殖 %.2f\n适口食性：%s" % [float(nutrition.get("growth", 0)), float(nutrition.get("chroma", 0)), float(nutrition.get("fertility", 0)), "、".join(PackedStringArray(def.get("diet_tags", [])))]
	return card

func _show_empty_search() -> void:
	if _search.text.strip_edges().is_empty(): return
	for i in 3:
		if _rows[i].get_child_count() == 0: _row(i, "没有找到这个名称，试试其他关键词。")

func _build_warehouse() -> void:
	if state.fish_stock.is_empty(): _row(0,"仓库还没有水生生物。可去后院商店购买，或从池塘收回。")
	for fish in state.fish_stock:
		var sp := SpeciesCodex.get_def(fish.species_id)
		var appearance := Phenotype.trait_summary(fish.genotype)
		if not _matches(str(sp.get("title", fish.species_id)) + " " + fish.uid+" "+appearance): continue
		var card := InkCatalogCard.new(str(sp.get("title", fish.species_id)), "#%s  ·  品相 %.1f\n%s\n%s" % [fish.uid.trim_prefix("fish_"),fish.score(),appearance,BreedingGuidance.growth_text(fish)], PondUI.fish_portrait(fish, portraits))
		var carriers := Phenotype.carrier_summary(fish.genotype)
		card.tooltip_text="隐性携带："+carriers if not carriers.is_empty() else "各座纯合；配对后仍按双方基因计算后代，不按商品名重抽。"
		var genes := FishGeneInfo.new()
		genes.individual=fish
		card.column.add_child(genes)
		card.column.move_child(genes,card.actions.get_index())
		_rows[0].add_child(card)
		var place := _button("放入所选池塘",_place_fish.bind(fish.uid))
		var reason := PondMarket.stock_placement_rejection(state,fish.uid,_preferred_pond_id)
		place.disabled=not reason.is_empty()
		place.tooltip_text=reason
		place.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		PondUI.primary(place)
		card.actions.add_child(place)
	for id in FoodsCodex.ids():
		if _matches(str(FoodsCodex.get_def(str(id)).get("title", id))): _rows[1].add_child(_food_card(str(id), int(state.food_stock.get(id, 0))))
	var decoration_any := false
	for id in DecorationCodex.ids():
		var count := int(state.decoration_stock.get(id,0))
		if count<=0: continue
		decoration_any=true
		var title := str(DecorationCodex.get_def(str(id)).get("title", id))
		if not _matches(title): continue
		var card := InkCatalogCard.new(title, "库存 %d 件  ·  %s" % [count, str(PondManagement.DECO_ZONE_TEXT.get(DecorationCodex.zone(str(id)), ""))], SpeciesPortrait.new(str(id), true, portraits, "decoration"))
		_rows[2].add_child(card)
		card.actions.add_child(_button("摆入池塘…",_request_destination.bind("decoration",str(id))))
	if not decoration_any: _row(2,"仓库还没有装饰，可从后院商店购买或从池塘收回。")
	var item_any := false
	for id in state.item_stock:
		var count := int(state.item_stock[id])
		if count<=0: continue
		item_any=true
		_row(3,"%s × %d · 共享材料" % [str(ItemsCodex.get_def(str(id)).get("title",id)),count])
	if not item_any: _row(3,"这里还没有材料与杂物。")
	_show_empty_search()

func _deco_rejection(id: String, pond: Pond) -> String:
	if pond==null: return "目标池塘不存在"
	if bool(PondTypeCodex.get_def(pond.type_id).get("display",false)): return "展示塘不摆放装饰"
	var zone := DecorationCodex.zone(id)
	if pond.decorations_in(zone)>=pond.decoration_slots(zone): return "装饰位已满"
	return ""

func _request_destination(kind: String, id: String) -> void:
	_pending_kind=kind
	_pending_id=id
	_pending_uids=_visible_fish_uids() if kind=="batch" else []
	_target_ids.clear()
	_picker.clear()
	var first := -1
	for pond in state.ponds:
		var reason := ""
		var batch := PondMarket.stock_batch_preview(state,_pending_uids,pond.id) if kind=="batch" else {}
		if kind=="batch":
			if batch.uids.is_empty(): reason="没有可放入的鱼"
		else: reason=PondMarket.stock_placement_rejection(state,id,pond.id) if kind=="fish" else _deco_rejection(id,pond)
		var label := "%s · %s" % [str(PondTypeCodex.get_def(pond.type_id).get("title","池塘")),pond.slot_id.trim_prefix("slot_")+"号塘位"]
		if kind=="batch": label+=" · 可放入 %d / %d 条" % [batch.uids.size(),_pending_uids.size()]
		if not reason.is_empty(): label+="（%s）" % reason
		_picker.add_item(label)
		_target_ids.append(pond.id)
		_picker.set_item_disabled(_target_ids.size()-1,not reason.is_empty())
		if reason.is_empty() and first<0: first=_target_ids.size()-1
		if reason.is_empty() and pond.id==_preferred_pond_id: first=_target_ids.size()-1
	if first<0:
		cancel_destination()
		_notice.text="没有可接收的池塘，请先建造合适的池塘或腾出位置。"
		return
	_picker.select(first)
	_destination.show()
	_update_destination_preview()

func cancel_destination() -> void:
	_pending_kind=""
	_pending_id=""
	_pending_uids=[]
	if _destination!=null: _destination.hide()

func _update_destination_preview() -> void:
	if _picker.selected<0 or _picker.selected>=_target_ids.size(): return
	var target := _target_ids[_picker.selected]
	_confirm_button.text="确认放入"
	if _pending_kind=="batch":
		var preview := PondMarket.stock_batch_preview(state,_pending_uids,target)
		_confirm_button.text="确认放入 %d 条" % preview.uids.size()
		_confirm_button.disabled=preview.uids.is_empty()
		_preview.text="按仓库顺序放入 %d / %d 条；%d 条未放入，保留在仓库。%s" % [preview.uids.size(),_pending_uids.size(),preview.skipped.size(),PondMarket.stock_batch_reasons(preview.skipped)]
	else:
		var pond := state.pond_by_id(target)
		var reason := PondMarket.stock_placement_rejection(state,_pending_id,target) if _pending_kind=="fish" else _deco_rejection(_pending_id,pond)
		_confirm_button.disabled=not reason.is_empty()
		_preview.text=reason

func _confirm_destination() -> void:
	if not _destination.visible or _pending_kind.is_empty(): return
	if _picker.selected<0 or _picker.selected>=_target_ids.size(): return
	var target := _target_ids[_picker.selected]
	_preferred_pond_id=target
	var report: Dictionary
	if _pending_kind=="batch": report=PondMarket.place_stored_fish_batch(state,_pending_uids,target)
	else: report=PondMarket.place_stored_fish(state,_pending_id,target) if _pending_kind=="fish" else PondMarket.place_decoration(state,target,_pending_id)
	cancel_destination()
	_finish(report)

func _place_fish(uid: String) -> void:
	_finish(PondMarket.place_stored_fish(state,uid,_preferred_pond_id))

func _buy_fish(id: String) -> void:
	_finish(PondMarket.buy_seed_to_stock(state,id))
func _buy_strain(id: String) -> void:
	_finish(PondMarket.buy_strain_to_stock(state,id))
func _buy_food(id: String, count: int) -> void:
	_finish(PondMarket.buy_food(state,id,count))
func _buy_decoration(id: String) -> void:
	_finish(PondMarket.buy_decoration(state,id))
func _finish(report: Dictionary) -> void:
	if bool(report.get("ok",false)): transaction_completed.emit(report)
	_notice.text=str(report.get("message",""))
	rebuild()
