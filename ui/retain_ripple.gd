## 挽留成功入塘动效（docs/32 阶段4）—— 金色涟漪环自入塘点扩散两圈后自毁。
##
## 用法：RetainRipple.spawn(parent: Node, at: Vector2)。纯 _draw 圆环 + Tween
## 缩放淡出，0.9 秒结束 queue_free；只在挽留确认瞬间存在，壁纸态零开销。
class_name RetainRipple
extends Node2D

var _t := 0.0


static func spawn(parent: Node, at: Vector2) -> void:
	if parent == null:
		return
	var ripple := RetainRipple.new()
	ripple.position = at
	ripple.z_index = 60
	parent.add_child(ripple)
	var tween := ripple.create_tween()
	tween.tween_property(ripple, "_t", 1.0, 0.9).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_callback(ripple.queue_free)


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	var fade := 1.0 - _t
	for ring in range(2):
		var phase := clampf(_t * 1.3 - ring * 0.3, 0.0, 1.0)
		if phase <= 0.0 or phase >= 1.0:
			continue
		var radius := 10.0 + phase * 46.0
		draw_arc(Vector2.ZERO, radius - float(ring) * 8.0, 0.0, TAU, 40,
			Color(UIPalette.ACCENT, 0.55 * fade * (1.0 - phase * 0.5)), 2.2 - ring * 0.8, true)
	draw_circle(Vector2.ZERO, 3.0 * (1.0 - _t), Color(UIPalette.ACCENT, 0.8 * fade))
