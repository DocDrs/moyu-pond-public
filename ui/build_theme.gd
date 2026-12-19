## 生成 res://ui/pond_theme.tres（项目级 Theme，project.godot [gui] 挂载）。
##
## 用法（headless 即可）：
##   godot --path . --script res://ui/build_theme.gd
## 色板与样式逻辑单一真相在 res://ui/ui_palette.gd；改色后重跑本脚本再验证。
extends SceneTree

const OUT := "res://ui/pond_theme.tres"


func _initialize() -> void:
	var font := SystemFont.new()
	font.font_names = PackedStringArray(["Microsoft YaHei", "SimHei", "Noto Sans CJK SC"])
	var theme := UIPalette.build_theme(font)
	theme.resource_name = "MoyuPondTheme"
	var err := ResourceSaver.save(theme, OUT)
	if err != OK:
		push_error("pond_theme.tres 写入失败，错误码 %d" % err)
		quit(1)
		return
	print("已生成 %s（色板真相见 res://ui/ui_palette.gd）" % OUT)
	quit(0)
