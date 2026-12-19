class_name SpeciesPortrait
extends Control

var _species := ""
var _texture: Texture2D
var _placeholder: PondIcon

func _init(species_id: String, discovered: bool, portraits: SpeciesPortraits, kind: String = "species", locus: String = "", individual: Individual = null) -> void:
	_species = species_id
	custom_minimum_size = Vector2(144,88)
	mouse_filter = Control.MOUSE_FILTER_PASS
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var morph := str(SpeciesCodex.get_def(species_id).get("render",{}).get("morphology","fish"))
	var tip := "常见外观 · 俯视"
	if individual != null:
		_species = SpeciesPortraits.individual_key(individual)
		tip = "这条鱼的实际花色 · 成年外观，成长见进度条"
	elif kind=="decoration":
		_species = "deco:"+species_id
		morph = "lantern" if DecorationCodex.zone(species_id)=="shore" else "deco"
		tip = "装饰外观"
	elif kind=="allele":
		_species = "allele:"+locus+":"+species_id
		var reference := SpeciesPortraits.allele_reference(locus,species_id)
		morph = str(SpeciesCodex.get_def(str(reference.get("species_id",""))).get("render",{}).get("morphology","fish"))
		tip = "同类变异使用统一比例 · "+str(reference.get("note",""))
	_placeholder = PondIcon.new(morph if morph in ["crab","snail","shrimp","mussel","lantern","deco"] else "fish",42, UIPalette.TEXT_MUTED if discovered else CodexPanel.SILHOUETTE)
	add_child(_placeholder)
	_placeholder.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_placeholder.position = Vector2(-21,-21)
	_placeholder.size = Vector2(42,42)
	if discovered:
		tooltip_text = tip
		portraits.portrait_ready.connect(_on_portrait_ready)
		if individual != null: _texture = portraits.request_individual(individual)
		elif kind=="decoration": _texture = portraits.request_decoration(species_id)
		elif kind=="allele": _texture = portraits.request_allele(locus,species_id)
		else: _texture = portraits.request(species_id)
		_placeholder.visible = _texture==null
	resized.connect(queue_redraw)

func _on_portrait_ready(species_id: String, texture: Texture2D) -> void:
	if species_id!=_species: return
	_texture = texture
	_placeholder.hide()
	queue_redraw()

func _draw() -> void:
	draw_style_box(UIPalette.panel_box(UIPalette.CARD_WATER,0,8),Rect2(Vector2.ZERO,size))
	if _texture!=null:
		var factor := minf(size.x/_texture.get_width(),size.y/_texture.get_height())
		var extent := Vector2(_texture.get_size())*factor
		draw_texture_rect(_texture,Rect2((size-extent)*0.5,extent),false)

func _make_custom_tooltip(for_text: String) -> Control:
	if _texture==null: return null
	var column := VBoxContainer.new()
	var image := TextureRect.new()
	image.texture = _texture
	image.custom_minimum_size = Vector2(320,196)
	image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	column.add_child(image)
	var note := PondUI.label(for_text,13,PondUI.MUTED)
	note.custom_minimum_size.x = 320
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(note)
	return column
