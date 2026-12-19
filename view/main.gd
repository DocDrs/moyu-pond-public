## 主场景 —— 塘视图组装与 sim↔view 接线。
##
## 层序：池底水体 → 底栖层 → 鱼群 → 水面 → 漂浮物 → 石岸 → 空中效果 → UI。
## 交互白名单（骨架期）：点击水域投喂（消耗真实库存）/ 库存不足时逗鱼；
## 演示放鱼按钮只服务开发期观察，不算玩法。
## sim 推进：实时 1:3600（Pond.step），自动存档 30s。
extends Control

var WATER := Rect2(0, 0, 1280, 720)
const AUTOSAVE_SEC := 30.0

var state: GameState
var pond: Pond
var school: FishSchool
var water_mat: ShaderMaterial

var surface: WaterSurface
var bottom_life: Node2D
var floating_leaves: Node2D
var air_effects: Node2D
var weather: PondWeather
var flow: PondFlow

var _pond_menu: PanelContainer
var _info: Label                          # 菜单状态行 · 金币数
var _stat_fish: Label                     # 菜单状态行 · 游鱼数
var _stat_quality: Label                  # 菜单状态行 · 水质百分比
var _hint: Label
var _food_buttons := {}                   # food_id -> Button
var _selected_food := "staple"
var _save_timer := 0.0
var _ui_timer := 0.0
var _environment_picker: OptionButton
var _environment_ids: Array = []
var _weather_picker: OptionButton
var _weather_ids: Array = []
var _management: PondManagement
var _backyard: BackyardView
var _codex: CodexPanel                    # 收录图鉴（docs/33），后院入口，全屏层
var _inventory: BackyardInventory
var _codex_notice: CodexNotice
var _new_fish_button: Button
var _empty_pond: PanelContainer
var _empty_pond_text: Label
var _save_error_dialog: AcceptDialog
var _save_recheck: Button
var _visit_confirmation_uid := ""
var _visit_confirmation_pond_id := ""
var _visit_confirmation_text := ""
var _autosave_failed := false
var _visit_badge: Button                 # 访客鱼悬浮徽标（触发二，兜底防点不到鱼）
var _visit_dialog: ConfirmationDialog    # 挽留面板（两个触发汇聚到同一弹窗）
var persistence_enabled := true # UI 测试用内存资产时关闭。
var presentation: PondPresentation
var wallpaper: PondWallpaper
var bed_composer: PondBedComposer


const LOCK_PORT := 61920  # 127.0.0.1 回环锁端口（探测过与本机业务无冲突）
var _lock_server: TCPServer
var _save_recovery: SaveRecoveryDialog


func _ready() -> void:
	var profile := OS.get_environment("MOYU_PRIVATE_TEST_USERDIR")
	if not profile.is_empty() or OS.get_cmdline_user_args().has("--private-profile-smoke"):
		if profile.is_empty() or _test_path(OS.get_user_data_dir())!=_test_path(profile):
			persistence_enabled=false
			set_process(false)
			set_process_input(false)
			set_process_unhandled_input(false)
			push_error("ISOLATED_PROFILE_REFUSED")
			get_tree().quit(3)
			return
		print("ISOLATED_PROFILE_CONFIRMED")
	_configure_window()
	var catalog_errors := SimJson.core_catalog_errors()
	if not catalog_errors.is_empty():
		persistence_enabled=false
		set_process(false)
		set_process_input(false)
		set_process_unhandled_input(false)
		for message in catalog_errors: push_error("[Catalog] "+message)
		get_tree().quit(2)
		return
	if not _acquire_single_instance():
		return
	get_tree().auto_accept_quit=false
	state = SaveManager.load_or_new()
	if SaveManager.needs_recovery():
		set_process(false)
		_save_recovery=SaveRecoveryDialog.new()
		add_child(_save_recovery)
		_save_recovery.resolved.connect(func(): get_tree().reload_current_scene())
		_save_recovery.exit_requested.connect(func(): _notification(NOTIFICATION_WM_CLOSE_REQUEST))
		return
	pond = state.pond_by_id(str(state.current_pond_id))
	if pond == null and not state.ponds.is_empty():
		pond = state.ponds[0]
	PondLandscape.select_pond(pond)
	_build_scene()
	_build_ui()
	school.sync(pond)
	_management.note_hatched(state.take_hatched_uids())
	_backyard.open()
	if OS.get_cmdline_user_args().has("--wallpaper"):
		wallpaper.call_deferred("resume_saved")
	if float(state.offline_report.get("hours", 0.0)) >= 0.02:
		_hint.text = "离开 %.1f 小时｜%d 条鱼继续成长，自动投喂 %d 把，孵化 %d 条" % [state.offline_report.hours, state.offline_report.grown, state.offline_report.food_used, state.offline_report.get("hatched", 0)]


## Keep the 1280x720 design canvas; fit its native window to this monitor.
## Resizing scales both the pond and UI without stretching the fish.
func _configure_window() -> void:
	var window := get_window()
	if DisplayServer.get_name() == "headless" or window.is_embedded() or window.has_meta("fixed_window_size"):
		return
	# Editor launches may supply --resolution themselves. Only an intentional
	# project option bypasses fitting; test scripts use the metadata above.
	if OS.get_cmdline_user_args().has("--fixed-window"):
		return
	if window.mode != Window.MODE_WINDOWED:
		return
	var usable := DisplayServer.screen_get_usable_rect(window.current_screen)
	if usable.size.x <= 0 or usable.size.y <= 0:
		return
	var available := Vector2(usable.size) * 0.90
	var scale_factor := minf(available.x / 1280.0, available.y / 720.0)
	var target := Vector2i(Vector2(1280, 720) * scale_factor)
	window.min_size = Vector2i(mini(640, target.x), mini(360, target.y))
	window.size = target
	window.position = usable.position + (usable.size - target) / 2


# ------------------------------------------------------------ 场景组装

## Wallpaper uses physical pixels as world units; resize every consumer together.
func set_water_extent(extent: Vector2, expanded: bool) -> void:
	if WATER.size.is_equal_approx(extent) and PondLandscape.expanded == expanded: return
	WATER.size=extent
	PondLandscape.expanded=expanded
	var water: ColorRect=get_node("Water")
	water.size=extent
	water_mat.set_shader_parameter("water_size",extent)
	var shore: ShoreLayer=get_node("Shore")
	shore.water_rect=WATER
	shore.frame_rect=WATER
	school.resize_bounds(extent)
	surface.size=extent
	surface._push()
	surface.wave.water_size=extent
	weather.bounds=extent
	_apply_environment_parameters()


func _build_scene() -> void:
	bed_composer=PondBedComposer.new()
	bed_composer.name="PondBedComposer"
	add_child(bed_composer)
	flow = PondFlow.new()
	flow.name = "PondFlow"
	flow.configure(PondLandscape.selected_preset())
	add_child(flow)
	var shore := ShoreLayer.new()
	shore.name = "Shore"
	shore.water_rect = WATER
	shore.frame_rect = WATER
	shore.z_index = PondLayers.SHORE
	add_child(shore)
	# 岸上装饰层（05 §6.5）：Shore 子节点，纯净视图随岸层整体隐藏、buff 不失效
	var shore_deco := DecorationLayer.new()
	shore_deco.name = "ShoreDecorations"
	shore_deco.zone = "shore"
	shore_deco.position = WATER.position
	shore_deco.main = self
	shore.add_child(shore_deco)

	var water := ColorRect.new()
	water.name = "Water"
	water.z_index = PondLayers.BED
	water.mouse_filter = Control.MOUSE_FILTER_IGNORE
	water.position = WATER.position
	water.size = WATER.size
	water_mat = ShaderMaterial.new()
	water_mat.shader = load("res://view/water.gdshader")
	bed_composer.setup(water_mat)
	water_mat.set_shader_parameter("quality", _quality())
	water_mat.set_shader_parameter("has_bed", true)
	water_mat.set_shader_parameter("bed_texture", PondLandscape.bed(WATER.size))
	water_mat.set_shader_parameter("water_size", WATER.size)
	water_mat.set_shader_parameter("bed_uv_scale", PondLandscape.uv_scale(WATER.size, PondLandscape.bed(WATER.size).get_size()))
	_apply_environment_parameters()
	water.material = water_mat
	add_child(water)

	school = FishSchool.new()
	school.name = "FishSchool"
	school.bounds = Rect2(Vector2.ZERO, WATER.size)
	school.position = WATER.position
	school.flow = flow
	school.water_test = func(point: Vector2) -> bool: return PondLandscape.is_swimmable(point, WATER.size)
	school.water_clearance = func(point: Vector2) -> float: return PondLandscape.swimming_clearance(point, WATER.size)
	add_child(school)
	bottom_life = _effect_layer("BottomLife", PondLayers.BOTTOM_LIFE)
	# 塘内装饰层（05 §6.5）：水体层内，介于池底与鱼群之间（鱼从装饰前游过）
	var water_deco := DecorationLayer.new()
	water_deco.name = "WaterDecorations"
	water_deco.zone = "water"
	water_deco.z_index = PondLayers.BED + 10
	water_deco.position = WATER.position
	water_deco.main = self
	add_child(water_deco)
	var lotus_surface := LotusSurface.new()
	lotus_surface.name="LotusSurface"
	lotus_surface.z_index=PondLayers.FLOATING
	lotus_surface.position=WATER.position
	add_child(lotus_surface)
	lotus_surface.rebuild(WATER.size)
	surface = WaterSurface.new()
	surface.name = "WaterSurface"
	surface.position = WATER.position
	surface.size = WATER.size
	surface.water_test = func(point: Vector2) -> bool: return PondLandscape.is_water(point, WATER.size)
	add_child(surface)
	surface.surface_material.set_shader_parameter("quality", _quality())
	flow.surface = surface
	school.surface_feedback = surface
	flow.bed_material = water_mat
	water_mat.set_shader_parameter("normal_noise",WaterSurface._normal_noise)
	surface.set_reflection(float(PondLandscape.selected_preset().get("reflection_strength",0.14)))
	floating_leaves = _effect_layer("FloatingLeaves", PondLayers.FLOATING)
	air_effects = _effect_layer("AirEffects", PondLayers.AIR)
	weather = PondWeather.new()
	weather.name = "Weather"
	add_child(weather)
	weather.setup(surface, air_effects, floating_leaves, bottom_life)
	weather.flow = flow
	weather.set_mode(str(state.preferences.get("weather_id", "clear")))


func _effect_layer(layer_name: String, order: int) -> Node2D:
	var layer := Node2D.new()
	layer.name = layer_name
	layer.z_index = order
	layer.position = WATER.position
	add_child(layer)
	return layer


func _build_ui() -> void:
	var ui_layer := CanvasLayer.new()
	ui_layer.name = "Interface"
	add_child(ui_layer)
	var font := SystemFont.new()
	font.font_names = PackedStringArray(["Microsoft YaHei", "SimHei", "Noto Sans CJK SC"])
	var ui_theme := PondUI.make_theme(font)
	var ui_portraits := SpeciesPortraits.new()
	ui_portraits.name = "InterfacePortraits"
	ui_layer.add_child(ui_portraits)
	var menu_backdrop := ColorRect.new()
	menu_backdrop.color = Color(0.04,0.08,0.06,0.45)
	menu_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	menu_backdrop.hide()
	ui_layer.add_child(menu_backdrop)
	_pond_menu = PanelContainer.new()
	_pond_menu.name = "PondMenu"
	_pond_menu.position = Vector2(320,100)
	_pond_menu.size = Vector2(640,520)
	_pond_menu.theme = ui_theme
	_pond_menu.add_theme_stylebox_override("panel",PondUI.panel(PondUI.PAPER,24,12))

	_pond_menu.hide()
	ui_layer.add_child(_pond_menu)
	InkSurface.apply(_pond_menu)
	_pond_menu.visibility_changed.connect(func(): menu_backdrop.visible = _pond_menu.visible)
	menu_backdrop.gui_input.connect(func(event: InputEvent):
		if event is InputEventMouseButton and event.pressed: _close_pond_menu())
	var menu_box := VBoxContainer.new()
	menu_box.add_theme_constant_override("separation",16)
	_pond_menu.add_child(menu_box)
	var menu_header := HBoxContainer.new()
	menu_box.add_child(menu_header)
	var menu_title := PondUI.heading("池畔小憩", 30)
	menu_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	menu_header.add_child(menu_title)
	menu_header.add_child(PondUI.action("继续观鱼", _close_pond_menu, "back"))
	var stat_row := HBoxContainer.new()
	stat_row.add_theme_constant_override("separation",10)
	menu_box.add_child(stat_row)
	_info = PondUI.label("",16)
	_stat_fish = PondUI.label("",16)
	_stat_quality = PondUI.label("",16)
	for pair in [["coin", _info], ["fish", _stat_fish], ["water", _stat_quality]]:
		stat_row.add_child(PondIcon.new(str(pair[0]), 18.0))
		stat_row.add_child(pair[1] as Label)
	menu_box.add_child(HSeparator.new())
	var food_caption := HBoxContainer.new()
	food_caption.add_theme_constant_override("separation",6)
	food_caption.add_child(PondUI.label("投喂饲料",14,PondUI.MUTED))
	food_caption.add_child(PondIcon.new("food",15.0))
	menu_box.add_child(food_caption)
	var box := GridContainer.new()
	box.columns = 3
	box.add_theme_constant_override("h_separation", 8)
	box.add_theme_constant_override("v_separation", 8)
	menu_box.add_child(box)
	var group := ButtonGroup.new()
	for fid in FoodsCodex.ids():
		var button := Button.new()
		button.toggle_mode = true
		button.button_group = group
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.add_theme_font_size_override("font_size",13)
		button.custom_minimum_size.y = 54
		InkIcons.apply(button, "food")
		button.pressed.connect(_on_food_selected.bind(str(fid)))
		box.add_child(button)
		_food_buttons[str(fid)] = button
	if _food_buttons.has(_selected_food): (_food_buttons[_selected_food] as Button).button_pressed = true
	_hint = PondUI.label("",13,PondUI.MUTED)
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	menu_box.add_child(_hint)
	_visit_badge = Button.new()
	_visit_badge.text = "野生鱼到访 · 点击挽留"
	_visit_badge.hide()
	_visit_badge.pressed.connect(_open_visit_panel)
	menu_box.add_child(_visit_badge)
	var space := Control.new()
	space.size_flags_vertical = Control.SIZE_EXPAND_FILL
	menu_box.add_child(space)
	var actions := GridContainer.new()
	actions.columns = 3
	actions.add_theme_constant_override("h_separation",10)
	actions.add_theme_constant_override("v_separation",10)
	menu_box.add_child(actions)
	for entry in [["鱼塘管理",_open_management],["配对繁殖",_open_breeding],["返回后院",_open_backyard],["设置",_open_settings],["设为桌面壁纸",_open_wallpaper_settings]]:
		var button := PondUI.action(str(entry[0]), entry[1])
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.custom_minimum_size.y = 48
		actions.add_child(button)
		if button.text == "继续观鱼": PondUI.primary(button)
	_new_fish_button=PondUI.action("查看新孵化鱼",_open_hatched_fish,"fish")
	_new_fish_button.custom_minimum_size.y=48
	_new_fish_button.hide()
	actions.add_child(_new_fish_button)
	menu_box.add_child(PondUI.label("Esc 开关菜单 · 1–%d 切换饲料 · M 管理 · O 设置" % mini(9,FoodsCodex.ids().size()),12,PondUI.MUTED))

	_environment_picker = OptionButton.new()
	_environment_ids = PondLandscape.presets().keys()
	for id in _environment_ids: _environment_picker.add_item(str(PondLandscape.presets()[id].title))
	_environment_picker.select(_environment_ids.find(str(PondLandscape.selected_preset().id)))
	_environment_picker.disabled = true
	_environment_picker.tooltip_text = "类型在建造时选定；每口塘保留自己的岸线与池底布局。"
	_environment_picker.item_selected.connect(_on_environment_selected)
	_weather_picker = OptionButton.new()
	_weather_ids = weather.modes().keys()
	for id in _weather_ids: _weather_picker.add_item(str(weather.modes()[id].title))
	_weather_picker.select(_weather_ids.find(weather.mode))
	_weather_picker.item_selected.connect(func(index: int):
		state.preferences["weather_id"] = weather.set_mode(str(_weather_ids[index])))

	_visit_dialog = ConfirmationDialog.new()
	_visit_dialog.theme = ui_theme
	_visit_dialog.title = "野生鱼到访"
	_visit_dialog.ok_button_text = "挽留"
	_visit_dialog.get_cancel_button().text = "让它游吧"
	_visit_dialog.confirmed.connect(_on_visit_retain)
	_visit_dialog.dialog_hide_on_ok=false
	_visit_dialog.canceled.connect(func(): _visit_confirmation_uid=""; _visit_confirmation_pond_id="")
	ui_layer.add_child(_visit_dialog)
	_management = PondManagement.new()
	_management.portraits = ui_portraits
	_management.theme = ui_theme
	var management_backdrop := ColorRect.new()
	management_backdrop.color = Color(0.12,0.20,0.16,0.3)
	management_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	management_backdrop.hide()
	ui_layer.add_child(management_backdrop)
	ui_layer.add_child(_management)
	_management.visibility_changed.connect(func(): management_backdrop.visible = _management.visible)
	management_backdrop.gui_input.connect(func(event: InputEvent):
		if event is InputEventMouseButton and event.pressed: _management.hide())
	_management.transaction_completed.connect(_on_market_transaction)
	_management.shop_requested.connect(_open_backyard_shop)
	presentation = PondPresentation.new()
	presentation.name = "Presentation"
	add_child(presentation)
	presentation.setup(self,ui_layer,font)
	# 昼夜作息（docs/38）：作息与光照共用同一 hour 源，禁第二份实现。
	school.night_probe = func() -> bool: return PondPresentation.is_night(presentation.current_hour())
	_backyard = BackyardView.new()
	_backyard.name = "Backyard"
	_backyard.setup(state, font)
	_backyard.pond_entered.connect(_enter_pond)
	_backyard.destruction_requested.connect(_destroy_pond_from_backyard)
	_backyard.fishing_requested.connect(_go_fishing)
	_backyard.codex_requested.connect(_open_codex)
	_backyard.shop_requested.connect(_open_backyard_shop)
	_backyard.warehouse_requested.connect(_open_backyard_warehouse)
	_backyard.close_requested.connect(_close_backyard)
	_backyard.transaction_completed.connect(_on_backyard_transaction)
	ui_layer.add_child(_backyard)
	_codex = CodexPanel.new()
	_codex.name = "Codex"
	_codex.setup(state, font)
	_codex.close_requested.connect(_close_codex)
	ui_layer.add_child(_codex)
	_inventory=BackyardInventory.new()
	_inventory.portraits=ui_portraits
	_inventory.name="BackyardInventory"
	_inventory.theme=ui_theme
	_inventory.close_requested.connect(func(): _inventory.hide(); _refresh())
	_inventory.transaction_completed.connect(_on_inventory_transaction)
	_inventory.pond_requested.connect(func(id: String):
		_inventory.hide()
		_enter_pond(id))
	ui_layer.add_child(_inventory)
	wallpaper=PondWallpaper.new()
	wallpaper.name="Wallpaper"
	add_child(wallpaper)
	wallpaper.setup(self,font)
	_codex_notice=CodexNotice.new()
	_codex_notice.name="CodexNotice"
	add_child(_codex_notice)
	_empty_pond=PanelContainer.new()
	_empty_pond.name="EmptyPondActions"
	_empty_pond.position=Vector2(390,470)
	_empty_pond.custom_minimum_size=Vector2(500,0)
	_empty_pond.add_theme_stylebox_override("panel",PondUI.panel(PondUI.PAPER,20,12))
	var empty_box := VBoxContainer.new()
	empty_box.add_theme_constant_override("separation",12)
	_empty_pond.add_child(empty_box)
	empty_box.add_child(PondUI.heading("池塘里还没有鱼",22))
	_empty_pond_text=PondUI.label("",14,PondUI.MUTED)
	_empty_pond_text.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	empty_box.add_child(_empty_pond_text)
	var empty_actions := HBoxContainer.new()
	empty_actions.add_theme_constant_override("separation",12)
	empty_box.add_child(empty_actions)
	empty_actions.add_child(PondUI.action("去商店买鱼",_open_backyard_shop,"shop"))
	empty_actions.add_child(PondUI.action("从仓库放鱼",func():
		_open_management()
		_management._tabs.current_tab=0,"bag"))
	ui_layer.add_child(_empty_pond)
	for panel in [_backyard,_inventory,_management,_pond_menu,_codex,presentation.panel]:
		panel.visibility_changed.connect(_refresh_empty_pond)
	_refresh()

func _refresh_empty_pond() -> void:
	if _empty_pond==null: return
	_empty_pond.visible=pond!=null and pond.individuals.is_empty() and not _backyard.visible and not _inventory.visible and not _management.visible and not _pond_menu.visible and not _codex.visible and not presentation.panel.visible and (wallpaper==null or not wallpaper.is_active())
	_empty_pond_text.text="仓库已有 %d 条，可连续放入或批量放入。" % state.fish_stock.size() if not state.fish_stock.is_empty() else "去商店挑选幼苗，买入后在仓库放入这口池塘。"
	if pond!=null and bool(PondTypeCodex.get_def(pond.type_id).get("display",false)):
		_empty_pond_text.text="荣誉塘只接收成年鱼，请从仓库放入；幼苗需先在生产塘养成。"


func _on_food_selected(fid: String) -> void:
	_selected_food = fid
	_refresh()
	_close_pond_menu()


func _apply_environment_parameters() -> void:
	var preset := PondLandscape.selected_preset()
	if _environment_picker != null: _environment_picker.select(_environment_ids.find(str(preset.id)))
	water_mat.set_shader_parameter("bed_texture", PondLandscape.bed(WATER.size))
	water_mat.set_shader_parameter("bed_uv_scale", PondLandscape.uv_scale(WATER.size, PondLandscape.bed(WATER.size).get_size()))
	water_mat.set_shader_parameter("drift_strength", float(preset.get("drift_strength", 0.0007)))
	if bed_composer!=null:
		bed_composer.configure(WATER.size,presentation.tier if presentation!=null else "medium")
	water_mat.set_shader_parameter("veil_strength", float(preset.get("veil_strength", 0.1)))
	water_mat.set_shader_parameter("veil_color", Color(str(preset.veil_color)) if preset.has("veil_color") else Color(.055,.17,.16))
	water_mat.set_shader_parameter("murky_color", Color(str(preset.murky_color)) if preset.has("murky_color") else Color(.45,.42,.24))
	water_mat.set_shader_parameter("bed_grade_strength",float(preset.get("bed_grade_strength",1.0)))
	var shore: ShoreLayer=get_node_or_null("Shore")
	if shore!=null: shore.reload_environment()
	var lotus_surface: LotusSurface=get_node_or_null("LotusSurface")
	if lotus_surface!=null:
		lotus_surface.position=WATER.position
		lotus_surface.rebuild(WATER.size)
	if surface != null: surface.set_reflection(float(preset.get("reflection_strength",0.14)))
	if surface!=null and surface.wave!=null:
		var field: PondWaveField=surface.wave
		field.configure(field.grid.x,roundi(1.0/field.step_seconds),true)
	# Restore after theme/size changes and surface shader budget switches.
	var depth_enabled := PondLandscape._selected=="stream" and PondLandscape.shore_enabled
	var water_materials: Array=[water_mat]
	if surface!=null: water_materials.append(surface.surface_material)
	for mat in water_materials:
		mat.set_shader_parameter("has_terrain_depth",depth_enabled)
		if depth_enabled: mat.set_shader_parameter("terrain_depth",PondLandscape.terrain_texture(WATER.size))
	if presentation!=null: presentation.update_light(1.0,true)
	if flow != null: flow.configure(preset)


func _on_environment_selected(index: int) -> void:
	# The theme belongs to the pond's purchased type, never to a global preference.
	_environment_picker.select(_environment_ids.find(str(PondLandscape.selected_preset().id)))


# ------------------------------------------------------------ 后院切换（05 §4.5）

## 从后院进入某口塘：重绑当前塘 + 鱼群同步 + 关后院。
func _enter_pond(pond_id: String) -> void:
	if _backyard.is_busy(): return
	var target := state.pond_by_id(pond_id)
	if target == null:
		return
	pond = target
	state.current_pond_id = pond_id   # current 塘 = 最近进入的塘（后院「返回」目标）
	PondLandscape.select_pond(pond)
	_apply_environment_parameters()
	_backyard.can_leave = true        # 进过塘之后后院才有「返回」
	school.sync(pond)
	_backyard.close()
	_close_pond_menu()
	_management.hide()
	presentation.panel.hide()
	_hint.text = "已进入%s · 这口塘的岸线与池底会一直保留" % str(PondTypeCodex.get_def(pond.type_id).get("title","池塘"))
	_refresh()


func _close_backyard() -> void:
	if not state.ponds.is_empty():
		_backyard.close()
		_refresh()


## 从后院出门钓鱼（04 §2.1 入口拍板）：先存档成功才切场景（防丢档）；
## 钓鱼退出会自动存档并切回主场景（默认落回后院）。单写者：同一时刻只有一个场景存活。
func _go_fishing() -> void:
	if persistence_enabled and not SaveManager.save(state):
		_hint.text = "存档写入失败，请保持窗口打开后再出门钓鱼。"
		_backyard._notice.text = _hint.text
		return
	get_tree().change_scene_to_file("res://view/fishing/fishing.tscn")


## 后院事务完成（建塘/解锁/销毁/挽留成功）：当前塘可能刚被销毁 → 回退到第一口塘。
func _on_backyard_transaction(report: Dictionary) -> void:
	var current := state.pond_by_id(pond.id) if pond != null else null
	if current == null and not state.ponds.is_empty(): current = state.ponds[0]
	if current != pond:
		pond = current
		state.current_pond_id = pond.id if pond != null else ""
		# With no ponds left, keep the hidden scenery until a new pond is built.
		if pond != null:
			PondLandscape.select_pond(pond)
			_apply_environment_parameters()
		school.sync(pond)
	_backyard.can_leave = pond != null
	if persistence_enabled and not SaveManager.save(state):
		report["message"] = str(report.get("message",""))+"；存档写入失败，请保持窗口打开后重试保存。"
	_refresh()

## Render each real stage before running its synchronous work. No fake timer.
func _destroy_pond_from_backyard(pond_id: String) -> void:
	if _backyard.is_busy(): return
	_backyard.begin_destruction()
	await RenderingServer.frame_post_draw
	await get_tree().process_frame
	var report := PondMarket.destroy_pond(state,pond_id)
	if not bool(report.get("ok",false)):
		_backyard.end_destruction(report)
		return
	_backyard.set_destruction_progress(1,"正在更新池塘并保存变化…")
	await RenderingServer.frame_post_draw
	await get_tree().process_frame
	_on_backyard_transaction(report)
	_backyard.set_destruction_progress(2,"正在刷新后院…")
	await RenderingServer.frame_post_draw
	await get_tree().process_frame
	_backyard.end_destruction(report)


func close_backyard() -> void:
	if _backyard != null:
		_backyard.close()


# ------------------------------------------------------------ 交互

func _open_pond_menu() -> void:
	if _backyard.is_open(): return
	_close_codex()
	_management.hide()
	presentation.panel.hide()
	_refresh()
	_pond_menu.show()
	PanelMotion.fade_in(_pond_menu)

func _close_pond_menu() -> void:
	_pond_menu.hide()

func _open_backyard() -> void:
	_close_pond_menu()
	_management.hide()
	presentation.panel.hide()
	_backyard.open()

func _open_backyard_shop() -> void:
	var source := pond.id if pond!=null and (not _backyard.is_open() or _inventory._preferred_pond_id.is_empty()) else ""
	_open_backyard()
	_inventory.open_for(state,true,source)

func _open_backyard_warehouse() -> void:
	var source := pond.id if pond!=null and (not _backyard.is_open() or _inventory._preferred_pond_id.is_empty()) else ""
	_open_backyard()
	_inventory.open_for(state,false,source)

func _on_inventory_transaction(report: Dictionary) -> void:
	school.sync(pond)
	if persistence_enabled and not SaveManager.save(state):
		report["message"]=str(report.get("message",""))+"；存档失败，请保持窗口打开。"
	_backyard.rebuild()
	_refresh()


func _open_codex() -> void:
	_close_pond_menu()
	_management.hide()
	presentation.panel.hide()
	_codex.open()

func _close_codex() -> void:
	if _codex != null:
		_codex.close()

func _open_settings() -> void:
	_close_codex()
	_close_pond_menu()
	_management.hide()
	presentation.panel.show()
	PanelMotion.fade_in(presentation.panel)

func _open_wallpaper_settings() -> void:
	wallpaper.open_settings()

func _open_management() -> void:
	if pond != null:
		_close_codex()
		_backyard.close()
		_close_pond_menu()
		presentation.panel.hide()
		_management.open_for(state, pond.id)
		_management._tabs.current_tab = 1
		PanelMotion.fade_in(_management)

func _open_breeding() -> void:
	_open_management()
	_management._tabs.current_tab = 3

func _open_hatched_fish() -> void:
	if pond==null or _management.recent_hatch_count(state,pond.id)==0:
		for target in state.ponds:
			if _management.recent_hatch_count(state,target.id)>0:
				_enter_pond(target.id)
				break
	_open_management()
	_management.show_hatched_fish()


func _on_market_transaction(report: Dictionary) -> void:
	# A zero-hour milestone brood hatches inside its confirmation transaction.
	var hatches := state.take_hatched_uids()
	if not hatches.is_empty():
		_management.note_hatched(hatches)
		if _management.visible: _management.rebuild()
	school.sync(pond)
	_hint.text = str(report.message)
	if persistence_enabled and not SaveManager.save(state):
		_hint.text += "（存档写入失败，请保持窗口打开。）"
		if _management.visible: _management._show_notice(_hint.text)
	_refresh()


func _unhandled_key_input(event: InputEvent) -> void:
	if _save_recovery!=null: return
	if _backyard != null and _backyard.is_busy(): return
	if wallpaper!=null and wallpaper.is_active(): return
	if not event is InputEventKey or not event.pressed or event.is_echo(): return
	if presentation!=null and presentation.startup_settings!=null and presentation.startup_settings.visible: return
	var focus := get_viewport().gui_get_focus_owner()
	if (focus is LineEdit or focus is TextEdit) and not event.is_action_pressed("ui_cancel"): return
	if _visit_dialog.visible or wallpaper.dialog.visible or wallpaper.failure_dialog.visible or (_save_error_dialog!=null and _save_error_dialog.visible): return
	if _management._journal.visible and not event.is_action_pressed("ui_cancel"): return
	if event.is_action_pressed("ui_cancel"):
		if _inventory.visible:
			if _inventory._destination.visible: _inventory.cancel_destination()
			else: _inventory.hide()
		elif _management.visible: _management.hide()
		elif presentation.panel.visible: presentation.panel.hide()
		elif _pond_menu.visible: _close_pond_menu()
		elif _codex.visible: _close_codex()
		elif _backyard.is_open(): _close_backyard()
		else: _open_pond_menu()
		get_viewport().set_input_as_handled()
	elif not _backyard.is_open() and not _visit_dialog.visible:
		if event.keycode == KEY_M: _open_management()
		elif event.keycode == KEY_O: _open_settings()
		elif event.keycode == KEY_F: _open_pond_menu()
		elif event.keycode >= KEY_1 and event.keycode <= KEY_9:
			var food_ids := FoodsCodex.ids()
			var index := int(event.keycode) - KEY_1
			if index < food_ids.size():
				_on_food_selected(str(food_ids[index]))
				(_food_buttons[str(food_ids[index])] as Button).button_pressed = true
		elif OS.is_debug_build() and event.keycode == KEY_F9:
			debug_inject_visit()
		elif OS.is_debug_build() and event.keycode == KEY_F10:
			debug_clear_visit()
		else: return
		get_viewport().set_input_as_handled()

func _gui_input(event: InputEvent) -> void:
	if _save_recovery!=null: return
	if wallpaper!=null and wallpaper.is_active(): return
	if _backyard != null and _backyard.is_open():
		return  # 后院全屏层自持输入（mouse_filter STOP），塘视图不响应
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if _pond_menu.visible or presentation.panel.visible or _management.visible:
			get_viewport().set_input_as_handled()
			return
		var local := (event as InputEventMouseButton).position - WATER.position
		if school.visitor_hit(local):
			_open_visit_panel()   # 点中访客鱼/光圈 → 挽留面板（优先于投喂，判定半径宽松）
		elif PondLandscape.is_swimmable(local, WATER.size):
			_try_feed(local)
		get_viewport().set_input_as_handled()


# ------------------------------------------------------------ 访客挽留（05 §5.5）

## 挽留面板：展示快照个体信息 + 挽留花费；取消 = 什么都不做（停留期过自行离开）。
func _open_visit_panel() -> void:
	if pond == null or pond.pending_visit.is_empty():
		return
	_close_pond_menu()
	var snap: Variant = pond.pending_visit.get("individual")
	if typeof(snap) != TYPE_DICTIONARY:
		return
	var ind := Individual.from_dict(snap as Dictionary)
	if not ind.is_valid():
		return
	var sp := SpeciesCodex.get_def(ind.species_id)
	var cost := Economy.val("visit", "retain_cost", 50.0)
	var accl := int(Economy.val("wild_acclimation", "sell_unlock_hours", 48.0))
	var left := float(pond.pending_visit.get("expires_hours", 0.0))
	var is_rare := str(pond.pending_visit.get("rarity_tier", "common")) == "rare"
	_visit_dialog.title = "稀客到访" if is_rare else "野生鱼到访"
	var opener := "一位难得的稀客——野生%s游进了塘里！这样姿色的鱼，随波而过便不再来。" if is_rare else "一条野生%s游进了塘里！"
	_visit_dialog.dialog_text = (opener
		+ "\n\n体型成长度 %.0f%%｜预计 %.1f 小时后自行离开\n\n挽留花费 ¥%.0f，入塘后 %d 小时内不可出售（适应期）。\n不挽留的话，它停留期过会自己游走。") % [
		str(sp.get("title", ind.species_id)), ind.growth * 100.0, left, cost, accl]
	_visit_dialog.ok_button_text = "挽留 ¥%.0f" % cost
	_visit_confirmation_uid=ind.uid
	_visit_confirmation_pond_id=pond.id
	_visit_confirmation_text=_visit_dialog.dialog_text
	_visit_dialog.get_ok_button().disabled=false
	_visit_dialog.popup_centered()


func _on_visit_retain() -> void:
	if _visit_confirmation_uid.is_empty(): return
	if pond==null or pond.id!=_visit_confirmation_pond_id or str(pond.pending_visit.get("individual",{}).get("uid",""))!=_visit_confirmation_uid:
		_visit_dialog.dialog_text="这位访客已离开或发生变化，请关闭后重新查看。"
		_visit_dialog.get_ok_button().disabled=true
		return
	var report := PondMarket.retain_visit(state, pond.id)
	_hint.text = str(report.get("message", ""))
	if not bool(report.get("ok",false)):
		_visit_dialog.dialog_text=_visit_confirmation_text+"\n\n"+_hint.text
		return
	if bool(report.get("ok", false)):
		_visit_dialog.hide()
		_visit_confirmation_uid=""
		_visit_confirmation_pond_id=""
		school.sync(pond)   # 清掉访客视图，鱼以正式个体入塘
		# 入塘动效：塘心金色涟漪环 + 水面波纹（docs/32 阶段4，纯 view）
		RetainRipple.spawn(self, WATER.position + WATER.size * 0.5)
		surface.emit_impact(WATER.size * 0.5)
		if persistence_enabled and not SaveManager.save(state):
			_hint.text += "（存档写入失败，请保持窗口打开。）"
			_show_save_error("挽留已在本次会话完成，但存档写入失败。请保持窗口打开后重试保存。")
	_refresh()


## 普通窗口点击真实投喂；桌面点击是免费的观赏投喂，不产生养成收益。
## 点击水域：库存够 → 投喂（真实消耗 + sim 结算 + 鱼群聚集 + 涟漪）；
## 不够 → 逗鱼（纯 view：涟漪 + 逃逸，05 §6.6 白名单行为，零 sim 状态）。
func _try_feed(local: Vector2) -> void:
	if pond == null:
		return
	if wallpaper!=null and wallpaper.mode==PondWallpaper.Mode.WALLPAPER:
		# No inventory debit or Pond.feed: cosmetic pellets cannot mint nutrition.
		school.feed_at(local,FishSchool.FOOD_PER_SCOOP*8)
		_add_ripple(local)
		_hint.text="桌面观赏投喂：不消耗饵料，保留追食互动；不增加营养或选育收益。"
		_refresh()
		return
	# 展示塘零维护（docs/36 §6，main.gd 最小挂接）：荣誉塘不喂食，
	# 防止 take_food 先扣库存后 feed() 零结算的浪费（权威拦截在 Pond.feed 早退）。
	if bool(PondTypeCodex.get_def(pond.type_id).get("display", false)):
		_hint.text = "荣誉堂零维护，鱼儿不需要投喂。"
		return
	if state.take_food(_selected_food, 1):
		var report := pond.feed(_selected_food, 1)
		school.feed_at(local)
		_add_ripple(local)
		_hint.text = "投喂 %s｜吃到 %d 条，残饵 %.1f" % [
			FoodsCodex.get_def(_selected_food).get("title", _selected_food),
			int(report["eaten"]), float(report["leftover"])]
	else:
		# 逗鱼反馈分级（docs/38）：目标鱼休眠 → 逃逸迟缓（KoiView 同源速度衰减）+ 小涟漪 + 专文案。
		var dormant := school.startle_target_dormant(local)
		school.startle_at(local)
		_add_ripple(local, 0.45 if dormant else 1.0)   # 涟漪大小【待标定】归 06
		_hint.text = "鱼儿睡得正香，被你吵醒了" if dormant else "库存不足，逗了逗鱼"
	_refresh()


func _spawn_demo_koi() -> void:
	if pond == null or not pond.can_accept(1):
		return
	var ind := Individual.new_wild("koi")
	# 随机花色：rarity_weight 直接当权重（越大越常见，02 变异推导同源）
	for locus in ind.genotype.keys():
		var pool: Array = LociCodex.get_locus(str(locus)).get("alleles", [])
		var a := _weighted_allele(pool)
		var b := _weighted_allele(pool)
		ind.genotype[str(locus)] = [a, b]
	if pond.add_individual(ind):
		state.record_codex(ind)
		_refresh()


func _weighted_allele(pool: Array) -> String:
	var total := 0.0
	for a in pool:
		total += maxf(1.0, float(a.get("rarity_weight", 100)))
	var roll := randf() * total
	for a in pool:
		roll -= maxf(1.0, float(a.get("rarity_weight", 100)))
		if roll <= 0.0:
			return str(a.get("id", ""))
	return str(pool[0].get("id", "")) if not pool.is_empty() else ""


# ------------------------------------------------------------ 涟漪

func _add_ripple(local: Vector2, strength: float = 1.0) -> void:
	surface.emit_impact(local, strength)


# ------------------------------------------------------------ 推进与状态

func _step_simulation(hours: float) -> int:
	var unattended := wallpaper!=null and wallpaper.is_active()
	# 壁纸沿用同一模拟进程，但不能继承全 UI 的捕食许可与访客倒计时。
	return state.step(hours, not unattended, unattended)


func _process(delta: float) -> void:
	if _save_recovery!=null: return
	if _step_simulation(delta / 3600.0) > 0:
		_management.note_hatched(state.take_hatched_uids())
		school.sync(pond)
		if _management.visible: _management.rebuild()
		_hint.text = "鱼苗孵化入塘了，可以在管理面板查看亲代与花色。"
	_consume_predation_events()
	state.settled_at = maxf(state.settled_at, Time.get_unix_time_from_system())

	_save_timer += delta
	if _save_timer >= AUTOSAVE_SEC:
		_save_timer = 0.0
		if persistence_enabled:
			var saved := SaveManager.save(state)
			if not saved and not _autosave_failed:
				_show_save_error("自动保存失败，请保持窗口打开，修复存储空间或权限后重试。")
			_autosave_failed=not saved

	_ui_timer += delta
	if _ui_timer >= 0.5:
		_ui_timer = 0.0
		if water_mat != null:
			water_mat.set_shader_parameter("quality", _quality())
			surface.surface_material.set_shader_parameter("quality", _quality())
		_refresh()


func _quality() -> float:
	return pond.water_quality if pond != null else 1.0


## 捕食瞬时通知消费（仿 hatched：view 消费后清）。
## 叙事拍板（01 §6.2）：安静消失 + 一句低调提示，不弹窗不渲染。
func _consume_predation_events() -> void:
	for p in state.ponds:
		if p.predation_events.is_empty():
			continue
		if pond != null and str(p.id) == str(pond.id):
			_hint.text = "塘里的小鱼苗少了一条……"
		p.predation_events.clear()


func _stock(fid: String) -> int:
	return int(state.food_stock.get(fid, 0))


func _refresh() -> void:
	_refresh_empty_pond()
	if _codex_notice!=null: _codex_notice.observe(state,wallpaper==null or not wallpaper.is_active())
	if _weather_picker != null: _weather_picker.select(_weather_ids.find(weather.mode))
	for fid in _food_buttons:
		(_food_buttons[fid] as Button).text = "%s\n余量 %d" % [
			FoodsCodex.get_def(str(fid)).get("title", str(fid)), _stock(str(fid))]
		(_food_buttons[fid] as Button).tooltip_text = "库存已空，可在后院商店补货；点击水面仍可逗鱼" if _stock(str(fid)) == 0 else "选择后点击水面投喂，每次消耗 1 把"
	var n := pond.individuals.size() if pond != null else 0
	_info.text = "%.1f" % state.gold
	_stat_fish.text = str(n)
	_stat_quality.text = "%d%%" % roundi(_quality() * 100.0)
	if _visit_badge != null:
		_visit_badge.visible = pond != null and not pond.pending_visit.is_empty()
		_visit_badge.text = "稀客到访 · 点击挽留" if pond != null and str(pond.pending_visit.get("rarity_tier", "common")) == "rare" else "野生鱼到访 · 点击挽留"
	if n == 0:
		_hint.text = "塘里还没有鱼，可以从共享仓库放入，或去后院商店买苗。"
	elif _hint.text.begins_with("塘里还没有鱼"):
		_hint.text = ""
	if _new_fish_button!=null and _management!=null:
		var count := 0
		for target in state.ponds: count+=_management.recent_hatch_count(state,target.id)
		_new_fish_button.visible=count>0
		_new_fish_button.text="查看新孵化鱼（%d）" % count


# ------------------------------------------------------------ 整应用单实例（docs/25 §5，25 §2「存档单写者」落点）

## 127.0.0.1 回环端口锁：listen 失败 = 已有实例。探针实证 Godot 的
## OS.is_process_running() 对外部进程恒 false（不能用于 PID 存活检测）、
## FileAccess 写打开为全共享（锁文件句柄独占不成立），故选端口锁：
## 进程崩溃端口自动释放，无残留、无 abandoned 语义负担。
## 只挂在正常游戏启动路径：非 headless 且非 --script（探针实证 --script
## 参数保留在 OS.get_cmdline_args() 中）；selftest / wallpaper_test 等
## 工具脚本与 headless 冒烟不受锁阻塞。壁纸态是同一进程的窗口角色
## （25 §2），锁天然覆盖。
func _acquire_single_instance() -> bool:
	# The diagnostic scene uses an in-memory pond and must not acquire the
	# normal game's save-writer lock when instantiating its demonstration scene.
	if get_tree().root.has_meta("igpu_probe_running"):
		return true
	if DisplayServer.get_name() == "headless":
		return true
	var args := OS.get_cmdline_args()
	if args.has("--script") or args.has("-s"):
		return true
	if not SaveManager.acquire_instance(LOCK_PORT):
		_lock_server = null
		push_error("[Main] 摸鱼塘已在运行，本实例退出。")
		OS.alert("摸鱼塘已在运行，不能同时开两个。", "摸鱼塘")
		get_tree().quit(1)
		return false
	_lock_server=SaveManager._instance_lock
	return true


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		if _save_recovery==null and persistence_enabled and state!=null and not SaveManager.save(state):
			_show_save_error("存档写入失败，已取消退出。请保持窗口打开，修复存储空间或权限后重试。")
			return
		if wallpaper!=null: wallpaper.shutdown()
		if _lock_server != null:
			_lock_server.stop()
			_lock_server = null
		get_tree().quit()

func _show_save_error(message: String) -> void:
	if _save_error_dialog==null:
		_save_error_dialog=AcceptDialog.new()
		_save_error_dialog.title="未能保存进度"
		add_child(_save_error_dialog)
		_save_recheck=_save_error_dialog.add_button("重新检查存档",true,"recheck")
		_save_error_dialog.custom_action.connect(func(_action: StringName):
			if SaveManager.recheck_recovery(): _save_error_dialog.hide()
			else: _save_error_dialog.dialog_text="原文件仍受保护，当前内存进度保留。请修复文件、空间或权限后重新检查。")
	_save_recheck.visible=SaveManager.needs_recovery()
	if SaveManager.needs_recovery(): message+="\n原文件受保护，当前内存进度保留。手动修复文件后可重新检查，再重试保存。"
	_save_error_dialog.dialog_text=message
	_save_error_dialog.popup_centered()


## screenshot.gd 演示入口：放满一塘鱼 + 中央投喂，供第二张截图。
func demo_fill() -> void:
	if pond == null:
		return
	while pond.can_accept(1):
		var ind := Individual.new_wild("koi")
		ind.growth = randf_range(0.15, 0.9)  # 演示：大小差异（正式成长走 01 §7 速率）
		for locus in ind.genotype.keys():
			var pool: Array = LociCodex.get_locus(str(locus)).get("alleles", [])
			ind.genotype[str(locus)] = [_weighted_allele(pool), _weighted_allele(pool)]
		if not pond.add_individual(ind):
			break
		state.record_codex(ind)
	school.sync(pond)
	school.feed_at(WATER.size * 0.5)
	_add_ripple(WATER.size * 0.5)


## screenshot.gd 演示入口：注入一条到访鱼（仅内存，不落档；截完由 debug_clear_visit 清除）。
func debug_inject_visit() -> void:
	if pond == null:
		return
	var ind := Individual.new_wild("koi")
	for locus in ind.genotype.keys():
		var pool: Array = LociCodex.get_locus(str(locus)).get("alleles", [])
		ind.genotype[str(locus)] = [_weighted_allele(pool), _weighted_allele(pool)]
	pond.pending_visit = {
		"pool_id": "stream_visit",
		"expires_hours": 5.0,
		"individual": ind.to_dict(),
	}
	school.sync(pond)


func debug_clear_visit() -> void:
	if pond != null:
		pond.pending_visit = {}
		school.sync(pond)


func _test_path(path: String) -> String:
	var normalized := path.replace("\\","/").simplify_path().trim_suffix("/")
	return normalized.to_lower() if OS.get_name()=="Windows" else normalized
