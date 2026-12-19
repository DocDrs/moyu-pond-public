## 金币飘字（docs/32 阶段4）—— 扣减/入账在金额显示处上浮淡出。
##
## 用法：FloatText.spawn(anchor: Control, text, color)。Label 以 top_level 挂在
## anchor 之上（不参与容器布局），Tween 上浮 + 淡出后自毁。
## 仅在事务交互瞬间触发；壁纸态相关面板不可见，零开销。
class_name FloatText
extends RefCounted

const DURATION := 0.9
const DRIFT := Vector2(0, -26)


## 在 anchor 上生成一条飘字；offset 相对 anchor 原点（缺省右侧上方）。
static func spawn(anchor: Control, text: String, color: Color, offset: Vector2 = Vector2(-1.0, -1.0), font_size: int = 17) -> void:
	if anchor == null or not anchor.is_visible_in_tree():
		return
	var parent := anchor.get_parent()
	if parent == null or not (parent is Control):
		return
	var final_offset := offset
	if offset.x < 0.0:
		final_offset = Vector2(anchor.size.x + 6.0, -6.0)
	var label := Label.new()
	label.text = text
	label.top_level = true
	label.z_index = 100
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", Color(UIPalette.BG, 0.85))
	label.add_theme_constant_override("outline_size", 4)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(label)
	var origin := anchor.global_position + final_offset
	label.global_position = origin
	label.modulate.a = 0.0
	var tween := label.create_tween().set_parallel(true)
	tween.tween_property(label, "modulate:a", 1.0, 0.12)
	tween.tween_property(label, "position", origin + DRIFT, DURATION).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.chain().tween_property(label, "modulate:a", 0.0, 0.25)
	tween.chain().tween_callback(label.queue_free)
