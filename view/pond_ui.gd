## 共享 UI 语义层：兼容常量 + 控件工厂。色板与样式真相在 res://ui/ui_palette.gd。
##
## 宣纸底、松烟墨字；引用方统一使用语义色，避免独立硬编码。
class_name PondUI
extends RefCounted

static func pond_title(pond: Pond) -> String:
	var title := str(PondTypeCodex.get_def(pond.type_id).get("title","池塘"))
	return title+" · "+pond.slot_id.trim_prefix("slot_")+"号塘" if not pond.slot_id.is_empty() else title
const INK := UIPalette.TEXT
const MUTED := UIPalette.TEXT_MUTED
const PAPER := UIPalette.PANEL
const LINE := UIPalette.LINE

static func panel(color: Color = PAPER, padding: int = 16, radius: int = 12) -> StyleBoxFlat:
	var style := UIPalette.panel_box(color, padding, radius)
	style.border_color = UIPalette.LINE
	return style

static func make_theme(font: Font) -> Theme:
	return UIPalette.build_theme(font)

static func primary(button: Button) -> void:
	button.add_theme_stylebox_override("normal", UIPalette.button_box(UIPalette.BTN_PRIMARY_NORMAL, UIPalette.ACCENT_DEEP))
	button.add_theme_stylebox_override("hover", UIPalette.button_box(UIPalette.BTN_PRIMARY_HOVER, UIPalette.ACCENT_DEEP))
	button.add_theme_stylebox_override("pressed", UIPalette.button_box(UIPalette.BTN_PRIMARY_PRESSED, UIPalette.ACCENT_DEEP))
	button.add_theme_stylebox_override("disabled", UIPalette.button_box(UIPalette.BTN_DISABLED, UIPalette.WOOD_SOFT))
	for state in ["font_color", "font_hover_color", "font_focus_color"]:
		button.add_theme_color_override(state, UIPalette.TEXT_ON_ACCENT)
	button.add_theme_color_override("font_pressed_color", UIPalette.TEXT_ON_ACCENT)
	button.add_theme_color_override("font_disabled_color", UIPalette.TEXT_DISABLED)
	for state in ["icon_normal_color", "icon_hover_color", "icon_pressed_color"]:
		button.add_theme_color_override(state, UIPalette.TEXT_ON_ACCENT)

static func action(text: String, action_callback: Callable, kind: String = "") -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size.y = 40
	button.pressed.connect(action_callback)
	InkIcons.apply(button, InkIcons.for_action(text) if kind.is_empty() else kind)
	return button

static func fish_portrait(ind: Individual, portraits: SpeciesPortraits) -> SpeciesPortrait:
	return SpeciesPortrait.new(ind.species_id, true, portraits, "individual", "", ind)

static func label(text: String, font_size: int = UIPalette.FS_BODY, color: Color = INK) -> Label:
	var result := Label.new()
	result.text = text
	result.add_theme_font_size_override("font_size", font_size)
	result.add_theme_color_override("font_color", color)
	result.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return result

static func heading(text: String, font_size: int = UIPalette.FS_TITLE) -> Label:
	var result := label(text, font_size)
	var font := SystemFont.new()
	font.font_names = PackedStringArray(["Noto Serif CJK SC", "SimSun"])
	result.add_theme_font_override("font", font)
	return result
