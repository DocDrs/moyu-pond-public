## 观赏、光照与资源预算。运行状态只消费sim，不改变玩法参数。
class_name PondPresentation
extends Node
const TIERS := {"low":{"cols":128,"hz":15,"rain":0.4},"medium":{"cols":192,"hz":30,"rain":0.7},"high":{"cols":256,"hz":30,"rain":1.0}}
const StartupSettings = preload("res://view/startup_settings.gd")
const LIGHT_MODES := ["clock","day","dusk","night","dawn","preview"]
var main: Control
var tier := "medium"
var fps := 60
var light_mode := "day"
var minimized := false
var wallpaper_active := false
var observing := false
var panel: PanelContainer
var tier_picker: OptionButton
var fps_picker: OptionButton
var light_picker: OptionButton
var light_note: Label
var preview_hour := 6.0
var test_hour := -1.0
var tier_note: Label
var _timer := 0.0
var _old_fps := 0
var _paused_modes: Dictionary = {}
var _tint := Color.WHITE
var _shore_material: ShaderMaterial
var light_field: PondLightField
var shaft_volume: Node2D
var startup_settings: StartupSettings

func setup(scene: Control, ui: CanvasLayer, font: Font) -> void:
	main=scene
	light_field=PondLightField.new()
	light_field.name="SharedDirectionalLight"
	add_child(light_field)
	shaft_volume=preload("res://view/pond_light_volume.gd").new()
	shaft_volume.name="WaterLightVolume"
	add_child(shaft_volume)
	_old_fps=Engine.max_fps
	var prefs: Dictionary=main.state.preferences
	# 旧档budget_tier是从未生效的占位值；保留已认可的白天视觉。
	if int(prefs.get("presentation_version",0))>=1:
		tier=str(prefs.get("budget_tier","medium"))
		fps=int(prefs.get("frame_limit",60))
		light_mode=str(prefs.get("light_mode","day"))
	tier=str(get_window().get_meta("presentation_tier",tier))
	fps=int(get_window().get_meta("presentation_fps",fps))
	if not TIERS.has(tier): tier="medium"
	if fps not in [30,60]: fps=60
	if light_mode not in LIGHT_MODES: light_mode="day"
	apply_budget(tier,fps,false)
	_build_controls(ui,font)
	set_pure_view(bool(prefs.get("pure_view",false)))
	_shore_material=ShaderMaterial.new()
	_shore_material.shader=load("res://view/shore_light.gdshader")
	_shore_material.set_shader_parameter("water_size",main.WATER.size)
	_shore_material.set_shader_parameter("water_origin",main.WATER.position)
	main.get_node("Shore").material=_shore_material
	update_light(1.0,true)

## Visibility, navigation and water lighting change together, including restored saves.
func set_pure_view(value: bool) -> void:
	main.state.preferences["pure_view"] = value
	PondLandscape.set_shore_enabled(not value)
	main.get_node("Shore").visible = not value
	var field: PondWaveField = main.surface.wave
	field.configure(field.grid.x,roundi(1.0/field.step_seconds),true)
	if _shore_material != null: update_light(1.0,true)

func _build_controls(ui: CanvasLayer, font: Font) -> void:
	var ui_theme := PondUI.make_theme(font)
	var layer := CanvasLayer.new()
	layer.layer = 30
	add_child(layer)
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.12,0.20,0.16,0.3)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.hide()
	layer.add_child(backdrop)
	panel = PanelContainer.new()
	panel.position = Vector2(270,140)
	panel.size = Vector2(740,440)
	panel.theme = ui_theme
	panel.visible = false
	layer.add_child(panel)
	InkSurface.apply(panel)
	panel.visibility_changed.connect(func(): backdrop.visible = panel.visible)
	backdrop.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed: panel.hide())
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation",18)
	panel.add_child(box)
	box.add_child(PondUI.heading("池畔设置",26))
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation",28)
	box.add_child(columns)
	var scenery := VBoxContainer.new()
	scenery.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scenery.add_theme_constant_override("separation",12)
	columns.add_child(scenery)
	scenery.add_child(PondUI.label("风景与照料",14,PondUI.MUTED))
	for entry in [["塘的主题",main._environment_picker],["天气",main._weather_picker]]:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation",16)
		scenery.add_child(row)
		row.add_child(PondUI.label(str(entry[0]),16))
		var picker: OptionButton = entry[1]
		picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(picker)
	var auto_feed := CheckButton.new()
	auto_feed.text = "离线自动喂食"
	auto_feed.button_pressed = bool(main.state.preferences.get("offline_auto_feed",true))
	auto_feed.toggled.connect(func(enabled: bool): main.state.preferences["offline_auto_feed"] = enabled)
	scenery.add_child(auto_feed)
	scenery.add_child(PondUI.label("仅消耗已有饲料库存",12,PondUI.MUTED))
	var pure := CheckButton.new()
	pure.text = "隐藏岸边"
	pure.button_pressed = bool(main.state.preferences.get("pure_view",false))
	scenery.add_child(pure)
	pure.toggled.connect(func(value: bool):
		set_pure_view(value)
		_store())
	var predation := CheckButton.new()
	predation.text = "生态捕食挑战（斗鱼会捕食鱼苗）"
	predation.button_pressed = bool(main.state.preferences.get("predation_enabled", false))
	predation.toggled.connect(func(value: bool): main.state.preferences["predation_enabled"] = value)
	scenery.add_child(predation)
	scenery.add_child(PondUI.label("对所有塘生效；关闭后立即停止新事件，已发生的不追溯",12,PondUI.MUTED))
	startup_settings=StartupSettings.new()
	startup_settings.theme=ui_theme
	startup_settings.exclusive=true
	layer.add_child(startup_settings)
	startup_settings.setup(main.state.preferences,func() -> bool:
		return main.persistence_enabled and SaveManager.save(main.state),font)
	var startup_button := PondUI.action("启动…",func(): startup_settings.open())
	startup_button.tooltip_text="设置当前用户登录 Windows 后是否启动游戏"
	scenery.add_child(startup_button)
	var display := VBoxContainer.new()
	display.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	display.custom_minimum_size.x = 350
	display.add_theme_constant_override("separation",10)
	columns.add_child(display)
	display.add_child(PondUI.label("画面与光照",14,PondUI.MUTED))
	tier_picker = _picker(display,"画质",["低 · 省电","中 · 均衡","高 · 完整"])
	tier_picker.select(TIERS.keys().find(tier))
	tier_picker.item_selected.connect(func(i: int): apply_budget(str(TIERS.keys()[i]),fps))
	fps_picker = _picker(display,"帧率",["30 FPS","60 FPS"])
	fps_picker.select(0 if fps==30 else 1)
	fps_picker.item_selected.connect(func(i: int): apply_budget(tier,30 if i==0 else 60))
	light_picker = _picker(display,"光照",["随本地时间","白天","傍晚","夜晚","清晨","昼夜轮转预览"])
	light_picker.select(LIGHT_MODES.find(light_mode))
	light_picker.item_selected.connect(func(i: int):
		light_mode = LIGHT_MODES[i]
		if light_mode=="preview": preview_hour=6.0
		_store()
		update_light(1.0,true))
	tier_note = PondUI.label("",12,PondUI.MUTED)
	tier_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	display.add_child(tier_note)
	_refresh_note()
	light_note = PondUI.label("",12,PondUI.MUTED)
	display.add_child(light_note)
	var space := Control.new()
	space.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(space)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation",12)
	box.add_child(actions)
	var watch := Button.new()
	watch.text = "返回池塘"
	InkIcons.apply(watch, "back")
	watch.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	PondUI.primary(watch)
	actions.add_child(watch)
	watch.pressed.connect(func(): set_observing(true))
	var close := Button.new()
	close.text = "完成"
	close.custom_minimum_size.x = 120
	actions.add_child(close)
	close.pressed.connect(func(): panel.hide())

func _picker(box: VBoxContainer, title: String, choices: Array) -> OptionButton:
	var row := HBoxContainer.new()
	box.add_child(row)
	var label := Label.new()
	label.text=title
	label.custom_minimum_size.x=80
	row.add_child(label)
	var picker := OptionButton.new()
	picker.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	for choice in choices: picker.add_item(str(choice))
	row.add_child(picker)
	return picker

func apply_budget(next_tier: String, frame_limit: int, persist: bool = true) -> void:
	tier=next_tier if TIERS.has(next_tier) else "medium"
	fps=30 if frame_limit==30 else 60
	var settings: Dictionary=TIERS[tier]
	var mat: ShaderMaterial=main.surface.surface_material
	mat.shader=load("res://view/water_surface_low.gdshader" if tier=="low" else "res://view/water_surface.gdshader")
	mat.set_shader_parameter("normal_noise",WaterSurface._normal_noise)
	mat.set_shader_parameter("water_size",main.surface.size)
	mat.set_shader_parameter("quality",main._quality())
	mat.set_shader_parameter("reflection_strength",main.surface.reflection_strength)
	if tier!="low": mat.set_shader_parameter("caustic_high_detail", tier=="high")
	main.surface.wave.configure(int(settings.cols),int(settings.hz))
	# 同分辨率切换shader时也恢复数据纹理参数。
	var field: PondWaveField=main.surface.wave
	mat.set_shader_parameter("wave_map",field.views[1-field._target].get_texture() if field.steps>0 else field._seed)
	mat.set_shader_parameter("coast",field.coast_texture)
	mat.set_shader_parameter("wave_texel",Vector2.ONE/Vector2(field.grid))
	main.weather.density_scale=float(settings.rain)
	main.weather.set_mode(main.weather.mode)
	Engine.max_fps=5 if minimized else fps
	if tier_picker!=null: tier_picker.select(TIERS.keys().find(tier))
	if fps_picker!=null: fps_picker.select(0 if fps==30 else 1)
	_refresh_note()
	if light_picker!=null: update_light(1.0,true)
	if main.bed_composer!=null:
		main._apply_environment_parameters()
	if persist: _store()

func _refresh_note() -> void:
	if tier_note==null: return
	tier_note.text={"low":"精简动态效果，适合节能观赏。","medium":"兼顾画面细节与运行流畅度。","high":"呈现完整水波与天气细节。"}.get(tier,"")

func _store() -> void:
	main.state.preferences.merge({"presentation_version":1,"budget_tier":tier,"frame_limit":fps,"light_mode":"day" if light_mode=="preview" else light_mode},true)
	if main.persistence_enabled and not SaveManager.save(main.state):
		main._show_save_error("设置已在本次会话生效，但存档写入失败。请保持窗口打开后重试保存。")

func set_minimized(value: bool) -> void:
	if minimized==value: return
	minimized=value
	var visual_nodes: Array=[main.school,main.weather,main.flow,main.surface]
	visual_nodes.append(main.get_node("Shore/ShoreDecorations"))
	visual_nodes.append(main.get_node("WaterDecorations"))
	visual_nodes.append(main.get_node("LotusSurface"))
	for node in visual_nodes:
		if value:
			_paused_modes[node]=node.process_mode
			node.process_mode=Node.PROCESS_MODE_DISABLED
		else:
			node.process_mode=int(_paused_modes.get(node,Node.PROCESS_MODE_INHERIT))
	# 保留尚未绘制的UPDATE_ONCE，恢复首帧完成它，避免丢失一帧波场历史。
	if not value: _paused_modes.clear()
	RenderingServer.render_loop_enabled=not value
	Engine.max_fps=5 if value else fps

## The pond now fills the viewport by default. Returning closes every menu.
func set_observing(value: bool) -> void:
	observing = value
	panel.hide()
	main._management.hide()
	main._close_pond_menu()

## 塘内表现 hour 的唯一出处（docs/38）：光照五档与昼夜作息共用同一时间源。
## 档位联动作息——"夜晚"档=夜、"白天/傍晚/清晨"=昼；"随本地时间"=真实钟表；
## "昼夜轮转预览"=preview_hour；test_hour>=0 时为测试覆写（最高优先）。
func current_hour() -> float:
	var hour: float={"day":12.0,"dusk":17.5,"night":23.0,"dawn":6.5}.get(light_mode,12.0)
	if light_mode=="clock":
		var now: Dictionary=Time.get_datetime_dict_from_system()
		hour=float(now.hour)+float(now.minute)/60.0+float(now.second)/3600.0
	if light_mode=="preview": hour=preview_hour
	if test_hour>=0.0: hour=test_hour
	return hour

## 夜间时段由 PondClock 统一（拍板 2026-10-07：20:00–6:00）。
static func is_night(hour: float) -> bool:
	return PondClock.is_night(hour)

## 同一时刻的方向光与天空环境；夜间可读性来自环境光，不保留白天太阳。
static func lighting_at(hour: float) -> Dictionary:
	var h := fposmod(hour,24.0)
	var elevation := sin((h-6.0)*PI/12.0)
	var direct := smoothstep(-0.08,0.22,elevation)
	var day := smoothstep(-0.18,0.35,elevation)
	var warm := (1.0-smoothstep(0.12,0.65,elevation))*direct
	var direction := Vector3(-cos((h-6.0)*PI/12.0)*0.85,-0.38,maxf(elevation,0.12)).normalized()
	var sun_color := Color(1.0,0.98,0.94).lerp(Color(1.0,0.70,0.44),warm*0.80)
	var ambient := Color(0.48,0.55,0.64).lerp(Color(0.64,0.67,0.69),day)
	ambient=ambient.lerp(Color(0.62,0.60,0.57),warm*0.50)
	var sky := Color(0.32,0.43,0.62).lerp(Color(0.53,0.70,0.78),day)
	sky=sky.lerp(Color(0.68,0.58,0.47),warm*0.25)
	var moon_angle := (h-18.0)*PI/12.0
	var moon_direction := Vector3(-cos(moon_angle)*0.70,0.35,maxf(sin(moon_angle),0.18)).normalized()
	var horizontal := -Vector2(direction.x,direction.y)
	var reach := clampf(170.0+horizontal.length()/maxf(direction.z,0.14)*90.0,200.0,440.0)
	return {"direction":direction,"direct":direct,"ambient":ambient,"sun_color":sun_color,"sky":sky,"moon_direction":moon_direction,"moon_light":(1.0-day)*0.55,"moon_color":Color(0.72,0.84,1.0),"shaft_bed_offset":horizontal.normalized()*reach}

## 固定绑定缓存随材质生命周期释放；换岸线/尺寸/光场或shader时自动失效。
func _bind_static_light(mat: ShaderMaterial, binding: Array) -> void:
	if mat.get_meta("pond_light_binding",[])==binding and mat.get_meta("pond_light_shader",null)==mat.shader: return
	light_field.bind(mat)
	mat.set_shader_parameter("coast",binding[1])
	if binding[3]:
		mat.set_shader_parameter("has_coast",true)
		mat.set_shader_parameter("water_size",main.WATER.size)
		mat.set_shader_parameter("water_origin",main.WATER.position)
	mat.set_meta("pond_light_binding",binding)
	mat.set_meta("pond_light_shader",mat.shader)

func update_light(delta: float, instant: bool = false) -> void:
	var mode_index := LIGHT_MODES.find(light_mode)
	if light_picker!=null and light_picker.selected!=mode_index: light_picker.select(mode_index)
	# 昼夜轮转预览的推进留在消费侧（随帧推进）；current_hour 只读不推进。
	if light_mode=="preview" and not instant: preview_hour=fposmod(preview_hour+delta*0.4,24.0)
	var hour := current_hour()
	if light_note!=null:
		var note := "%02d:%02d · %s" % [int(hour),int(fposmod(hour,1.0)*60),"昼夜轮转，仅改变光照" if light_mode=="preview" else "跟随本地时间" if light_mode=="clock" else "保持当前时段的光照"]
		if light_note.text!=note: light_note.text=note
	var lighting := lighting_at(hour)
	var ambient: Color=lighting.ambient
	var direct: float=lighting.direct
	var sun: Color=lighting.sun_color
	var weather_sun: float={"clear":1.0,"drizzle":0.65,"rain":0.28}.get(main.weather.mode,1.0)
	light_field.update(lighting,main.WATER.size,tier,main.surface.wave.coast_texture,main.flow.surface_offset,weather_sun)
	var layer_binding: Array=[light_field.viewport.get_texture(),main.surface.wave.coast_texture,main.WATER,false]
	var fish_binding: Array=[layer_binding[0],layer_binding[1],main.WATER,true]
	# 岸景与叶片没有法线，只消费宽泛照度；鱼、水面另算方向光。
	var target := Color(ambient.r+sun.r*direct*0.46,ambient.g+sun.g*direct*0.46,ambient.b+sun.b*direct*0.46)
	_tint=target if instant else _tint.lerp(target,1.0-exp(-delta*3.0))
	var materials: Array=[main.water_mat,main.surface.surface_material]
	shaft_volume.configure(main.WATER,tier,main._quality())
	shaft_volume.visible=direct>0.001 and light_field.shaft_strength>0.001
	materials.append_array(shaft_volume.materials)
	if _shore_material!=null: materials.append(_shore_material)
	for mat in materials:
		_bind_static_light(mat,layer_binding)
		mat.set_shader_parameter("light_direction",lighting.direction)
		mat.set_shader_parameter("direct_light",direct)
		mat.set_shader_parameter("ambient_light",ambient)
		mat.set_shader_parameter("sun_color",sun)
		mat.set_shader_parameter("moon_direction",lighting.moon_direction)
		mat.set_shader_parameter("moon_light",lighting.moon_light)
		mat.set_shader_parameter("moon_color",lighting.moon_color)
		mat.set_shader_parameter("shaft_bed_offset",lighting.shaft_bed_offset)
		mat.set_shader_parameter("shadow_extent",lerpf(32.0,100.0,1.0-maxf(0.0,lighting.direction.z)))
	main.surface.surface_material.set_shader_parameter("sky_color",lighting.sky)
	main.surface.surface_material.set_shader_parameter("day_light",direct)
	main.get_node("Shore").modulate=Color.WHITE
	var moon: Color=lighting.moon_color
	var life_tint := Color(_tint.r+moon.r*float(lighting.moon_light)*0.3,_tint.g+moon.g*float(lighting.moon_light)*0.3,_tint.b+moon.b*float(lighting.moon_light)*0.3)
	main.floating_leaves.modulate=life_tint
	main.bottom_life.modulate=life_tint
	# Decoration pigment and persistent plant vertices share the pond's light
	# field; they are no longer drawn at full daylight brightness at night.
	for layer in [main.get_node("Shore/ShoreDecorations"),main.get_node("WaterDecorations"),main.get_node("Shore/ReedMargin"),main.get_node("LotusSurface"),main.get_node("Shore/BambooMargin")]:
		for mat in layer.render_materials():
			_bind_static_light(mat,fish_binding)
			mat.set_shader_parameter("light_direction",lighting.direction)
			mat.set_shader_parameter("direct_light",direct*weather_sun)
			mat.set_shader_parameter("ambient_light",ambient)
			mat.set_shader_parameter("sun_color",sun)
			mat.set_shader_parameter("moon_direction",lighting.moon_direction)
			mat.set_shader_parameter("moon_light",lighting.moon_light)
			mat.set_shader_parameter("moon_color",lighting.moon_color)
			mat.set_shader_parameter("shaft_bed_offset",lighting.shaft_bed_offset)
	for fish in main.school._views.values():
		if fish.mesh!=null and fish.mesh.body_material!=null:
			var mat: ShaderMaterial=fish.mesh.body_material
			_bind_static_light(mat,fish_binding)
			mat.set_shader_parameter("light_direction",lighting.direction)
			mat.set_shader_parameter("direct_light",direct)
			mat.set_shader_parameter("ambient_light",ambient)
			mat.set_shader_parameter("sun_color",sun)
			mat.set_shader_parameter("moon_direction",lighting.moon_direction)
			mat.set_shader_parameter("moon_light",lighting.moon_light)
			mat.set_shader_parameter("moon_color",lighting.moon_color)
			mat.set_shader_parameter("shaft_bed_offset",lighting.shaft_bed_offset)
			mat.set_shader_parameter("shadow_extent",lerpf(32.0,100.0,1.0-maxf(0.0,lighting.direction.z)))
			fish.mesh.shadow_material.set_shader_parameter("direct_light",direct)
			fish.mesh.shadow_material.set_shader_parameter("moon_light",lighting.moon_light)
			var direction: Vector3=(Vector3(lighting.direction)*direct+Vector3(lighting.moon_direction)*float(lighting.moon_light)).normalized()
			fish.mesh.shadow_material.set_shader_parameter("shadow_direction",-Vector2(direction.x,direction.y).normalized())
			fish.mesh.shadow_material.set_shader_parameter("shadow_stretch",lerpf(0.8,1.55,1.0-direction.z))

func _process(delta: float) -> void:
	_timer+=delta
	var elapsed := 0.0
	if _timer>=0.25:
		elapsed=_timer
		_timer=0.0
		if not wallpaper_active and DisplayServer.get_name()!="headless": set_minimized(get_window().mode==Window.MODE_MINIMIZED)
	if minimized: return
	# 一分钟走完一天时，4 Hz 会产生可见的角度阶跃；随渲染帧同步所有层。
	# 本地时间/固定时段仍以低频消费小光场，最小化时两种路径都停止。
	if light_mode=="preview": update_light(delta)
	elif elapsed>0.0: update_light(elapsed)

func _exit_tree() -> void:
	RenderingServer.render_loop_enabled=true
	Engine.max_fps=_old_fps
