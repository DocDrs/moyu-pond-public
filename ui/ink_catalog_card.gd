## Illustration first, then name, a short caption and a clear action area.
class_name InkCatalogCard
extends PanelContainer
var column: VBoxContainer
var actions: HBoxContainer

func _init(title: String, caption: String, art: Control) -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	custom_minimum_size.x = 250
	add_theme_stylebox_override("panel", UIPalette.panel_box(UIPalette.CARD, 16, 4))
	column = VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	add_child(column)
	if art != null:
		art.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		column.add_child(art)
	var name_label := PondUI.heading(title, 21)
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	column.add_child(name_label)
	var note := PondUI.label(caption, 13, UIPalette.TEXT_MUTED)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.custom_minimum_size.y = 36
	column.add_child(note)
	actions = HBoxContainer.new()
	actions.add_theme_constant_override("separation", 8)
	column.add_child(actions)

func price(value: float, suffix: String = "") -> void:
	var amount := "%.0f" % value if is_equal_approx(value, roundf(value)) else "%.1f" % value
	var label := PondUI.label(amount + (" 金币" if suffix.is_empty() else suffix), 17, UIPalette.GOLD)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.tooltip_text = "金币"
	actions.add_child(label)
