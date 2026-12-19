## UI 主题单一真相：色板 + 字号层级 + Theme 构建（docs/32）。
##
## 宣纸留白、松烟墨字、青黛选中态与朱砂主操作（docs/32 §8）。
## res://ui/pond_theme.tres 由 res://ui/build_theme.gd 从这里生成，
## project.godot 挂项目级 Theme（fishing 场景等未设 theme 的控件自动继承）。
## view/pond_ui.gd 的兼容常量（PAPER/INK 等）全部指向本文件。
class_name UIPalette
extends RefCounted

# —— 宣纸与淡墨层 ——
const BG := Color("e8e3d5")
const PANEL := Color("f3efe3")
const CARD := Color("faf6eb")
const CARD_DIM := Color("e4dfd2")
const INSET := Color("e9e5d8")
const CARD_WATER := Color("dce5dc")
# —— 纸边与淡墨细线 ——
const WOOD := Color("a49b85")
const WOOD_SOFT := Color("d1c9b7")
const LINE := WOOD_SOFT                # 语义别名：通用描边
# —— 文字 ——
const TEXT := Color("303e38")
const TEXT_MUTED := Color("687369")
const TEXT_DISABLED := Color("92958a")
const TEXT_ON_ACCENT := Color("fff5e6")
# —— 强调与点缀 ——
const ACCENT := Color("a64e3c")
const ACCENT_HOVER := Color("b85f4a")
const ACCENT_DEEP := Color("893e30")
const WATER := Color("52796b")
const DANGER := Color("a04634")
const GOLD := Color("a98036")
const INK := TEXT                      # 语义别名：主文字（原深墨字色）
const MUTED := TEXT_MUTED              # 语义别名：次要文字
const PAPER := PANEL                   # 语义别名：面板底色（原浅纸底）

# —— 按钮三态（normal/hover/pressed/disabled 由 build_theme 组装）——
const BTN_NORMAL := Color("ede9dc")
const BTN_HOVER := Color("dfe5d9")
const BTN_PRESSED := Color("486354")
const BTN_DISABLED := Color("e4e1d6")
const BTN_PRIMARY_NORMAL := ACCENT
const BTN_PRIMARY_HOVER := ACCENT_HOVER
const BTN_PRIMARY_PRESSED := ACCENT_DEEP

# —— 字号层级 ——
const FS_MICRO := 12       # 快捷键提示/脚注
const FS_SMALL := 14       # 次要说明/行内标签
const FS_BODY := 16        # 正文
const FS_CARD_TITLE := 21  # 卡片标题
const FS_SECTION := 24     # 面板标题
const FS_TITLE := 28       # 大面板标题
const FS_HERO := 32        # 全屏主标题


## 按钮通用 StyleBox：底色 + 暖木描边 + 圆角。
static func button_box(bg: Color, border: Color, radius: int = 3, border_w: int = 1) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = border
	style.set_border_width_all(border_w)
	style.set_corner_radius_all(radius)
	style.set_content_margin_all(10)
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	return style


## 面板 StyleBox：底色 + 暖木描边 + 圆角（保持 view/pond_ui.gd.panel 兼容签名）。
static func panel_box(color: Color = PANEL, padding: int = 16, radius: int = 4) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.border_color = WOOD
	style.set_border_width_all(1)
	style.set_corner_radius_all(mini(radius, 5))
	style.set_content_margin_all(padding)
	return style


## 构建 UI Theme（运行时与 build_theme.gd 共用同一逻辑）。
static func build_theme(font: Font) -> Theme:
	var result := Theme.new()
	result.default_font = font
	result.default_font_size = FS_BODY
	# 文字色：主文字 / 悬停提亮 / 按下深字（金底）/ 禁用
	for type in ["Label", "Button", "OptionButton", "CheckButton", "CheckBox", "TabContainer", "PopupMenu"]:
		result.set_color("font_color", type, TEXT)
		result.set_color("font_hover_color", type, TEXT)
		result.set_color("font_pressed_color", type, TEXT_ON_ACCENT)
		result.set_color("font_focus_color", type, TEXT)
		result.set_color("font_disabled_color", type, TEXT_DISABLED)
		result.set_color("icon_normal_color", type, TEXT)
		result.set_color("icon_hover_color", type, WATER)
		result.set_color("icon_pressed_color", type, TEXT_ON_ACCENT)
		result.set_color("icon_disabled_color", type, TEXT_DISABLED)
	# 按钮/下拉三态
	for type in ["Button", "OptionButton"]:
		result.set_stylebox("normal", type, button_box(BTN_NORMAL, WOOD_SOFT))
		result.set_stylebox("hover", type, button_box(BTN_HOVER, WOOD))
		result.set_stylebox("pressed", type, button_box(BTN_PRESSED, ACCENT_DEEP))
		result.set_stylebox("disabled", type, button_box(BTN_DISABLED, WOOD_SOFT))
		var focus := button_box(Color.TRANSPARENT, ACCENT_DEEP)
		focus.set_border_width_all(2)
		result.set_stylebox("focus", type, focus)
	# 主文字控件内嵌下拉弹层
	result.set_stylebox("panel", "PanelContainer", panel_box())
	result.set_stylebox("normal", "LineEdit", panel_box(CARD, 10, 3))
	result.set_stylebox("focus", "LineEdit", button_box(Color.TRANSPARENT, WATER, 3, 2))
	result.set_color("font_color", "LineEdit", TEXT)
	result.set_color("font_placeholder_color", "LineEdit", TEXT_MUTED)
	result.set_color("caret_color", "LineEdit", WATER)
	result.set_color("selection_color", "LineEdit", Color(WATER, 0.25))
	result.set_stylebox("panel", "PopupMenu", panel_box(CARD, 8, 8))
	result.set_stylebox("hover", "PopupMenu", panel_box(WOOD_SOFT, 6, 5))
	result.set_color("font_color", "PopupMenu", TEXT)
	result.set_color("font_hover_color", "PopupMenu", TEXT)
	# 分隔线：暖木弱线
	var separator := StyleBoxLine.new()
	separator.color = WOOD_SOFT
	separator.thickness = 1
	result.set_stylebox("separator", "HSeparator", separator)
	result.set_stylebox("separator", "VSeparator", separator)
	# 标签页：面板同底，选中卡浮起
	result.set_stylebox("panel", "TabContainer", panel_box(PANEL, 12, 6))
	result.set_stylebox("tab_selected", "TabContainer", panel_box(CARD, 10, 6))
	result.set_stylebox("tab_unselected", "TabContainer", panel_box(PANEL, 10, 6))
	result.set_color("font_selected_color", "TabContainer", TEXT)
	result.set_color("font_unselected_color", "TabContainer", TEXT_MUTED)
	result.set_color("font_selected_color", "TabBar", ACCENT_DEEP)
	result.set_color("font_unselected_color", "TabBar", TEXT_MUTED)
	result.set_color("font_hovered_color", "TabBar", TEXT)
	result.set_color("font_disabled_color", "TabBar", TEXT_DISABLED)
	for type in ["TabContainer", "TabBar"]:
		var selected := panel_box(CARD, 12, 2)
		selected.border_color = ACCENT
		selected.border_width_bottom = 3
		result.set_stylebox("tab_selected", type, selected)
		result.set_stylebox("tab_unselected", type, panel_box(INSET, 12, 2))
		result.set_stylebox("tab_hovered", type, panel_box(CARD_WATER, 12, 2))
		result.set_stylebox("tab_disabled", type, panel_box(BTN_DISABLED, 12, 2))
		result.set_constant("icon_max_width", type, 19)
		result.set_constant("h_separation", type, 7)
	# Native dialogs and tooltips must follow the same paper palette too.
	result.set_stylebox("panel", "AcceptDialog", panel_box(PANEL, 16, 4))
	result.set_stylebox("embedded_border", "Window", panel_box(PANEL, 8, 4))
	result.set_stylebox("panel", "TooltipPanel", panel_box(CARD, 10, 3))
	result.set_color("font_color", "TooltipLabel", TEXT)
	result.set_stylebox("background", "ProgressBar", panel_box(INSET, 0, 2))
	var progress_fill := panel_box(WATER, 0, 2)
	progress_fill.set_border_width_all(0)
	result.set_stylebox("fill", "ProgressBar", progress_fill)
	# 窗口/对话框标题
	result.set_color("title_color", "Window", TEXT)
	# 滚动条：深木圆条
	var grabber := StyleBoxFlat.new()
	grabber.bg_color = WOOD
	grabber.set_corner_radius_all(5)
	grabber.set_content_margin_all(4)
	var grabber_hl := StyleBoxFlat.new()
	grabber_hl.bg_color = ACCENT_DEEP
	grabber_hl.set_corner_radius_all(5)
	grabber_hl.set_content_margin_all(4)
	result.set_stylebox("grabber", "VScrollBar", grabber)
	result.set_stylebox("grabber_highlight", "VScrollBar", grabber_hl)
	result.set_stylebox("grabber", "HScrollBar", grabber)
	result.set_stylebox("grabber_highlight", "HScrollBar", grabber_hl)
	return result
