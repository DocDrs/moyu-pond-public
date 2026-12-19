## Read-only genetic information shared by pond and warehouse fish cards.
class_name FishGeneInfo
extends VBoxContainer

var individual: Individual
var _toggle: Button
var _details: VBoxContainer

func _ready() -> void:
	add_theme_constant_override("separation",4)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation",8)
	add_child(row)
	var carriers := Phenotype.carrier_summary(individual.genotype)
	var carried := PondUI.label("隐性携带："+carriers if not carriers.is_empty() else "各座纯合",12,UIPalette.TEXT_MUTED)
	carried.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	carried.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	carried.tooltip_text="隐性基因仍可传给子代；外观相同，携带的基因也可能不同。"
	row.add_child(carried)
	_toggle=PondUI.action("基因详情",func():
		_details.visible=not _details.visible
		_toggle.text="收起详情" if _details.visible else "基因详情","fish")
	_toggle.add_theme_font_size_override("font_size",12)
	row.add_child(_toggle)
	if individual.parents.size()==2:
		add_child(PondUI.label("亲代 #%s × #%s" % [str(individual.parents[0]).trim_prefix("fish_"),str(individual.parents[1]).trim_prefix("fish_")],12,UIPalette.TEXT_MUTED))
	_details=VBoxContainer.new()
	_details.add_theme_constant_override("separation",3)
	add_child(_details)
	var explanation := PondUI.label("每座各从两位亲本继承一个基因；显性决定外观，隐性仍可传代。",12,UIPalette.TEXT_MUTED)
	explanation.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	_details.add_child(explanation)
	for locus in individual.genotype:
		var pair: Array=individual.genotype[locus]
		var text := "%s：%s / %s（%s）" % [str(LociCodex.get_locus(str(locus)).get("title",locus)),LociCodex.allele_title(str(locus),str(pair[0])),LociCodex.allele_title(str(locus),str(pair[1])),"纯合" if pair[0]==pair[1] else "杂合"]
		var line := PondUI.label(text,12,UIPalette.TEXT_MUTED)
		line.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
		_details.add_child(line)
	_details.hide()
