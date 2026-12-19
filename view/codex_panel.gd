## 收录图鉴面板（docs/33）—— sim 图鉴数据（04 §4 三维 + 05 §7 装饰收录）的查看载体。
##
## 数据只读：GameState.codex_species（尺寸双记录）/ codex_alleles（稀有首见，
## sim 落账全部表达等位基因，稀有过滤在本层做）/ codex_decorations（装饰首见，
## 买入落账）；定义查询走 SpeciesCodex / LociCodex / DecorationCodex 唯一入口，
## 本文件零内容 id 分支；已收录物种用池塘 Render 的静态预览。
##
## UI 侧拍板（docs/33 §3）：
##   · 物种分组不加 category 字段——layer == "bottom" → 底栖生物组，其余 → 鱼类组
##     layer 是生态位唯一出处；render.morphology 决定预览渲染通道）；
##   · 已收录个体数存档无计数器不可推导 → 只展示尺寸双记录；
##   · 稀有花色 = rarity_weight < 座野生型权重（比野生型稀有即入册）；
##   · 未收录物种/装饰显示剪影 + ？？？占位，描述保密防剧透；花色册整座无收录不显示；
##   · 装饰册 zone 分「岸上/塘内」两分区；buff 标记图标化走 view 侧映射（BUFF_ICONS，
##     同 pond_management.BUFF_TEXT 先例）；装饰图标按 zone 推导（shore→lantern，water→deco）；
##   · 深海馆 tab 为 v3 分馆实装（docs/36 §5）：展示展示塘在册个体，按塘分组；
##     tab 名沿用占位「深海馆」，与首发淡水馆的文案偏差记录在 docs/36。
## 开合走 PanelMotion.fade_in；关闭即时（返回按钮 / Esc，接线在 main）。
class_name CodexPanel
extends PanelContainer
signal close_requested()

const STAR_MID := 15   # rarity_weight ≤ 15 → ★★
const STAR_TOP := 8    # rarity_weight ≤ 8 → ★★★
const SILHOUETTE := Color("46523f")  # 未收录剪影色：比 CARD_DIM 略亮的暗影

# buff 标记图标化（view 侧映射，文案同 pond_management.BUFF_TEXT 先例）
const BUFF_ICONS := {"fishing_luck": "rod", "wild_lure": "fish", "fertility_aura": "roe", "water_quality": "water"}
const BUFF_TEXT := {"fishing_luck": "稀有鱼上钩率提升", "wild_lure": "到访更频繁", "fertility_aura": "繁殖率提升", "water_quality": "水质回升加速"}

var state: GameState
var _summary: Label
var _tabs: TabContainer
var _fish_grid: GridContainer
var _benthic_grid: GridContainer
var _deco_rows: VBoxContainer
var _allele_rows: VBoxContainer
var _hall_rows: VBoxContainer
var _portraits: SpeciesPortraits


func setup(p_state: GameState, font: SystemFont) -> void:
	state = p_state
	theme = PondUI.make_theme(font)


func _ready() -> void:
	InkSurface.apply(self)
	_portraits = SpeciesPortraits.new()
	add_child(_portraits)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_theme_stylebox_override("panel", PondUI.panel(UIPalette.BG, 0, 0))
	var margin := MarginContainer.new()
	for side in ["left", "right"]: margin.add_theme_constant_override("margin_" + side, 42)
	for side in ["top", "bottom"]: margin.add_theme_constant_override("margin_" + side, 24)
	add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 14)
	margin.add_child(column)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 14)
	column.add_child(header)
	header.add_child(PondUI.heading("收录图鉴", 28))
	header.add_child(PondUI.label("一册池塘岁月，尽收眼底。", 14, PondUI.MUTED))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(spacer)
	var close := _button("合上图鉴  ←", func(): close_requested.emit())
	header.add_child(close)
	_summary = PondUI.label("", 14, PondUI.MUTED)
	column.add_child(_summary)
	column.add_child(HSeparator.new())
	_tabs = TabContainer.new()
	_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(_tabs)
	_fish_grid = _scroll_grid_tab("鱼类", 2)
	_benthic_grid = _scroll_grid_tab("底栖生物", 2)
	_deco_rows = _scroll_rows_tab("装饰")
	_allele_rows = _scroll_rows_tab("花色")
	# 深海馆（docs/36 §5）：v3 分馆实装——展示展示塘（荣誉塘）在册个体。
	# 命名偏差：首发馆是淡水馆（display_fresh），tab 名暂沿用占位「深海馆」，待深海资料片拆分馆。
	_hall_rows = _scroll_rows_tab("深海馆")
	resized.connect(_update_species_columns)
	_update_species_columns()
	hide()


func open() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	rebuild()
	visible = true
	PanelMotion.fade_in(self)


func close() -> void:
	visible = false


func rebuild() -> void:
	if state == null or _fish_grid == null: return
	var fish := 0
	var benthic := 0
	for sid in SpeciesCodex.ids():
		if not state.codex_species.has(str(sid)): continue
		if _is_benthic(SpeciesCodex.get_def(str(sid))): benthic += 1
		else: fish += 1
	var decos := 0
	for deco_id in state.codex_decorations.keys():
		if DecorationCodex.has(str(deco_id)): decos += 1
	var rare_total := _rare_alleles_total()
	_summary.text = "已收录物种 %d / %d  ·  装饰 %d / %d  ·  稀有花色 %d 种" % [
		fish + benthic, SpeciesCodex.count(), decos, DecorationCodex.ids().size(), rare_total]
	_rebuild_species()
	_rebuild_decos()
	_rebuild_alleles()
	_rebuild_hall()


# ------------------------------------------------------------ 深海馆（展示塘在册个体，docs/36 §5）

## 展示塘（荣誉塘）在册个体陈列：按塘分组，物种真实缩略图 + 花色串。
## 退休鱼成长定格，数字即入册时的样子；收录与展示分离，本册只读不动图鉴。
func _rebuild_hall() -> void:
	_clear(_hall_rows)
	var any := false
	for pond in state.ponds:
		if not bool(PondTypeCodex.get_def(str(pond.type_id)).get("display", false)):
			continue
		var pt := PondTypeCodex.get_def(str(pond.type_id))
		var head := HBoxContainer.new()
		head.add_theme_constant_override("separation", 8)
		head.add_child(PondIcon.new("lantern", 18.0))
		head.add_child(PondUI.heading(str(pt.get("title", pond.type_id)), 18))
		head.add_child(PondUI.label("在册 %d / %d 位" % [pond.individuals.size(), pond.capacity()], 13, PondUI.MUTED))
		_hall_rows.add_child(head)
		if pond.individuals.is_empty():
			_hall_rows.add_child(PondUI.label("这一馆还没有鱼入册。去塘管理里选一条成年鱼「入册」吧。", 13, PondUI.MUTED))
			continue
		any = true
		var grid := GridContainer.new()
		grid.columns = 2
		grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_theme_constant_override("h_separation", 10)
		grid.add_theme_constant_override("v_separation", 10)
		_hall_rows.add_child(grid)
		for ind in pond.individuals:
			grid.add_child(_hall_card(pond, ind))
	if not any:
		_hall_rows.add_child(PondUI.label(
			"荣誉堂虚位以待。在自家塘里把鱼养到成年，即可送入展示塘退休陈列；图鉴收录不因此增减。", 14, PondUI.MUTED))


func _hall_card(pond: Pond, ind: Individual) -> Control:
	var sp := SpeciesCodex.get_def(ind.species_id)
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", PondUI.panel(UIPalette.CARD, 14, 10))
	var content := HBoxContainer.new()
	content.add_theme_constant_override("separation", 14)
	panel.add_child(content)
	content.add_child(SpeciesPortrait.new(ind.species_id, true, _portraits))
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 6)
	content.add_child(box)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	box.add_child(head)
	head.add_child(PondUI.heading(str(sp.get("title", ind.species_id)), 19))
	var tag := Control.new()
	tag.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(tag)
	head.add_child(PondUI.label("荣誉在册", 12, PondUI.MUTED))
	var looks := _appearance_text(ind)
	if not looks.is_empty():
		box.add_child(_wrap_label(looks))
	box.add_child(_wrap_label("成长 %.0f%%（退休定格）  ·  品相 %.1f" % [ind.growth * 100.0, ind.score()]))
	return panel


## 花色串（表达等位基因 title，同 pond_management._appearance_text 口径）
func _appearance_text(ind: Individual) -> String:
	var titles := PackedStringArray()
	for locus in ind.genotype:
		if str(LociCodex.get_locus(str(locus)).get("category", "")) == "color":
			titles.append(LociCodex.allele_title(str(locus), ind.express(str(locus))))
	return " / ".join(titles)


# ------------------------------------------------------------ 物种册（鱼类 / 底栖生物）

## layer 是生态位唯一出处；render.morphology 只决定外观通道。
func _is_benthic(sp: Dictionary) -> bool:
	return str(sp.get("layer", "")) == "bottom"


func _rebuild_species() -> void:
	_clear(_fish_grid)
	_clear(_benthic_grid)
	for sid in SpeciesCodex.ids():
		var sp := SpeciesCodex.get_def(str(sid))
		if _is_benthic(sp):
			_benthic_grid.add_child(_species_card(str(sid), "垂钓、到访或孵化中相遇后收录于此。"))
		else:
			_fish_grid.add_child(_species_card(str(sid), "垂钓、到访或孵化中相遇后收录于此。"))


func _update_species_columns() -> void:
	if _fish_grid==null or _benthic_grid==null: return
	var columns := 1 if size.x<900 else 2
	_fish_grid.columns = columns
	_benthic_grid.columns = columns
	for rows in [_deco_rows,_allele_rows]:
		if rows==null: continue
		for child in rows.get_children():
			if child is GridContainer: child.columns = (2 if size.x>=900 else 1) if rows==_deco_rows else (3 if size.x>=1100 else 2 if size.x>=800 else 1)


func _species_card(sid: String, placeholder: String) -> Control:
	var sp := SpeciesCodex.get_def(sid)
	var rec: Dictionary = state.codex_species.get(sid, {})
	var got := not rec.is_empty()
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel",
		PondUI.panel(UIPalette.CARD if got else UIPalette.CARD_DIM, 14, 10))
	var content := HBoxContainer.new()
	content.add_theme_constant_override("separation",14)
	panel.add_child(content)
	content.add_child(SpeciesPortrait.new(sid,got,_portraits))
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 6)
	content.add_child(box)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	box.add_child(head)
	if got:
		head.add_child(PondUI.heading(str(sp.get("title", sid)), 19))
	else:
		# 未收录只显示通用剪影，具体轮廓、颜色和名字保密。
		head.add_child(PondUI.heading("？？？" , 19))
	var tag := Control.new()
	tag.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(tag)
	head.add_child(PondUI.label("已收录" if got else "未收录", 12,
		PondUI.MUTED if got else UIPalette.TEXT_DISABLED))
	var desc_text := str(sp.get("description", ""))
	if got:
		if not desc_text.is_empty():
			box.add_child(_wrap_label(desc_text))
		var sizes := PondUI.label("", 14, PondUI.MUTED)
		sizes.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		sizes.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sizes.text = "尺寸记录  最大 %.0f%%  ·  最小 %.0f%%" % [
			float(rec.get("max_size", 0.0)) * 100.0, float(rec.get("min_size", 0.0)) * 100.0]
		box.add_child(sizes)
	else:
		# 未收录：描述保密防剧透，只给收录途径提示
		box.add_child(_wrap_label(placeholder))
	return panel


# ------------------------------------------------------------ 装饰册（05 §7 收录与展示分离）

## zone 分「岸上/塘内」两分区；已收录 = codex_decorations 有键（买入落账，收回不撤销）。
func _rebuild_decos() -> void:
	_clear(_deco_rows)
	for zone in MpEnums.ZONES:
		var head := HBoxContainer.new()
		head.add_theme_constant_override("separation", 8)
		head.add_child(PondIcon.new("lantern" if zone == "shore" else "deco", 18.0))
		head.add_child(PondUI.heading("岸上" if zone == "shore" else "塘内", 18))
		_deco_rows.add_child(head)
		var grid := GridContainer.new()
		grid.columns = 2
		grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_theme_constant_override("h_separation", 10)
		grid.add_theme_constant_override("v_separation", 10)
		_deco_rows.add_child(grid)
		var any := false
		for deco_id in DecorationCodex.ids():
			if DecorationCodex.zone(str(deco_id)) != zone: continue
			any = true
			grid.add_child(_deco_card(str(deco_id)))
		if not any:
			var empty := PondUI.label("这一区暂无装饰条目。", 13, PondUI.MUTED)
			grid.add_child(empty)
	_update_species_columns()


func _deco_card(deco_id: String) -> Control:
	var def := DecorationCodex.get_def(deco_id)
	var got := state.codex_decorations.has(deco_id)
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel",
		PondUI.panel(UIPalette.CARD if got else UIPalette.CARD_DIM, 14, 10))
	var content := HBoxContainer.new()
	content.add_theme_constant_override("separation",14)
	panel.add_child(content)
	var preview := SpeciesPortrait.new(deco_id,got,_portraits,"decoration")
	preview.custom_minimum_size = Vector2(128,80)
	content.add_child(preview)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 6)
	content.add_child(box)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	box.add_child(head)
	if got:
		head.add_child(PondUI.heading(str(def.get("title", deco_id)), 19))
	else:
		# 剪影占位：名称保密防剧透
		head.add_child(PondUI.heading("？？？", 19))
	var tag := Control.new()
	tag.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(tag)
	head.add_child(PondUI.label("已收录" if got else "未收录", 12,
		PondUI.MUTED if got else UIPalette.TEXT_DISABLED))
	if got:
		var buffs := HBoxContainer.new()
		buffs.add_theme_constant_override("separation", 6)
		for tag_id in DecorationCodex.buff_tags(deco_id):
			var tid := str(tag_id)
			var icon := PondIcon.new(str(BUFF_ICONS.get(tid, "deco")), 16.0)
			icon.tooltip_text = str(BUFF_TEXT.get(tid, tid))
			buffs.add_child(icon)
		if buffs.get_child_count() == 0:
			buffs.add_child(PondUI.label("无增益，纯景致。", 13, PondUI.MUTED))
		box.add_child(buffs)
	else:
		box.add_child(_wrap_label("商店购买或垂钓杂物中相遇后收录于此。"))
	return panel


# ------------------------------------------------------------ 花色册

func _rebuild_alleles() -> void:
	_clear(_allele_rows)
	var any := false
	for lid in LociCodex.locus_ids():
		var rare := _rare_alleles_of_locus(str(lid))
		if rare.is_empty():
			continue   # 首见制：整座无稀有收录则不显示
		any = true
		var head := HBoxContainer.new()
		head.add_theme_constant_override("separation", 8)
		head.add_child(PondIcon.new("palette", 18.0))
		head.add_child(PondUI.heading(str(LociCodex.get_locus(str(lid)).get("title", lid)), 18))
		head.add_child(PondUI.label("收录 %d 种" % rare.size(), 13, PondUI.MUTED))
		_allele_rows.add_child(head)
		var grid := GridContainer.new()
		grid.columns = 3
		grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_theme_constant_override("h_separation", 8)
		grid.add_theme_constant_override("v_separation", 8)
		_allele_rows.add_child(grid)
		for allele_id in rare:
			grid.add_child(_allele_chip(str(lid), allele_id))
	if not any:
		_allele_rows.add_child(PondUI.label(
			"还没有收录稀有花色。垂钓与到访的野生鱼、繁殖变异都可能带来第一笔。", 14, PondUI.MUTED))
	_update_species_columns()


func _allele_chip(locus: String, allele_id: String) -> Control:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", PondUI.panel(UIPalette.INSET, 10, 8))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	panel.add_child(row)
	var preview := SpeciesPortrait.new(allele_id,true,_portraits,"allele",locus)
	preview.custom_minimum_size = Vector2(128,80)
	row.add_child(preview)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 0)
	row.add_child(box)
	box.add_child(PondUI.label(LociCodex.allele_title(locus, allele_id), 15))
	box.add_child(PondUI.label(_rarity_stars(LociCodex.rarity_weight(locus, allele_id)), 12, PondUI.MUTED))
	var note := PondUI.label(str(SpeciesPortraits.allele_reference(locus,allele_id).get("note","")),12,PondUI.MUTED)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(note)
	return panel


## 稀有判定（UI 拍板）：rarity_weight < 座野生型权重 → 比野生型稀有即入册。
func _rare_alleles_of_locus(locus: String) -> Array:
	return CodexDiscoveries.rare_alleles_of_locus(state,locus)


func _rare_alleles_total() -> int:
	var seen := {}
	for lid in LociCodex.locus_ids():
		for aid in _rare_alleles_of_locus(str(lid)):
			seen[aid] = true
	return seen.size()


func _rarity_stars(weight: float) -> String:
	if weight <= STAR_TOP: return "★★★"
	if weight <= STAR_MID: return "★★"
	return "★"


# ------------------------------------------------------------ 通用件

func _button(text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(106, 34)
	b.pressed.connect(action)
	return b


func _wrap_label(text: String) -> Label:
	var l := PondUI.label(text, 13, PondUI.MUTED)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l


func _scroll_grid_tab(title: String, columns: int) -> GridContainer:
	var scroll := ScrollContainer.new()
	scroll.name = title
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_tabs.add_child(scroll)
	var grid := GridContainer.new()
	grid.columns = columns
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	scroll.add_child(grid)
	return grid


func _scroll_rows_tab(title: String) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.name = title
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_tabs.add_child(scroll)
	var rows := VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation", 10)
	scroll.add_child(rows)
	return rows


func _clear(node: Node) -> void:
	for child in node.get_children():
		node.remove_child(child)
		child.queue_free()
