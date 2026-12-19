## 面板开合过渡（docs/32 阶段4）—— 打开时淡入 + 微缩放收拢。
##
## 用法：PanelMotion.fade_in(panel: Control)。show() 之后调用；关闭保持即时
## （不拖交互）。只动 modulate/scale 渲染属性（不碰 position，容器面板布局安全）。
## Tween 只在面板可见期间存在，壁纸态面板不打开，零开销。
class_name PanelMotion
extends RefCounted

const DURATION := 0.16


static func fade_in(panel: Control) -> void:
	if panel == null or not panel.visible:
		return
	panel.pivot_offset = panel.size * 0.5
	panel.modulate.a = 0.0
	panel.scale = Vector2.ONE * 0.985
	var tween := panel.create_tween().set_parallel(true)
	tween.tween_property(panel, "scale", Vector2.ONE, DURATION).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(panel, "modulate:a", 1.0, DURATION)
