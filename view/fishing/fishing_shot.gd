## 野钓场景截图 runner —— 表现层验收（04 §2.1），borrowed from tools/screenshot.gd 用法。
##
## 用法（不能加 --headless，否则截出来是全黑的）：
##   godot --path . --script res://view/fishing/fishing_shot.gd
##
## 两钓点 × 三状态共 6 张（等待 / QTE / 雨天等待），输出点开头隐藏文件：
##   .shot_fish_{willow,reed}_{wait,qte,rain}.png
## 柳溪 QTE = fight 拉锯态（保底强制稀有池）；雨天 = 波场雨点注入 + 天色压暗。
## 退出码 0 = 6 张全部落盘。
extends SceneTree

const SHOTS := {
	"willow_wait": 70, "willow_qte": 95, "willow_rain": 150,
	"reed_wait": 205, "reed_qte": 230, "reed_rain": 285,
}
const DONE_FRAME := 292

var _frame := 0
var _errors := 0


func _initialize() -> void:
	root.set_meta("fixed_window_size", true)
	change_scene_to_file("res://view/fishing/fishing.tscn")


func _process(_delta: float) -> bool:
	_frame += 1
	var sc = current_scene
	if sc == null:
		return false
	if _frame > 1500:
		push_error("钓鱼截图超时")
		quit(1)
		return false
	match _frame:
		15:
			sc.state.add_food("staple", 30)
			sc._spot_id = "willow_creek"
			sc._apply_ambience()
			sc._refresh_pickers()
			sc._rebuild_shadows()
			sc._cast()
		72:
			# 保底拉满 → 强制稀有池 = 柳溪 fight 拉锯；压短等待立即咬钩
			sc.state.since_rare["rare"] = 99
			sc._wait_left = 0.05
		97:
			# 柳溪雨天：波场雨点注入 + 天色压暗（天气覆盖通道，正式接入见需求单）
			sc._back_to_idle()
			sc.apply_weather("rain")
			sc._cast()
		152:
			sc._back_to_idle()
			sc.apply_weather("")
			sc._spot_id = "reed_shallows"
			sc._apply_ambience()
			sc._refresh_pickers()
			sc._rebuild_shadows()
			sc._cast()
		207:
			sc.state.since_rare["rare"] = 99
			sc._wait_left = 0.05
		232:
			sc._back_to_idle()
			sc.apply_weather("rain")
			sc._cast()
	if SHOTS.has(_frame_to_key()):
		_snap("res://.shot_fish_%s.png" % _frame_to_key())
	if _frame >= DONE_FRAME:
		print("FISHING_SHOT done errors=%d" % _errors)
		quit(0 if _errors == 0 else 1)
	return false


func _frame_to_key() -> String:
	for key in SHOTS:
		if int(SHOTS[key]) == _frame:
			return str(key)
	return ""


func _snap(out: String) -> void:
	var image := root.get_texture().get_image()
	var err := image.save_png(out)
	if err != OK:
		print("截图写入失败 %s（错误码 %d）" % [out, err])
		_errors += 1
	else:
		print("已保存 %s（%d × %d）" % [out, image.get_width(), image.get_height()])
