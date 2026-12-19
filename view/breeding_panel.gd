class_name BreedingPanel
extends VBoxContainer
signal completed(report: Dictionary)
signal journal_requested()
var state: GameState
var pond_id := ""
var _a: OptionButton
var _b: OptionButton
var _uids: Array = []
var _rows: VBoxContainer
var _status: Label
var _notice: Label
var _confirm: Button
var _shown: Dictionary = {}
var _rng := RandomNumberGenerator.new()
var _timer := 0.0
var portraits: SpeciesPortraits
var _parent_hosts: Array[VBoxContainer] = []
var _parent_info: Array[Label] = []
var _genes: CheckButton
var _parent_wait: Array[Label]=[]
var _parent_progress: Array[ProgressBar]=[]
var _capacity: Label
var _journal: Button

func _ready() -> void:
	_rng.randomize()
	if portraits == null:
		portraits = SpeciesPortraits.new()
		add_child(portraits)
	add_theme_constant_override("separation", 8)
	var selectors := HBoxContainer.new()
	selectors.add_theme_constant_override("separation", 12)
	add_child(selectors)
	_a = OptionButton.new()
	_b = OptionButton.new()
	for picker in [_a, _b]:
		var card := PanelContainer.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.add_theme_stylebox_override("panel", PondUI.panel(UIPalette.CARD, 10, 4))
		selectors.add_child(card)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		card.add_child(row)
		var image_column := VBoxContainer.new()
		row.add_child(image_column)
		image_column.add_child(PondUI.label("亲鱼一" if picker == _a else "亲鱼二",13,UIPalette.TEXT_MUTED))
		var image_host := VBoxContainer.new()
		image_column.add_child(image_host)
		_parent_hosts.append(image_host)
		var words := VBoxContainer.new()
		words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(words)
		picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		picker.fit_to_longest_item = false
		picker.clip_text = true
		picker.custom_minimum_size.x = 150
		picker.item_selected.connect(func(_index: int):
			_notice.text=""
			_notice.hide()
			update_preview())
		words.add_child(picker)
		var info := PondUI.label("", 12, UIPalette.TEXT_MUTED)
		words.add_child(info)
		_parent_info.append(info)
		var wait := PondUI.label("",12,UIPalette.WATER)
		wait.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
		wait.tooltip_text="自然成长时间按当前水质与塘型估算，不计后续投喂；水质或投喂变化会改变用时。离线也会继续成长。"
		words.add_child(wait)
		_parent_wait.append(wait)
		var progress := ProgressBar.new()
		progress.show_percentage=false
		progress.custom_minimum_size.y=4
		words.add_child(progress)
		_parent_progress.append(progress)
	var status_row := HBoxContainer.new()
	add_child(status_row)
	_status = _label(status_row, "")
	_status.add_theme_color_override("font_color", UIPalette.WATER)
	_genes = CheckButton.new()
	_genes.text = "逐座概率与基因详情"
	_genes.tooltip_text="每座各从两位亲本继承一个基因；显性决定外观，隐性仍可传代。展开可比较基因型与不计突变的遗传基线。"
	_genes.add_theme_font_size_override("font_size", 13)
	for color in ["font_color","font_pressed_color","font_hover_color","font_hover_pressed_color","font_focus_color"]:
		_genes.add_theme_color_override(color,UIPalette.TEXT)
	_genes.toggled.connect(func(_value: bool):
		render_preview()
		_rows.get_parent().set_deferred("scroll_vertical",0))
	_journal=PondUI.action("育种手记",func(): journal_requested.emit())
	_journal.tooltip_text="查看引种里程碑、低频回访进度和第一尾目标组合。"
	status_row.add_child(_journal)
	status_row.add_child(_genes)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	_rows = VBoxContainer.new()
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rows.add_theme_constant_override("separation", 6)
	scroll.add_child(_rows)
	_capacity=_label(self,"")
	_capacity.add_theme_font_size_override("font_size",13)
	_confirm = Button.new()
	_confirm.text = "确认繁殖并预留空位"
	_confirm.custom_minimum_size.y = 36
	_confirm.pressed.connect(confirm_breeding)
	InkIcons.apply(_confirm, "roe")
	PondUI.primary(_confirm)
	add_child(_confirm)
	_notice = _label(self, "")
	_notice.hide()

func _label(parent: Node, text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(label)
	return label

func _selected(picker: OptionButton) -> String:
	return str(_uids[picker.selected]) if picker.selected >= 0 and picker.selected < _uids.size() else ""

func _parent_option_text(ind: Individual) -> String:
	return "#%s · %s · %s · %s" % [ind.uid.trim_prefix("fish_"), str(SpeciesCodex.get_def(ind.species_id).get("title", ind.species_id)), Phenotype.trait_summary(ind.genotype,2), "成鱼" if ind.stage()=="adult" else "未成年"]

## Update labels in place so maturation does not reset either selected parent.
func _refresh_parent_labels() -> bool:
	var changed := false
	for i in _uids.size():
		var ind := PondMarket.fish_by_id(state,pond_id,str(_uids[i]))
		if ind==null: continue
		for picker in [_a,_b]:
			var other := PondMarket.fish_by_id(state,pond_id,_selected(_b if picker==_a else _a))
			var note := BreedingGuidance.candidate_note(ind,other)
			var text := (note+" · " if not note.is_empty() else "")+_parent_option_text(ind)
			if picker.get_item_text(i)!=text:
				picker.set_item_text(i,text)
				changed=true
			picker.get_popup().set_item_tooltip(i,_parent_option_text(ind)+"\n"+note+"。仍可选中查看信息；确认前会复核资格。")
	return changed

func _refresh_parent_wait() -> void:
	var pond := state.pond_by_id(pond_id)
	for i in 2:
		var ind := PondMarket.fish_by_id(state,pond_id,_selected(_a if i==0 else _b))
		_parent_wait[i].visible=ind!=null
		_parent_progress[i].visible=ind!=null
		if ind==null: continue
		_parent_wait[i].text=BreedingGuidance.growth_text(ind,pond)
		_parent_wait[i].tooltip_text=BreedingGuidance.growth_tooltip(ind)+"离线也会继续成长。"
		_parent_progress[i].value=BreedingGuidance.maturity(ind)*100.0

func _update_capacity() -> void:
	if state==null: return
	var pond := state.pond_by_id(pond_id)
	if pond==null: return
	var config := Economy.section("breeding")
	var lo := int(_shown.get("min",config.get("brood_min",1)))
	var hi := int(_shown.get("max",config.get("brood_max",3)))
	var free := pond.free_capacity()
	if free>=hi:
		_capacity.text="可用空位 %d，可容纳本窝全部 %d–%d 条鱼苗。" % [free,lo,hi]
		_capacity.add_theme_color_override("font_color",UIPalette.TEXT_MUTED)
	else:
		_capacity.text="当前仅 %d 个空位，每窝 %d–%d 条；超过空位将无法开始，建议至少保留 %d 个空位。" % [free,lo,hi,hi]
		_capacity.add_theme_color_override("font_color",UIPalette.DANGER if free<lo else UIPalette.GOLD)
	_confirm.tooltip_text="若本窝超过可用空位，不会开始繁殖，也不会占位或消耗亲鱼冷却。"

func open_for(p_state: GameState, p_pond_id: String) -> void:
	var old_a := _selected(_a)
	var old_b := _selected(_b)
	state = p_state
	pond_id = p_pond_id
	_notice.text=""
	_notice.hide()
	_uids.clear()
	_a.clear()
	_b.clear()
	var pond := state.pond_by_id(pond_id)
	if pond == null: return
	for ind in pond.individuals:
		_uids.append(ind.uid)
		var text := _parent_option_text(ind)
		_a.add_item(text)
		_b.add_item(text)
	if not _uids.is_empty():
		_a.select(maxi(0, _uids.find(old_a)))
		_b.select(_uids.find(old_b) if _uids.has(old_b) else mini(1, _uids.size()-1))
	update_preview()
	update_status()

func update_status() -> void:
	var pond := state.pond_by_id(pond_id)
	if pond == null: return
	var parts := PackedStringArray(["待产预留 %d" % pond.pending_spawn])
	for brood in pond.pending_broods:
		parts.append("待孵化 %d 条：%.1f 小时" % [brood.children.size(), float(brood.remaining_hours)])
	_status.text = "  ·  ".join(parts)
	_update_capacity()
	var available := BreedingProgress.available_count(state)
	_journal.text="育种手记 · 可引种%d" % available if available>0 else "育种手记"

func select_source_pair() -> void:
	var pair := BreedingProgress.source_pair(state,pond_id)
	if pair.size()!=2: return
	_a.select(_uids.find(pair[0]))
	_b.select(_uids.find(pair[1]))
	update_preview()

func update_preview() -> void:
	if state == null: return
	_refresh_parent_labels()
	_refresh_parent_wait()
	for i in 2:
		for child in _parent_hosts[i].get_children():
			_parent_hosts[i].remove_child(child)
			child.queue_free()
		var ind := PondMarket.fish_by_id(state, pond_id, _selected(_a if i == 0 else _b))
		if ind != null:
			var portrait := PondUI.fish_portrait(ind, portraits)
			portrait.custom_minimum_size = Vector2(116, 72)
			_parent_hosts[i].add_child(portrait)
			var carriers := Phenotype.carrier_summary(ind.genotype)
			var carrier_count := 0
			for pair in ind.genotype.values():
				if pair.size()==2 and pair[0]!=pair[1]: carrier_count+=1
			_parent_info[i].text = "%s\n品相 %.1f  ·  %s" % [Phenotype.trait_summary(ind.genotype),ind.score(),"隐性携带 %d 座（逐座详情可查看）" % carrier_count if carrier_count>0 else "各座纯合"]
			_parent_info[i].tooltip_text=("隐性携带："+carriers+"\n" if not carriers.is_empty() else "")+"纯合座固定传递同一基因；杂合座各有50%传递机会。逐座详情可比较完整基因，不根据原商品名称判定后代。"
			if ind.parents.size()==2: _parent_info[i].tooltip_text+="\n亲代 #%s × #%s" % [str(ind.parents[0]).trim_prefix("fish_"),str(ind.parents[1]).trim_prefix("fish_")]
			_parent_info[i].autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
		else:
			_parent_info[i].text = "塘内暂无可选个体"
	_shown = Breeding.preview(state, pond_id, _selected(_a), _selected(_b))
	render_preview()

func render_preview() -> void:
	for child in _rows.get_children():
		_rows.remove_child(child)
		child.queue_free()
	_confirm.disabled = not bool(_shown.get("ok", false))
	_confirm.text="确认繁殖并入塘" if float(_shown.get("hatch_hours",24))<=0 else "确认繁殖并预留空位"
	_update_capacity()
	if not _shown.get("ok", false):
		var reason := str(_shown.get("message","请选择亲鱼"))
		_label(_rows,reason)
		if reason.contains("成年"):
			_label(_rows,"上方显示成年进度与自然成长估计；入塘后离线也会继续成长。")
		return
	var credit: Dictionary=_shown.get("inputs",{}).get("journal_hatch",{})
	var brood_note := _label(_rows, "每窝 %d–%d 条（平均 %.2f） · 孵化 %.1f 小时 · 亲鱼休息 %.1f 小时" % [_shown.min, _shown.max, _shown.expected, _shown.hatch_hours, _shown.cooldown_hours])
	if float(credit.get("hours",0))>0:
		brood_note.text+=" · 首次已抵扣 %.0f 小时（仅一次）" % float(credit.hours)
	brood_note.add_theme_font_size_override("font_size",13)
	var outcomes_title := _label(_rows,"单条子代的主要表现组合")
	outcomes_title.add_theme_font_size_override("font_size",16)
	outcomes_title.tooltip_text="按纯遗传概率排序；纯遗传不计突变，当前实际已计入突变。"
	var listed := 0.0
	for combination in BreedingGuidance.top_combinations(_shown):
		var tile := PanelContainer.new()
		tile.add_theme_stylebox_override("panel",PondUI.panel(UIPalette.CARD,7,3))
		_rows.add_child(tile)
		var column := VBoxContainer.new()
		tile.add_child(column)
		_label(column,str(combination.traits)).add_theme_font_size_override("font_size",14)
		_label(column,"纯遗传 %s  ·  当前实际 %s" % [BreedingGuidance.chance(float(combination.pure)),BreedingGuidance.chance(float(combination.actual))]).add_theme_font_size_override("font_size",13)
		listed+=float(combination.pure)
	if listed<0.999999:
		_label(_rows,"其余纯遗传组合合计 %s" % BreedingGuidance.chance(1.0-listed)).add_theme_font_size_override("font_size",12)
	var mutation: Dictionary=_shown.get("mutation_summary",{})
	if not mutation.is_empty():
		var summary := _label(_rows,"单条子代出现亲本没有的新基因约 %s（可能隐性，不等于稀有率）" % BreedingGuidance.chance(float(mutation.new_allele)))
		summary.add_theme_font_size_override("font_size",13)
		summary.add_theme_color_override("font_color",UIPalette.WATER)
		summary.tooltip_text="基因改变包含重抽为亲本已携带的另一等位基因；新基因可能隐性，且不一定珍稀。触发重抽不等于实际改变。"
	_rows.tooltip_text="摘要为单条鱼的主要表现组合；展开详情后，各座分别展示实际概率与纯遗传基线。确认后本窝基因固定，环境变化不重抽。"
	if not _genes.button_pressed: return
	if not mutation.is_empty(): _label(_rows,"整鱼重抽 %s · 实际基因改变 %s" % [BreedingGuidance.chance(float(mutation.any_roll)),BreedingGuidance.chance(float(mutation.any_change))]).add_theme_font_size_override("font_size",12)
	for locus in _shown.probabilities:
		var definition := LociCodex.get_locus(str(locus))
		var parent_lines := PackedStringArray()
		for genes in [_shown.inputs.genes_a, _shown.inputs.genes_b]:
			var pair: Array = genes[locus]
			parent_lines.append("%s / %s" % [LociCodex.allele_title(str(locus), str(pair[0])), LociCodex.allele_title(str(locus), str(pair[1]))])
		var section := VBoxContainer.new()
		section.add_theme_constant_override("separation", 6)
		_rows.add_child(section)
		section.add_child(PondUI.heading(str(definition.get("title", locus)), 18))
		if _genes.button_pressed:
			var genes := _label(section, "亲鱼：%s × %s" % [parent_lines[0], parent_lines[1]])
			genes.add_theme_font_size_override("font_size", 12)
			genes.add_theme_color_override("font_color", UIPalette.TEXT_MUTED)
		var outcomes := HFlowContainer.new()
		outcomes.add_theme_constant_override("h_separation", 10)
		outcomes.add_theme_constant_override("v_separation", 6)
		section.add_child(outcomes)
		var allele_ids: Array=_shown.probabilities[locus].keys()
		allele_ids.sort_custom(func(left: String,right: String): return float(_shown.probabilities[locus][left])>float(_shown.probabilities[locus][right]))
		for allele in allele_ids:
			var chance := float(_shown.probabilities[locus][allele]) * 100.0
			if chance <= 0.0: continue
			var percent := "%.2f%%" % chance if chance >= 0.01 else "<0.01%"
			var tile := PanelContainer.new()
			tile.custom_minimum_size.x = 148
			tile.add_theme_stylebox_override("panel", PondUI.panel(UIPalette.CARD, 8, 3))
			outcomes.add_child(tile)
			var column := VBoxContainer.new()
			tile.add_child(column)
			var title := _label(column, "%s  %s" % [LociCodex.allele_title(str(locus), str(allele)), percent])
			title.add_theme_font_size_override("font_size", 13)
			var inherited := float(_shown.get("inherited_probabilities",{}).get(locus,{}).get(allele,0.0))*100.0
			var already_carried: bool=_shown.inputs.genes_a[locus].has(allele) or _shown.inputs.genes_b[locus].has(allele)
			var origin := _label(column,"纯遗传 %.2f%%" % inherited if inherited>0.0 else "需突变改变表达" if already_carried else "需突变引入")
			origin.add_theme_font_size_override("font_size",12)
			origin.add_theme_color_override("font_color",UIPalette.TEXT_MUTED)
			var probability := ProgressBar.new()
			probability.value = chance
			probability.show_percentage = false
			probability.custom_minimum_size.y = 4
			column.add_child(probability)
		if _genes.button_pressed:
			for outcome in _shown.get("genotype_probabilities",{}).get(locus,[]):
				var pair: Array=outcome.alleles
				if float(outcome.probability)<0.001: continue
				_label(section,"%s / %s：%.2f%%（纯遗传 %.2f%%）" % [LociCodex.allele_title(str(locus),str(pair[0])),LociCodex.allele_title(str(locus),str(pair[1])),float(outcome.probability)*100.0,float(outcome.inherited_probability)*100.0])

func confirm_breeding() -> void:
	var report := Breeding.confirm(state, pond_id, _selected(_a), _selected(_b), _shown, _rng)
	_notice.text = str(report.message)
	if report.get("refresh", false):
		_shown = report.preview
		render_preview()
	elif report.ok:
		completed.emit(report)
		_notice.text = str(report.message) if str(report.message).contains("已入塘") else "本窝结果已固定，离线也会继续孵化。"
		update_preview()
	update_status()
	_refresh_parent_wait()
	_notice.visible=not _notice.text.is_empty()

func _process(delta: float) -> void:
	if state == null or not is_visible_in_tree(): return
	_timer += delta
	if _timer < 1.0: return
	_timer = 0.0
	update_status()
	var labels_changed := _refresh_parent_labels()
	_refresh_parent_wait()
	# 阻止状态已失效的确认；有效预览仅在确认时按快照复核。
	var reason := state.breeding_block(pond_id, _selected(_a), _selected(_b))
	if labels_changed or not reason.is_empty() or not _shown.get("ok", false): update_preview()
