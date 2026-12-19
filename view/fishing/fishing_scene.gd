## 野钓点场景（04 §2/§2.1/§6/§6.1）—— 自包含：从本场景根启动，不往主场景挂任何节点。
##
## 构图三段（岸上主视角 ~45° 俯角，2D 分层 + 近大远小，禁 3D）：
##   远景 = 天空渐变 + 日光 + 对岸剪影 + 晨雾（氛围由 view/fishing/ambience.json 驱动）；
##   中景 = 前方水面（复用 view/water.gdshader，只读引用）+ 水下鱼影 + 浮标 + QTE 舞台；
##   前景 = 岸边站位（画外竿线 + 岸边植被，植被按氛围变化）。
## 鱼影大小 = 池条目 size_range 上沿预览（钓前唯一可见信息）；咬钩的鱼影靠向浮标。
##
## 表现流程：选饵 → 抛竿（拟饵抛物线 + 入水涟漪）→ 等待（浮标轻点、鱼影游弋）
##   → 咬钩高亮 → QTE（默认 3~5s / fight 拉锯：鱼影反向挣脱、线绷紧、变向浮标位移）
##   → 出水展示卡（入塘 / 放生 / 杂物去向）。
##
## 两种运行方式：
##   嵌入：外部先 attach_state(state) 再 add_child(self)，退出只发 exit_requested；
##   独立：直接实例化/切换到本场景，_ready 自动载档，退出存档并切回主场景。
class_name FishingScene
extends Control

signal exit_requested

const HORIZON_Y := 300.0
const WATER_RECT := Rect2(0, 300, 1280, 420)
const BANK_Y := 648.0
const BOBBER_REST := Vector2(640, 468)
const ROD_TIP := Vector2(640, 738)
const Landscape = preload("res://view/fishing/fishing_landscape.gd")
const CAST_TIME := 0.55

## 氛围缺键兜底（与 ambience.json baseline 同构；畸形数据降级不 crash 的最后一层）。
const AMB_DEFAULTS := {
	"sky_top": "#8fb4bc", "sky_bottom": "#d8d8c4", "mist": 0.25,
	"sun_pos": [0.68, 0.22], "sun_color": "#f6f0da", "sun_glow": 0.35,
	"far_shore": "#44544a", "shore_reflect": 0.3,
	"water_far": "#9cc4b8", "water_near": "#2d5a56",
	"ambient": "#cfd8d2", "light_dir": [-0.4, -0.5, 0.8],
	"veg": "grass", "veg_tint": "#3f5238", "bank": "#5a4a38", "bank_top": "#6d5c46",
	"veil": 0.35, "shafts": 0.0,
}

## 画质档 → 波场网格/频率与 shader 质量（docs/22 §1 档位纪律）。
const BUDGET_TIERS := {
	"low": {"cols": 128, "hz": 15, "quality": 0.4},
	"medium": {"cols": 192, "hz": 30, "quality": 0.75},
	"high": {"cols": 256, "hz": 30, "quality": 1.0},
}
const DEFAULT_TIER := "medium"   # 22 §7.2：旧档未生效占位 → 中档

## 45° 岸上视角透视（docs/18 §钓鱼场景透视映射）：波物理住在更深的世界平面，屏幕只是投影。
## 世界深度(u) = PERSP_FAR_GAIN·(1/u−1) + (PERSP_RATE_NEAR−PERSP_FAR_GAIN)·(1−u)，u=屏比（0=远岸 1=近岸）。
## 近岸纵向压缩 = 1/PERSP_RATE_NEAR ≈ sin(俯角)（45°≈1.41）；远处压缩剧增，透视强度由 PERSP_FAR_GAIN 调。
const PERSP_RATE_NEAR := 1.35
const PERSP_FAR_GAIN := 0.35
const PERSP_WORLD_DEPTH := 2.5
## 波场世界尺寸：x 与屏幕 1:1，y 为透视展开后的世界深度（网格 cell 保持方形，波速各向同性不破）。
const WAVE_WORLD_SIZE := Vector2(WATER_RECT.size.x, WATER_RECT.size.y * PERSP_WORLD_DEPTH)

var state: GameState

var _spot_id := ""
var _bait_id := "staple"
var _phase := "idle"              # idle / casting / waiting / qte / landing / result
var _wait_left := 0.0
var _wait_total := 0.0
var _cast_t := 0.0
var _cast_from := ROD_TIP
var _cast_to := BOBBER_REST
var _qte: Dictionary = {}
var _catch_entry: Dictionary = {}
var _pending_ind: Individual = null
var _embedded := false
var _leaving := false
var _release_button: Button
var _dismiss_button: Button
var _save_error_dialog: AcceptDialog
var _save_recheck: Button
var _save_recovery: SaveRecoveryDialog
var _exit_dialog: ConfirmationDialog
var _exit_action := ""
var _exit_fish: Individual
var _restore_auto_quit := false
var _bite_flash := 0.0
var _bobber_lunge := 0.0
var _fake_prev := 0.0             # 假信号视觉的上升沿检测
var _landing_t := 0.0             # 提竿命中：鱼影拉出水面的动画进度
var _pending_roll := {}           # 预告段提前 roll 的本竿结果（咬钩前鱼影有戏可演）
var _approach := false            # 预告段：鱼影游向浮标（等待期参与感，动森式）
var _approach_span := 1.0         # 预告段时长（秒），驱动进度与等待倒计时严格同步
var _approach_from := Vector2.ZERO
var _guide_first := true          # 操作引导只给首竿，之后咬钩只报"！！！"
const APPROACH_TIME := 2.2        # 预告段目标时长（秒）；短等待自动压缩
var _landing_from := Vector2.ZERO
var _wave: PondWaveField = null    # 共享 GPU 波场（docs/18，只读复用 PondWaveField）
var _weather := ""                # 天气覆盖（""=晴 / drizzle / rain）；正式接入见需求单
var _flow_t := 0.0
var _rain_acc := 0.0
var _fight_inject_acc := 0.0
var _rain_impact := 0.0           # 落水注入率（data/weather.json impact_per_second）
var _quality := 1.0

var _amb: Dictionary = AMB_DEFAULTS.duplicate(true)

# 场景节点
var _reflection_viewport: SubViewport
var _reflection_landscape: Node2D
var _landscape: Node2D
var _bank_mat: ShaderMaterial
var _bank_surface: ColorRect
var _bank_landscape: Node2D
var _water_landscape: Node2D
var _shared_bank: FishingDecorations
var _decoration_flow: PondFlow
var _sky: TextureRect
var _sun_glow: Sprite2D
var _sun: Polygon2D
var _far_shore: Polygon2D
var _reflection: Polygon2D
var _mists: Array = []
var _water: ColorRect
var _water_base: ColorRect
var _water_mat: ShaderMaterial
var _shimmers: Array = []
var _shadow_layer: Node2D
var _shadows: Array = []          # {node, entry, size, home, phase, speed}
var _target_shadow: Dictionary = {}
var _ripple_layer: Node2D
var _ripples: Array = []          # {node, life, strength}
var _line: Line2D
var _bobber: Node2D
var _bait_dot: Polygon2D
var _veg: Node2D
var _veg_sway: Array = []         # {node, amp, phase}

# UI 节点
var _spot_picker: OptionButton
var _bait_picker: OptionButton
var _pond_picker: OptionButton
var _cast_button: Button
var _status: Label
var _qte_box: Control
var _track: Control
var _progress_fill: ColorRect
var _tension_fill: ColorRect
var _zone: ColorRect
var _needle: ColorRect
var _stamina_fill: ColorRect
var _fight_hint: Label
var _result_box: PanelContainer
var _result_title: Label
var _result_label: Label
var _keep_button: Button
var _codex_notice: CodexNotice


## 嵌入模式由外部注入运行状态；独立模式 _ready 自动载档。
func attach_state(s: GameState) -> void:
	state = s
	_embedded = true


func _ready() -> void:
	_restore_auto_quit=_embedded and get_tree().auto_accept_quit
	get_tree().auto_accept_quit=false
	if not _embedded and not SaveManager.acquire_instance():
		push_error("[Fishing] 摸鱼塘已在运行，本实例退出。")
		OS.alert("摸鱼塘已在运行，不能同时开两个。","摸鱼塘")
		get_tree().quit(1)
		return
	if state == null:
		state = SaveManager.load_or_new()
		if SaveManager.needs_recovery():
			set_process(false)
			_save_recovery=SaveRecoveryDialog.new()
			add_child(_save_recovery)
			_save_recovery.resolved.connect(func(): get_tree().reload_current_scene())
			_save_recovery.exit_requested.connect(func(): get_tree().quit())
			return
	# 根 Control 必须 IGNORE，否则全屏 STOP 吃掉一切鼠标点击，_unhandled_input 收不到
	# （提竿单击失效的根因；fight 不受影响是因为它轮询 is_mouse_button_pressed）
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_scene()
	_build_ui()
	_codex_notice=CodexNotice.new()
	_codex_notice.name="CodexNotice"
	add_child(_codex_notice)
	_codex_notice.observe(state)
	if FishingSpotsCodex.ids().is_empty():
		_status.text = "没有可用的野钓点"
		_cast_button.disabled = true
		return
	_spot_id = str(FishingSpotsCodex.ids()[0])
	_refresh_pickers()
	_apply_ambience()
	_rebuild_shadows()
	_setup_wave()
	_weather = str(state.preferences.get("weather_id", "clear"))  # 天气对接（2026-10-02）：读存档偏好，与主场景选择器同源
	apply_weather(_weather)


## 共享 GPU 波场（docs/18）：PondWaveField 参数化 setup，直接实例化共用，不改源文件。
## 岸上 45° 视角：波场世界按透视展开加深（WAVE_WORLD_SIZE），岸线测试在世界坐标留远岸/近岸吸收带
## （世界顶部远岸 14px、近岸 8px）；屏幕↔世界映射见 _screen_to_wave_y / fishing_water.gdshader persp_v。
func _setup_wave() -> void:
	var tier: Dictionary = BUDGET_TIERS.get(
		str(state.preferences.get("budget_tier", DEFAULT_TIER)), BUDGET_TIERS[DEFAULT_TIER])
	_quality = float(tier["quality"])
	_water_mat.set_shader_parameter("quality", _quality)
	_water_mat.set_shader_parameter("persp_rate_near", PERSP_RATE_NEAR)
	_water_mat.set_shader_parameter("persp_far_gain", PERSP_FAR_GAIN)
	_water_mat.set_shader_parameter("persp_world_depth", PERSP_WORLD_DEPTH)
	_wave = PondWaveField.new()
	_wave.name = "FishingWaveField"
	add_child(_wave)
	_wave.setup(WAVE_WORLD_SIZE,
		func(p: Vector2) -> bool: return p.y > 14.0 and p.y < WAVE_WORLD_SIZE.y - 8.0,
		_water_mat, int(tier["cols"]), int(tier["hz"]))


## 天气接入（覆盖通道）：雨天的天色压暗走 shader rain_amount，落水注入走波场。
## 正式接入路径：主场景把 PondWeather 当前模式传入（见需求单），本入口保持不变。
func apply_weather(mode: String) -> void:
	_weather = mode if mode in ["", "drizzle", "rain"] else ""
	var rain_amount := float({"": 0.0, "drizzle": 0.4, "rain": 1.0}.get(_weather, 0.0))
	_water_mat.set_shader_parameter("rain_amount", rain_amount)
	var dim := 1.0 - 0.2 * rain_amount
	_sky.modulate = Color(dim, dim, dim)
	_landscape.modulate = Color(dim, dim, dim)
	_bank_landscape.modulate = Color(dim, dim, dim)
	_bank_surface.modulate = Color(dim, dim, dim)
	_water_landscape.modulate = Color(dim, dim, dim)
	_veg.modulate = Color(dim, dim, dim)
	_shared_bank.modulate = Color(dim,dim,dim)
	_decoration_flow.configure({"wind_direction":[0.85,0.3],"wind_speed":10.0+rain_amount*4.0,"current_speed":2.0})
	_sun.modulate = Color(1, 1, 1, 1.0 - 0.7 * rain_amount)
	_sun_glow.self_modulate = Color(1, 1, 1, 1.0 - 0.8 * rain_amount)
	var rates := {"": 0.0, "drizzle": 2.0, "rain": 3.0}
	_rain_impact = float(rates.get(_weather, 0.0))
	if _weather == "":
		_rain_acc = 0.0


# ------------------------------------------------------------ 场景组装（三段构图）

func _build_scene() -> void:
	# --- 远景：天空渐变 + 日光 + 对岸剪影 + 雾 ---
	_sky = TextureRect.new()
	_sky.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sky.position = Vector2.ZERO
	_sky.size = Vector2(1280, HORIZON_Y + 8)
	add_child(_sky)
	_sun_glow = Sprite2D.new()
	var halo_gradient := Gradient.new()
	halo_gradient.colors = PackedColorArray([Color.WHITE, Color(1, 1, 1, 0)])
	var halo := GradientTexture2D.new()
	halo.width = 256
	halo.height = 256
	halo.gradient = halo_gradient
	halo.fill = GradientTexture2D.FILL_RADIAL
	halo.fill_from = Vector2(0.5, 0.5)
	halo.fill_to = Vector2(0.5, 1.0)
	_sun_glow.texture = halo
	add_child(_sun_glow)
	_sun = _circle_poly(1.0)
	add_child(_sun)
	_far_shore = Polygon2D.new()
	_far_shore.polygon = _shore_shape(26.0)
	add_child(_far_shore)
	_reflection = Polygon2D.new()
	_reflection.polygon = _shore_shape(26.0)
	add_child(_reflection)
	_far_shore.visible = false
	_reflection.visible = false
	_landscape = Landscape.new()
	add_child(_landscape)
	# Render the same woodland once for a matching, distorted water reflection.
	_reflection_viewport = SubViewport.new()
	_reflection_viewport.size = Vector2i(1280, 300)
	_reflection_viewport.transparent_bg = true
	_reflection_viewport.disable_3d = true
	_reflection_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(_reflection_viewport)
	_reflection_landscape = Landscape.new()
	_reflection_viewport.add_child(_reflection_landscape)
	for i in 2:
		var mist := TextureRect.new()
		mist.texture = _soft_gradient(Color.WHITE)
		mist.mouse_filter = Control.MOUSE_FILTER_IGNORE
		mist.size = Vector2(1500, 34.0 + 14.0 * i)
		mist.position = Vector2(-100, HORIZON_Y - 46.0 + 26.0 * i)
		add_child(mist)
		_mists.append(mist)

	# --- 中景：前方水面（真波场：共享 PondWaveField 驱动，docs/18） ---
	# 垫底水色渐变：波场掩码在岸缘羽化时透出的是水色而非场景底色（消除硬边框）
	_water_base = ColorRect.new()
	_water_base.position = WATER_RECT.position
	_water_base.size = WATER_RECT.size
	_water_base.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_water_base)
	_water = ColorRect.new()
	_water.position = WATER_RECT.position
	_water.size = WATER_RECT.size
	_water.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_water_mat = ShaderMaterial.new()
	_water_mat.shader = load("res://view/fishing/fishing_water.gdshader")
	var noise := FastNoiseLite.new()
	noise.seed = 2048
	noise.frequency = 0.025
	var texture := NoiseTexture2D.new()
	texture.width = 256
	texture.height = 256
	texture.seamless = true
	texture.noise = noise
	_water_mat.set_shader_parameter("normal_noise", texture)
	_water_mat.set_shader_parameter("shore_texture", _reflection_viewport.get_texture())
	_water_mat.set_shader_parameter("water_size", WATER_RECT.size)
	_water_mat.set_shader_parameter("flow_time", 0.0)
	_water.material = _water_mat
	add_child(_water)
	_water_landscape = FishingDecorations.new()
	add_child(_water_landscape)
	for i in 4:
		var strip := ColorRect.new()
		strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		strip.size = Vector2(140.0 + 40.0 * i, 2.5)
		add_child(strip)
		_shimmers.append(strip)
	_shadow_layer = Node2D.new()
	add_child(_shadow_layer)
	_ripple_layer = Node2D.new()
	add_child(_ripple_layer)

	# --- 竿线 / 浮标 / 拟饵（QTE 舞台） ---
	_line = Line2D.new()
	_line.width = 1.2
	_line.antialiased = true
	_line.default_color = Color(0.92, 0.9, 0.82, 0.75)
	add_child(_line)
	_bobber = Node2D.new()
	_bobber.visible = false
	var bob_body := _circle_poly(1.0)
	bob_body.color = Color("#d8544a")
	bob_body.scale = Vector2(7, 6)
	_bobber.add_child(bob_body)
	var bob_top := _circle_poly(1.0)
	bob_top.color = Color("#f2ede0")
	bob_top.scale = Vector2(4, 4)
	bob_top.position = Vector2(0, -8)
	_bobber.add_child(bob_top)
	var bob_stick := Line2D.new()
	bob_stick.points = PackedVector2Array([Vector2(0, -12), Vector2(0, -20)])
	bob_stick.width = 2.0
	bob_stick.default_color = Color("#e8e2d2")
	_bobber.add_child(bob_stick)
	add_child(_bobber)
	_bait_dot = _circle_poly(1.0)
	_bait_dot.color = Color("#f2e9c9")
	_bait_dot.scale = Vector2(4, 4)
	_bait_dot.visible = false
	add_child(_bait_dot)

	# --- 前景：无人称岸边视角，鱼线从画外进入 ---
	_bank_surface = ColorRect.new()
	_bank_surface.position = Vector2(0, 610)
	_bank_surface.size = Vector2(1280, 110)
	_bank_surface.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bank_mat = ShaderMaterial.new()
	_bank_mat.shader = preload("res://view/fishing/fishing_bank.gdshader")
	_bank_surface.material = _bank_mat
	add_child(_bank_surface)
	_bank_landscape = Node2D.new()
	add_child(_bank_landscape)
	var shore_art := load("res://assets/fishing/shore-ink-v2.png") as Texture2D
	# Separate corner regions retain the painted proportions and the central opening.
	for side in 2:
		var region := AtlasTexture.new()
		region.atlas = shore_art
		region.region = Rect2(0, 0, 660, 1024) if side == 0 else Rect2(1000, 0, 536, 1024)
		region.filter_clip = true
		var art := Sprite2D.new()
		art.texture = region
		art.centered = false
		var blend := ShaderMaterial.new()
		blend.shader = preload("res://view/fishing/fishing_shore_art.gdshader")
		blend.set_shader_parameter("left_uv", region.region.position.x / 1536.0)
		blend.set_shader_parameter("right_uv", region.region.end.x / 1536.0)
		blend.set_shader_parameter("fade_left", float(side))
		art.material = blend
		art.scale = Vector2.ONE * 0.43
		art.position = Vector2(0 if side == 0 else 1280 - 536 * 0.43, 720 - 1024 * 0.43)
		art.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		_bank_landscape.add_child(art)
	# Reuse the painting's low central plants, silt and half-buried pebbles.
	# Different source regions and scales avoid repeating the tall corner clusters.
	var low_patches := [
		{"region": Rect2(560, 820, 240, 204), "position": Vector2(290, 620), "scale": 0.65},
		{"region": Rect2(740, 850, 245, 174), "position": Vector2(505, 640), "scale": 0.58},
		{"region": Rect2(850, 805, 260, 219), "position": Vector2(755, 624), "scale": 0.64},
	]
	for patch in low_patches:
		var region := AtlasTexture.new()
		region.atlas = shore_art
		region.region = patch["region"]
		region.filter_clip = true
		var art := Sprite2D.new()
		art.texture = region
		art.centered = false
		art.position = patch["position"]
		art.scale = Vector2.ONE * float(patch["scale"])
		art.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		var blend := ShaderMaterial.new()
		blend.shader = preload("res://view/fishing/fishing_shore_art.gdshader")
		blend.set_shader_parameter("left_uv", region.region.position.x / 1536.0)
		blend.set_shader_parameter("right_uv", region.region.end.x / 1536.0)
		blend.set_shader_parameter("fade_both", true)
		blend.set_shader_parameter("low_groundcover", true)
		art.material = blend
		_bank_landscape.add_child(art)
	_veg = Node2D.new()
	add_child(_veg)
	_shared_bank = FishingDecorations.new()
	_shared_bank.name = "SharedBankDecorations"
	add_child(_shared_bank)
	_decoration_flow = PondFlow.new()
	_decoration_flow.name = "FishingDecorationFlow"
	add_child(_decoration_flow)
	_decoration_flow.set_process(false)
	# The first-person line crosses the near bank, below the later UI layer.
	move_child(_line, get_child_count() - 1)


func _circle_poly(radius: float) -> Polygon2D:
	var points := PackedVector2Array()
	for i in 20:
		var a := TAU * float(i) / 20.0
		points.append(Vector2(cos(a), sin(a)) * radius)
	var poly := Polygon2D.new()
	poly.polygon = points
	return poly


## 对岸树线剪影：多段起伏（幅度 = amp），固定种子保证两钓点剪影稳定。
func _shore_shape(amp: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	pts.append(Vector2(0, HORIZON_Y))
	var x := 0.0
	while x < 1280.0:
		x += 60.0 + rng.randf() * 70.0
		pts.append(Vector2(minf(x, 1280.0), HORIZON_Y - 8.0 - rng.randf() * amp))
	pts.append(Vector2(1280, HORIZON_Y))
	return pts


# ------------------------------------------------------------ 氛围（04 §2.1）

## 按当前钓点的 ambience 外键重着色 + 重建植被；缺键走 AMB_DEFAULTS，畸形降级不 crash。
func _apply_ambience() -> void:
	var def := FishingAmbience.get_def(str(FishingSpotsCodex.get_def(_spot_id).get("ambience", "")))
	_amb = AMB_DEFAULTS.duplicate(true)
	for key in def:
		var v: Variant = def[key]
		if v is String and str(v).is_empty():
			continue
		if v is Array and (v as Array).is_empty():
			continue
		_amb[key] = v
	var sun_col := Color(str(_amb["sun_color"]))
	var sun_pos := Vector2(float(_amb["sun_pos"][0]) * 1280.0, maxf(116.0, float(_amb["sun_pos"][1]) * HORIZON_Y))
	var glow := clampf(float(_amb["sun_glow"]), 0.0, 1.0)
	_skygradient(Color(str(_amb["sky_top"])), Color(str(_amb["sky_bottom"])))
	_sun.position = sun_pos
	_sun.color = sun_col
	_sun.scale = Vector2(22, 22)
	_sun_glow.position = sun_pos
	_sun_glow.modulate = Color(sun_col.r, sun_col.g, sun_col.b, 0.12 + 0.12 * glow)
	_sun_glow.scale = Vector2.ONE * (0.8 + glow * 0.5)
	var shore_col := Color(str(_amb["far_shore"]))
	_far_shore.color = shore_col
	_reflection.color = Color(shore_col.r, shore_col.g, shore_col.b,
		clampf(float(_amb["shore_reflect"]), 0.0, 1.0) * 0.5)
	_reflection.scale = Vector2(1, -0.6)
	_reflection.position = Vector2(0, HORIZON_Y * 1.6)
	var mist_a := clampf(float(_amb["mist"]), 0.0, 1.0)
	_mists[0].modulate = Color(str(_amb["sky_bottom"]), mist_a * 0.32)
	_mists[1].modulate = Color(str(_amb["sky_bottom"]), mist_a * 0.22)
	_landscape.configure(_amb, false)
	_reflection_landscape.configure(_amb, false)
	_reflection_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	_bank_mat.set_shader_parameter("soil", Color(str(_amb["bank"])).lerp(Color("827d65"), 0.65))
	_bank_mat.set_shader_parameter("wet_soil", Color(str(_amb["bank"])).darkened(0.28))
	_bank_mat.set_shader_parameter("light_soil", Color(str(_amb["bank_top"])).lerp(Color("aaa18a"), 0.7))
	# Neutral morning art takes a restrained warm wash at the dusk spot.
	_bank_landscape.self_modulate = Color("f0dfbe") if str(_amb.get("veg", "")) == "reed" else Color("e9eee7")
	_water_landscape.configure(_amb,_spot_id,true,_world_depth_ratio)
	_shared_bank.configure(_amb,_spot_id,false)
	_water_mat.set_shader_parameter("water_far", Color(str(_amb["water_far"])))
	_water_mat.set_shader_parameter("water_near", Color(str(_amb["water_near"])))
	_water_base.color = Color(str(_amb["water_near"])).darkened(0.15)
	_water_mat.set_shader_parameter("sky_top", Color(str(_amb["sky_top"])))
	_water_mat.set_shader_parameter("sky_bottom", Color(str(_amb["sky_bottom"])))
	_water_mat.set_shader_parameter("sun_color", sun_col)
	_water_mat.set_shader_parameter("ambient_light", Color(str(_amb["ambient"])))
	_water_mat.set_shader_parameter("shore_color", shore_col)
	_water_mat.set_shader_parameter("shore_reflect", clampf(float(_amb["shore_reflect"]), 0.0, 1.0))
	_water_mat.set_shader_parameter("sun_uv", Vector2(float(_amb["sun_pos"][0]), float(_amb["sun_pos"][1]) * HORIZON_Y / 720.0))
	_water_mat.set_shader_parameter("sun_glow", clampf(float(_amb["sun_glow"]), 0.0, 1.0))
	_water_mat.set_shader_parameter("mist", clampf(float(_amb["mist"]), 0.0, 1.0))
	_water_mat.set_shader_parameter("veil", clampf(float(_amb.get("veil", 0.35)), 0.0, 1.0))
	_water_mat.set_shader_parameter("shafts", clampf(float(_amb.get("shafts", 0.0)), 0.0, 1.0))
	var ld: Array = _amb["light_dir"]
	_water_mat.set_shader_parameter("light_direction", Vector3(float(ld[0]), float(ld[1]), float(ld[2])))
	for strip in _shimmers:
		strip.color = Color(sun_col.r, sun_col.g, sun_col.b, 0.035)
	_build_veg()


func _skygradient(top: Color, bottom: Color) -> void:
	var grad := Gradient.new()
	grad.colors = PackedColorArray([top, bottom])
	grad.offsets = PackedFloat32Array([0.0, 1.0])
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.fill_from = Vector2(0, 0)
	tex.fill_to = Vector2(0, 1)
	_sky.texture = tex


## 植被按氛围类型重建（前景元素随钓点变化）：柳溪垂枝 / 芦苇滩苇丛 / 基准草簇。
func _build_veg() -> void:
	for child in _veg.get_children():
		child.queue_free()
	_veg_sway.clear()
	var tint := Color(str(_amb["veg_tint"]))
	match str(_amb.get("veg", "grass")):
		"willow":
			for anchor_x in [-20.0, 60.0, 1170.0, 1250.0]:
				var cluster := Node2D.new()
				cluster.position = Vector2(anchor_x, 0)
				for b in 7:
					var branch := Line2D.new()
					var drop := 110.0 + b * 22.0 + fmod(anchor_x, 3.0) * 10.0
					var lean := 14.0 + b * 3.0
					branch.points = PackedVector2Array([
						Vector2(0, 0), Vector2(lean * 0.4, drop * 0.45),
						Vector2(lean, drop * 0.8), Vector2(lean * 1.3, drop),
					])
					branch.width = 2.4
					branch.default_color = tint.darkened(0.1 + 0.05 * b)
					branch.antialiased = true
					cluster.add_child(branch)
					for leaf_i in 16:
						var leaf_t := 0.2 + leaf_i * 0.048
						var leaf := _circle_poly(1.0)
						leaf.position = Vector2(lean * 1.3 * leaf_t, drop * leaf_t)
						leaf.scale = Vector2(3.5, 9.0)
						leaf.rotation = -0.45 if leaf_i % 2 == 0 else 0.45
						leaf.color = tint.lightened(0.07 * float(leaf_i % 3))
						cluster.add_child(leaf)
				_veg.add_child(cluster)
				_veg_sway.append({"node": cluster, "amp": 0.018, "phase": anchor_x})
		"reed":
			pass  # Marginal plants use the ink-painted foreground layer.
		_:
			for i in 12:
				var tuft := Line2D.new()
				var x := 40.0 + i * 105.0 + randf() * 30.0
				tuft.points = PackedVector2Array([
					Vector2(x, 714.0), Vector2(x + 6.0, 696.0), Vector2(x + 14.0, 688.0),
				])
				tuft.width = 2.6
				tuft.default_color = tint
				_veg.add_child(tuft)
				_veg_sway.append({"node": tuft, "amp": 0.01, "phase": x})


# ------------------------------------------------------------ UI

func _button(text: String, action: Callable) -> Button:
	return PondUI.action(text, action)


func _spacer() -> Control:
	var s := Control.new()
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return s


func _label_dim(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_color_override("font_color", UIPalette.TEXT_MUTED)
	return l


func _build_ui() -> void:
	_apply_ui_theme()
	var header_bg := Panel.new()
	header_bg.add_theme_stylebox_override("panel", _panel_style(Color(UIPalette.PANEL, 0.97)))
	header_bg.position = Vector2(20, 18)
	header_bg.size = Vector2(1240, 60)
	header_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(header_bg)
	var header := HBoxContainer.new()
	header.position = Vector2(40, 30)
	header.size = Vector2(1200, 36)
	header.add_theme_constant_override("separation", 12)
	add_child(header)
	var title := Label.new()
	title.text = "野钓"
	title.add_theme_font_size_override("font_size", 22)
	header.add_child(title)
	header.add_child(_spacer())
	header.add_child(_label_dim("钓点"))
	_spot_picker = OptionButton.new()
	_spot_picker.item_selected.connect(func(_i: int):
		_spot_id = str(_spot_picker.get_item_metadata(_spot_picker.selected))
		_apply_ambience()
		_rebuild_shadows())
	header.add_child(_spot_picker)
	header.add_child(_label_dim("饵料"))
	_bait_picker = OptionButton.new()
	_bait_picker.item_selected.connect(func(_i: int): _bait_id = str(_bait_picker.get_item_metadata(_bait_picker.selected)))
	header.add_child(_bait_picker)
	header.add_child(_label_dim("入塘"))
	_pond_picker = OptionButton.new()
	header.add_child(_pond_picker)
	header.add_child(_spacer())
	header.add_child(_button("返回", _go_back))

	var footer := Panel.new()
	footer.position = Vector2(1050, 642)
	footer.size = Vector2(210, 60)
	footer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	footer.add_theme_stylebox_override("panel", _panel_style(Color(UIPalette.PANEL, 0.97)))
	add_child(footer)
	var footer_hint := Label.new()
	footer_hint.text = "水边小憩  ·  静候一尾惊喜"
	footer_hint.position = Vector2(950, 608)
	footer_hint.visible = false
	footer_hint.add_theme_color_override("font_color", Color("a9beb4"))
	footer_hint.add_theme_font_size_override("font_size", 14)
	add_child(footer_hint)
	_status = Label.new()
	_status.position = Vector2(720, 598)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_status.add_theme_color_override("font_shadow_color", Color("142b29"))
	_status.add_theme_constant_override("shadow_offset_y", 2)
	_status.size = Vector2(520, 30)
	_status.add_theme_color_override("font_color", Color(0.95, 0.94, 0.86))
	add_child(_status)

	_cast_button = _button("抛竿", _cast)
	InkIcons.apply(_cast_button, "rod")
	PondUI.primary(_cast_button)
	_cast_button.position = Vector2(1062, 650)
	_cast_button.size = Vector2(186, 44)
	add_child(_cast_button)

	# QTE 舞台（悬在近水处）
	_qte_box = Control.new()
	_qte_box.position = Vector2(240, 536)
	_qte_box.size = Vector2(800, 64)
	_qte_box.visible = false
	add_child(_qte_box)
	_track = Control.new()
	_track.position = Vector2.ZERO
	_track.size = Vector2(800, 28)
	_qte_box.add_child(_track)
	var track_bg := ColorRect.new()
	track_bg.color = Color(0.02, 0.07, 0.09, 0.85)
	track_bg.size = _track.size
	_track.add_child(track_bg)
	_progress_fill = ColorRect.new()
	_progress_fill.color = Color("6fd08c")
	_progress_fill.size = Vector2(0, 28)
	_track.add_child(_progress_fill)
	_tension_fill = ColorRect.new()
	_tension_fill.color = Color("d05a5a")
	_tension_fill.position = Vector2(0, 22)
	_tension_fill.size = Vector2(0, 6)
	_track.add_child(_tension_fill)
	_zone = ColorRect.new()
	_zone.color = Color(0.5, 0.9, 0.6, 0.3)
	_zone.size = Vector2(100, 28)
	_track.add_child(_zone)
	_needle = ColorRect.new()
	_needle.color = Color("f2e9c9")
	_needle.size = Vector2(4, 28)
	_track.add_child(_needle)
	var qte_hint := Label.new()
	qte_hint.text = "指针进入绿色区按住（鼠标 / 空格）收线；区外硬拉会断线"
	qte_hint.position = Vector2(0, 32)
	qte_hint.add_theme_color_override("font_color", Color(0.9, 0.9, 0.82))
	_qte_box.add_child(qte_hint)
	# 拉锯专属：鱼力条 + 变向提示（04 §6.1 惊喜幕）
	_stamina_fill = ColorRect.new()
	_stamina_fill.color = Color("e0b34f")
	_stamina_fill.position = Vector2(0, -16)
	_stamina_fill.size = Vector2(0, 10)
	_track.add_child(_stamina_fill)
	var stamina_bg := ColorRect.new()
	stamina_bg.color = Color(0.88, 0.7, 0.31, 0.18)
	stamina_bg.position = Vector2(0, -16)
	stamina_bg.size = Vector2(_track.size.x, 10)
	_track.add_child(stamina_bg)
	_track.move_child(stamina_bg, 1)
	_fight_hint = Label.new()
	_fight_hint.position = Vector2(0, 56)
	_fight_hint.add_theme_color_override("font_color", Color("e0b34f"))
	_fight_hint.visible = false
	_qte_box.add_child(_fight_hint)

	# 出水展示卡（稀有鱼三幕高光的第三幕）
	_result_box = PanelContainer.new()
	_result_box.position = Vector2(390, 150)
	_result_box.size = Vector2(500, 330)
	_result_box.visible = false
	add_child(_result_box)
	InkSurface.apply(_result_box)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	_result_box.add_child(col)
	_result_title = Label.new()
	_result_title.add_theme_font_size_override("font_size", 26)
	_result_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(_result_title)
	_result_label = Label.new()
	_result_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_result_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_result_label.add_theme_color_override("font_color", UIPalette.TEXT)
	col.add_child(_result_label)
	var actions := HBoxContainer.new()
	col.add_child(actions)
	_keep_button = _button("入塘", _keep_fish)
	actions.add_child(_keep_button)
	_release_button=_button("放生（记图鉴）", _release_fish)
	actions.add_child(_release_button)
	_dismiss_button=_button("收下", _dismiss_result)
	actions.add_child(_dismiss_button)
	actions.add_child(_spacer())


func _result_style(border: Color) -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = UIPalette.PANEL
	style.border_color = border
	style.set_border_width_all(2)
	style.set_corner_radius_all(12)
	style.content_margin_left = 22
	style.content_margin_right = 22
	style.content_margin_top = 16
	style.content_margin_bottom = 16
	_result_box.add_theme_stylebox_override("panel", style)


# ------------------------------------------------------------ 鱼影（04 §2.1：size_range 上沿预览）

## 鱼影 = 池条目预览：一条鱼类条目一条影，大小取 size_range 上沿（钓前唯一可见信息）。
func _rebuild_shadows() -> void:
	_target_shadow = {}
	for s in _shadows:
		s["node"].queue_free()
	_shadows.clear()
	if _spot_id.is_empty():
		return
	for entry in FishingSpotsCodex.get_def(_spot_id).get("pool", []):
		if bool(entry.get("junk", false)):
			continue
		var size_hi := 0.5
		var sr: Array = entry.get("size_range", [])
		if sr.size() == 2:
			size_hi = clampf(float(sr[1]), 0.0, 1.0)
		var scale := lerpf(0.55, 2.0, size_hi)
		var shadow := Polygon2D.new()
		var pts := PackedVector2Array()
		for i in 14:
			var a := TAU * float(i) / 14.0
			pts.append(Vector2(cos(a) * 30.0, sin(a) * 11.0))
		shadow.polygon = pts
		var shadow_material := ShaderMaterial.new()
		shadow_material.shader = preload("res://view/fishing/fishing_shadow.gdshader")
		shadow.material = shadow_material
		shadow.color = Color(0.02, 0.08, 0.09, 0.20)
		shadow.scale = Vector2(scale, scale * 0.9)
		shadow.uv = PackedVector2Array()
		shadow.position = _random_shadow_pos()
		_shadow_layer.add_child(shadow)
		_shadows.append({
			"node": shadow, "entry": entry, "size": scale,
			"home": shadow.position, "phase": randf() * TAU,
			"speed": randf_range(0.25, 0.6) / maxf(0.5, scale * 0.6),
		})


func _random_shadow_pos() -> Vector2:
	return Vector2(randf_range(90.0, 1190.0), randf_range(360.0, 600.0))


# ------------------------------------------------------------ pickers / 流程入口

func _refresh_pickers() -> void:
	var selected_pond_id := str(_pond_picker.get_item_metadata(_pond_picker.selected)) if _pond_picker.selected>=0 else state.current_pond_id
	_spot_picker.clear()
	for id in FishingSpotsCodex.ids():
		var def := FishingSpotsCodex.get_def(str(id))
		var i := _spot_picker.item_count
		_spot_picker.add_item(str(def.get("title", id)), i)
		_spot_picker.set_item_metadata(i, str(id))
		if str(id) == _spot_id:
			_spot_picker.select(i)
	_bait_picker.clear()
	for fid in FoodsCodex.ids():
		var i := _bait_picker.item_count
		var have := int(state.food_stock.get(str(fid), 0))
		var title := str(FoodsCodex.get_def(str(fid)).get("title", fid))
		if have > 0:
			_bait_picker.add_item("%s ×%d" % [title, have], i)
		else:
			_bait_picker.add_item("%s（缺货）" % title, i)
			_bait_picker.set_item_disabled(i, true)
		_bait_picker.set_item_metadata(i, str(fid))
		if str(fid) == _bait_id:
			_bait_picker.select(i)
	_pond_picker.clear()
	for pond in state.ponds:
		var i := _pond_picker.item_count
		_pond_picker.add_item("%s（%d/%d，空位%d）" % [PondUI.pond_title(pond),pond.individuals.size(),pond.capacity(),maxi(0,pond.free_capacity())], i)
		_pond_picker.set_item_metadata(i, pond.id)
		if pond.id==selected_pond_id: _pond_picker.select(i)
	if _pond_picker.item_count > 0:
		if _pond_picker.selected<0: _pond_picker.select(0)
	_spot_picker.disabled=_phase!="idle"
	_bait_picker.disabled=_phase!="idle"


func _selected_pond() -> Pond:
	if _pond_picker.item_count == 0:
		return null
	return state.pond_by_id(str(_pond_picker.get_item_metadata(_pond_picker.selected)))


func _activity() -> String:
	var hour := int(Time.get_datetime_dict_from_system().get("hour", 12))
	return PondClock.activity(hour)


## 等待与抽取共用同一组输入；晴天的画面内部空串在逻辑边界归一为 clear。
func _fishing_context() -> Dictionary:
	return {"activity": _activity(), "weather": "clear" if _weather.is_empty() else _weather,
		"bait": FoodsCodex.get_def(_bait_id)}


func _cast() -> void:
	if _phase != "idle":
		return
	if not state.take_food(_bait_id, 1):
		_status.text = "饵料不足，先去商店补货"
		return
	_refresh_pickers()
	_phase = "casting"
	_spot_picker.disabled=true
	_bait_picker.disabled=true
	_cast_button.disabled = true
	_result_box.visible = false
	_bobber.visible = false
	_bait_dot.visible = true
	_cast_t = 0.0
	_cast_from = ROD_TIP
	_cast_to = BOBBER_REST + Vector2(randf_range(-70, 70), randf_range(-24, 24))
	_qte = FishingLogic.float_new()
	_fake_prev = 0.0
	_pending_roll = {}
	_approach = false
	_status.text = "挥竿……"


## 咬钩幕后 roll + 鱼影认领。预告段在等待过半就调（鱼影游向浮标），此处兜底直调。
func _roll_and_claim() -> Dictionary:
	var context := _fishing_context()
	# 家塘钓运（05 §5 fishing_luck）：全部生产塘装饰聚合，乘法叠乘。
	var luck := FishingLogic.player_luck(state)
	var rolled := FishingLogic.spot_roll(_spot_id, state.since_rare, context.activity, context.weather, context.bait, luck)
	_catch_entry = rolled["entry"]
	# 认领本竿鱼影：优先同条目，否则就近
	_target_shadow = {}
	var best := 1.0e9
	for s in _shadows:
		if not _catch_entry.is_empty() and s["entry"] == _catch_entry:
			_target_shadow = s
			break
		var d: float = (s["node"].position as Vector2).distance_to(_bobber.position)
		if d < best:
			best = d
			_target_shadow = s
	_approach_from = (_target_shadow["node"].position as Vector2) \
		if _target_shadow.has("node") else Vector2.ZERO
	return rolled


func _bite() -> void:
	_approach = false
	var rolled: Dictionary = _pending_roll
	if rolled.is_empty():
		rolled = _roll_and_claim()   # 兜底：等待太短没进预告段
	_pending_roll = {}
	_bite_flash = 0.4
	_spawn_ripple(_bobber.position, 1.6)
	_inject_wave(_bobber.position, 0.8, 14.0)   # 猛沉水花打进波场
	if rolled["kind"] == "fish":
		_pending_ind = FishingLogic.make_catch(_catch_entry)
	else:
		_pending_ind = null
	if rolled["kind"] == "fish" and not FishingLogic.fight_cfg(_catch_entry).is_empty():
		# fight 条目：咬钩视觉后直接进拉锯舞台（按住收线语义不变，04 §6.1 保留）
		_qte = FishingLogic.qte_new(_catch_entry, _pending_ind.growth)
		_qte_box.visible = true
		_phase = "qte"
		_status.text = "大鱼！按住收线！"
	else:
		# 默认盯漂：浮标瞬时猛沉 → 反应窗口，单击提竿（无 UI 条，靠浮标本体传达）
		FishingLogic.float_open_window(_qte, _pending_ind.growth if _pending_ind != null else 0.5)
		_phase = "qte"
		_status.text = "浮标猛沉！点击提竿！" if _guide_first else "！！！"
		_guide_first = false


## 空军（等待期/假信号期提竿）：本竿作废，不算失败——不动 pity（04 §6）。
func _void_cast() -> void:
	_status.text = "空竿——还没有鱼咬钩，饵料照扣。"
	_spawn_ripple(_bobber.position, 0.6)
	_target_shadow = {}
	_back_to_idle()


## 窗口内提竿命中：鱼影拉出水面接展示卡（三幕高光的兑现瞬间）。
func _hooked() -> void:
	var spot := FishingSpotsCodex.get_def(_spot_id)
	FishingLogic.note_result(spot, _catch_entry, true, state.since_rare)
	if _pending_ind == null:
		_finish_cast(true)   # 杂物：直接进去向卡
		return
	_phase = "landing"
	_landing_t = 0.0
	_landing_from = (_target_shadow["node"].position as Vector2) if _target_shadow.has("node") else _bobber.position
	_status.text = "提竿！"


func _finish_cast(success: bool) -> void:
	_qte_box.visible = false
	_phase = "result"
	var spot := FishingSpotsCodex.get_def(_spot_id)
	FishingLogic.note_result(spot, _catch_entry, success, state.since_rare)
	if not success:
		if str(_qte.get("mode", "float")) == "fight":
			_status.text = "张力绷断了，鱼跑了……饵料照扣，下一竿更近。"
		else:
			_status.text = "漂又浮起来了——没在窗口里提竿，跑了。饵料照扣。"
		_spawn_ripple(_bobber.position, 1.2)
		_target_shadow = {}
		_back_to_idle()
		return
	if bool(_catch_entry.get("junk", false)):
		_handle_junk()
	else:
		_show_fish_result()


func _handle_junk() -> void:
	var item_id := str(_catch_entry.get("item", ""))
	var pond := _selected_pond()
	var report := FishingLogic.settle_junk(state,_catch_entry,pond)
	if bool(_catch_entry.get("decoration", false)):
		if report.decoration_placed:
			_status.text = "钓上了一件摆设，已摆进 %s。" % pond.id
		else:
			_status.text = "钓上了一件摆设，但 %s 的槽位满了，只好留在这片滩涂。" % (pond.id if pond != null else "塘")
		_back_to_idle()
		return
	var value := int(report.gold)
	# 杂物去向卡
	_result_style(Color("6a7a6a"))
	_result_title.text = "钓上了 %s" % str(ItemsCodex.get_def(item_id).get("title", item_id))
	_result_label.text = "湿漉漉的一件旧物，换了几枚金币（+%d）。" % value
	_keep_button.visible = false
	_release_button.visible = false
	_dismiss_button.visible = true
	_result_box.visible = true
	_pending_ind = null


func _show_fish_result() -> void:
	var sp := SpeciesCodex.get_def(_pending_ind.species_id)
	# 花色描述：逐座表达等位基因名（出水展示卡 = 三幕高光的第三幕）
	var parts: Array = []
	for locus in _pending_ind.genotype:
		var allele := _pending_ind.express(str(locus))
		if not allele.is_empty():
			parts.append("%s·%s" % [str(LociCodex.get_locus(str(locus)).get("title", locus)),
				str(LociCodex.allele_title(str(locus), allele))])
	var rare := str(_catch_entry.get("rarity_tier", "common")) == "rare"
	var flavor := ""
	if rare:
		flavor = "溪水一亮——这正是传说里的花色。"
	elif not FishingLogic.fight_cfg(_catch_entry).is_empty():
		flavor = "刚才那股蛮力，原来藏在这么一身骨架里。"
	_result_style(Color("e0b34f") if rare else Color("4f7371"))
	_result_title.text = "%s%s" % [str(sp.get("title", _pending_ind.species_id)), "　★ 稀有" if rare else ""]
	_result_label.text = "%s\n体长 %.0f%%（%.2f）\n\n%s" % [
		"、".join(parts), _pending_ind.growth * 100.0, _pending_ind.growth, flavor]
	_keep_button.visible = true
	_release_button.visible = true
	_dismiss_button.visible = false
	_result_box.visible = true
	_status.text = ""


func _keep_fish() -> void:
	if _phase!="result" or _pending_ind==null: return
	var pond := _selected_pond()
	if pond == null:
		_status.text = "没有可入塘的目标"
		return
	var habitat_reject := PondMarket.habitat_rejection(pond, _pending_ind.species_id)
	if not habitat_reject.is_empty():
		var title := str(SpeciesCodex.get_def(_pending_ind.species_id).get("title", _pending_ind.species_id))
		_status.text = "%s不适应这口塘的水体，选一口合适的塘，或放生让它回归自然。" % title
		return
	if not pond.add_individual(_pending_ind):
		_status.text = "%s 装不下了，先整理塘或选择放生。" % pond.id
		return
	state.record_codex(_pending_ind)
	# 适应期初值已在 make_catch 写入个体字段并随存档走；递减由 Pond.step 统一管。
	_status.text = "入塘 %s。野生的它需要 %.0f 小时适应期才能出售。" % [
		PondUI.pond_title(pond), Economy.val("wild_acclimation", "sell_unlock_hours", 48.0)]
	_pending_ind = null
	_result_box.visible = false
	_back_to_idle()


func _release_fish() -> void:
	if _phase!="result" or _pending_ind==null: return
	# 放生：只记图鉴收录（首次/尺寸双记录），不给金币（04 §9）。
	state.record_codex(_pending_ind)
	_status.text = "挥手作别，图鉴已收录。"
	_pending_ind = null
	_result_box.visible = false
	_back_to_idle()


func _dismiss_result() -> void:
	if _phase!="result" or _pending_ind!=null: return
	_result_box.visible = false
	_back_to_idle()


func _back_to_idle() -> void:
	if _codex_notice!=null: _codex_notice.observe(state)
	_phase = "idle"
	_cast_button.disabled = false
	_catch_entry = {}
	_bobber.visible = false
	_line.points = PackedVector2Array()
	_qte_box.visible = false
	_target_shadow = {}
	_approach = false
	_pending_roll = {}
	_refresh_pickers()


func _go_back() -> void:
	_request_leave("back")

func _request_leave(action: String) -> void:
	if _leaving or _save_recovery!=null: return
	if _exit_dialog!=null and _exit_dialog.visible: return
	if _phase=="result" and _pending_ind!=null:
		if _exit_dialog==null:
			_exit_dialog=ConfirmationDialog.new()
			_exit_dialog.title="还有一尾鱼未处理"
			_exit_dialog.get_cancel_button().text="继续处理"
			_exit_dialog.dialog_hide_on_ok=false
			_exit_dialog.confirmed.connect(_confirm_leave)
			_exit_dialog.canceled.connect(_clear_leave)
			add_child(_exit_dialog)
		_exit_action=action
		_exit_fish=_pending_ind
		_exit_dialog.ok_button_text="放弃钓获并"+("退出" if action=="quit" else "返回")
		_exit_dialog.dialog_text="这尾鱼尚未入塘或放生。现在离开将放弃它，不会记入图鉴或获得收益。\n选择「继续处理」可保留同一钓获。"
		_exit_dialog.popup_centered(Vector2i(570,210))
		return
	_leave_now(action)

func _clear_leave() -> void:
	_exit_action=""
	_exit_fish=null

func _confirm_leave() -> void:
	if _leaving or _exit_action.is_empty(): return
	if _phase!="result" or _pending_ind==null or _pending_ind!=_exit_fish:
		_exit_dialog.hide()
		_clear_leave()
		_status.text="钓获状态已变化，已取消离开；请重新处理或返回。"
		return
	var action := _exit_action
	_exit_dialog.hide()
	_clear_leave()
	_leave_now(action)

func _leave_now(action: String) -> void:
	if _leaving: return
	if _embedded:
		_leaving=true
		exit_requested.emit()
		hide()
		return
	if not SaveManager.save(state):
		_show_save_error()
		return
	_leaving=true
	if action=="quit":
		get_tree().quit()
		return
	var error := get_tree().change_scene_to_file("res://view/main.tscn")
	if error!=OK:
		_leaving=false
		_status.text="无法返回后院，存档已保存，请稍后重试。"

func _show_save_error() -> void:
	_status.text="存档写入失败，已取消离开；请保持窗口打开后重试。"
	if _save_error_dialog==null:
		_save_error_dialog=AcceptDialog.new()
		_save_error_dialog.title="未能保存进度"
		add_child(_save_error_dialog)
		_save_recheck=_save_error_dialog.add_button("重新检查存档",true,"recheck")
		_save_error_dialog.custom_action.connect(func(_action: StringName):
			if SaveManager.recheck_recovery(): _save_error_dialog.hide()
			else: _save_error_dialog.dialog_text="原文件仍受保护，当前钓获和进度保留。请修复文件、空间或权限后重新检查。")
	_save_recheck.visible=SaveManager.needs_recovery()
	_save_error_dialog.dialog_text=_status.text
	if SaveManager.needs_recovery(): _save_error_dialog.dialog_text+="\n原文件受保护，当前钓获保留。手动修复后可重新检查，再重试离开。"
	_save_error_dialog.popup_centered()

func _notification(what: int) -> void:
	if what!=NOTIFICATION_WM_CLOSE_REQUEST or state==null: return
	if _save_recovery!=null:
		get_tree().quit()
		return
	_request_leave("back" if _embedded else "quit")

func _unhandled_key_input(event: InputEvent) -> void:
	if _save_recovery!=null or not visible: return
	if event is InputEventKey and event.pressed and not event.is_echo() and event.is_action_pressed("ui_cancel"):
		if (_exit_dialog!=null and _exit_dialog.visible) or (_save_error_dialog!=null and _save_error_dialog.visible): return
		get_viewport().set_input_as_handled()
		_request_leave("back")

func _exit_tree() -> void:
	if _embedded and _restore_auto_quit: get_tree().auto_accept_quit=true


# ------------------------------------------------------------ 涟漪

func _spawn_ripple(at: Vector2, strength: float = 1.0) -> void:
	var ring := Line2D.new()
	var pts := PackedVector2Array()
	for i in 21:
		var a := TAU * float(i) / 20.0
		pts.append(Vector2(cos(a), sin(a)))
	ring.points = pts
	ring.width = 1.0
	ring.default_color = Color(1, 1, 1, 0.25)
	ring.antialiased = true
	ring.position = at
	ring.scale = Vector2(6, 6)
	_ripple_layer.add_child(ring)
	_ripples.append({"node": ring, "life": 0.0, "strength": strength})
	_inject_wave(at, clampf(strength, 0.1, 1.0), 10.0 + 6.0 * strength)


## 波场世界深度比（世界px/屏幕px，y 向）：透视压缩率，注入与采样共用同一规则。
func _world_depth_ratio(sy: float) -> float:
	var u := clampf(sy / WATER_RECT.size.y, 0.001, 1.0)
	return PERSP_FAR_GAIN / (u * u) + (PERSP_RATE_NEAR - PERSP_FAR_GAIN)


## 屏幕水面局部 y（px）→ 波场世界 y（px）。与 shader persp_v 互为逆映射（docs/18）。
func _screen_to_wave_y(sy: float) -> float:
	var u := clampf(sy / WATER_RECT.size.y, 0.001, 1.0)
	var depth: float = PERSP_FAR_GAIN * (1.0 / u - 1.0) \
		+ (PERSP_RATE_NEAR - PERSP_FAR_GAIN) * (1.0 - u)
	return (PERSP_WORLD_DEPTH - clampf(depth, 0.0, PERSP_WORLD_DEPTH)) * WATER_RECT.size.y


## 波场注入（docs/18 事件入口）：全局坐标 → 水面局部坐标 → 透视映射到波场世界。
func _inject_wave(global_at: Vector2, strength: float, radius_px: float) -> void:
	if _wave == null:
		return
	var local := global_at - WATER_RECT.position
	_wave.inject(Vector2(local.x, _screen_to_wave_y(local.y)), strength, 2, radius_px)


# ------------------------------------------------------------ 每帧推进

func _process(delta: float) -> void:
	if _save_recovery!=null: return
	var t := Time.get_ticks_msec() / 1000.0
	_flow_t += delta
	_decoration_flow._process(delta)
	_water_mat.set_shader_parameter("flow_time", _flow_t)
	_tick_weather(delta)
	_ambient_motion(t)
	match _phase:
		"casting":
			_cast_t = minf(1.0, _cast_t + delta / CAST_TIME)
			var mid := (_cast_from + _cast_to) * 0.5 + Vector2(0, -160)
			var q0 := _cast_from.lerp(mid, _cast_t)
			var q1 := mid.lerp(_cast_to, _cast_t)
			_bait_dot.position = q0.lerp(q1, _cast_t)
			_update_line_to(_cast_to, 0.3)
			if _cast_t >= 1.0:
				_bait_dot.visible = false
				_bobber.visible = true
				_bobber.position = _cast_to
				_spawn_ripple(_cast_to, 1.0)
				_phase = "waiting"
				var context := _fishing_context()
				_wait_total = FishingLogic.wait_seconds(_spot_id, context.activity, context.weather, context.bait)
				_wait_left = _wait_total
		"waiting":
			_wait_left -= delta
			FishingLogic.float_tick(_qte, delta)
			# 预告段：等待过半就 roll，鱼影游向浮标（参与感在"看着它来"，不在随机咬钩）
			var approach_at := minf(APPROACH_TIME, _wait_total * 0.55)
			if not _approach and _pending_roll.is_empty() and _wait_left <= approach_at:
				_pending_roll = _roll_and_claim()
				_approach = true
				_approach_span = maxf(0.4, _wait_total - approach_at)
				_status.text = "有什么东西在靠近……"
			if _approach and _target_shadow.has("node") and _target_shadow["node"] is Polygon2D:
				var prog := clampf(1.0 - _wait_left / _approach_span, 0.0, 1.0)
				var ease_p := prog * prog * (3.0 - 2.0 * prog)   # smoothstep：前慢中快后稳
				var sh: Polygon2D = _target_shadow["node"]
				var dst := _bobber.position + Vector2(0, 26.0)
				sh.position = _approach_from.lerp(dst, ease_p) \
					+ Vector2(0, sin(prog * 9.0) * 4.0 * (1.0 - prog))
				sh.scale.x = absf(float(_target_shadow["size"])) \
					* (1.0 if dst.x >= _approach_from.x else -1.0)
			# 假信号：颤动 + 小涟漪，不下沉——与真咬的"猛沉"通道分离，一眼可辨
			var fake := float(_qte.get("fake_active", 0.0))
			if fake > 0.0 and _fake_prev <= 0.0:
				_spawn_ripple(_bobber.position, 0.5)
				_status.text = "浮漂轻点了一下……"
			_fake_prev = fake
			if fake > 0.0:
				_bobber.position = _bobber_rest_pos(t, 0.0) \
					+ Vector2(sin(t * 42.0) * 2.5, sin(t * 55.0) * 1.2)
			else:
				_bobber.position = _bobber_rest_pos(t, 0.0)
			_draw_line(t, 0.0, false)
			if fake <= 0.0 and not _approach:
				_status.text = "抛竿了……盯着浮漂。（%.1f 秒）" % maxf(0.0, _wait_left)
			if randf() < delta * 0.3 and fake <= 0.0 and not _approach:
				_spawn_ripple(_bobber.position, 0.4)
			if _wait_left <= 0.0:
				_bite()
		"qte":
			var fight := str(_qte.get("mode", "float")) == "fight"
			var result := ""
			if fight:
				var holding := Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) \
					or Input.is_key_pressed(KEY_SPACE)
				result = FishingLogic.qte_tick(_qte, delta, holding)
				_drive_qte_stage(t, delta, holding)
				_update_qte_visual()
				# 拉锯：鱼挣扎周期性拍水注入波场（等也会赢，但水面一直在讲故事）
				_fight_inject_acc += delta
				if _fight_inject_acc >= 0.4:
					_fight_inject_acc = 0.0
					_inject_wave(_bobber.position + Vector2(randf_range(-30, 30), randf_range(-10, 10)),
						0.25 + 0.15 * float(_qte.get("tension", 0.0)), 12.0)
			else:
				# 盯漂：瞬时猛沉到底再稳住（前 0.12s 完成，"猛"字兑现；窗口判定不变）
				result = FishingLogic.qte_tick(_qte, delta, false)
				var st := minf(float(_qte["elapsed"]) / 0.12, 1.0)
				var sink := (34.0 - 6.0 * st) * st + sin(t * 30.0) * 1.5
				_bobber.position = _bobber_rest_pos(t, 0.0) + Vector2(0, sink)
				_draw_line(t, 0.0, false)
			if result != "running":
				_finish_cast(result == "success")
		"landing":
			_landing_t = minf(1.0, _landing_t + delta / 0.45)
			if _target_shadow.has("node") and _target_shadow["node"] is Polygon2D:
				var node: Polygon2D = _target_shadow["node"]
				node.position = (_landing_from as Vector2).lerp(ROD_TIP + Vector2(-30, -96), _landing_t)
				node.scale.y = float(_target_shadow["size"]) * (1.0 - 0.6 * _landing_t)
			_bobber.position = _bobber_rest_pos(t, 0.0).lerp(ROD_TIP + Vector2(0, 12), _landing_t)
			_update_line_to(_bobber.position, 0.0)
			if _landing_t >= 1.0:
				if _target_shadow.has("node") and _target_shadow["node"] is Polygon2D:
					(_target_shadow["node"] as Polygon2D).visible = false
				_bobber.visible = false
				_line.points = PackedVector2Array()
				_target_shadow = {}
				_phase = "result"
				_show_fish_result()
	_update_ripples(delta)


## 提竿输入：默认模式 = 单击/空格提竿（不是按住）；拉锯模式仍按住收线（语义一眼可分）。
func _unhandled_input(event: InputEvent) -> void:
	if _save_recovery!=null: return
	var pressed := (event is InputEventMouseButton \
			and (event as InputEventMouseButton).pressed \
			and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT) \
		or (event is InputEventKey and (event as InputEventKey).pressed \
			and (event as InputEventKey).keycode == KEY_SPACE)
	if not pressed:
		return
	if _phase == "waiting":
		_void_cast()
	elif _phase == "qte" and str(_qte.get("mode", "float")) == "float":
		if FishingLogic.float_hook(_qte) == "catch":
			_hooked()
		else:
			_void_cast()


## 雨天：落水注入率住 data/weather.json（impact_per_second），部分雨点不单独产生波（低密度预算）。
## 透视口径：远处每屏行覆盖更多水面 → 均匀面雨在屏幕上远密近疏（pow>1 偏向远岸）；半径是世界 px，远处自动变小。
func _tick_weather(delta: float) -> void:
	if _rain_impact <= 0.0 or _wave == null:
		return
	_rain_acc += delta * _rain_impact
	while _rain_acc >= 1.0:
		_rain_acc -= 1.0
		var sy := clampf(WATER_RECT.size.y * pow(randf(), 1.25), 24.0, WATER_RECT.size.y - 14.0)
		_wave.inject(Vector2(randf_range(30.0, WATER_RECT.size.x - 30.0),
			_screen_to_wave_y(sy)),
			randf_range(0.4, 0.6), 1, randf_range(4.6, 6.6))


## 远景/中景常动：雾漂移、波光横移、植被摇曳、鱼影游弋。
func _ambient_motion(t: float) -> void:
	_water_landscape.advance(_decoration_flow)
	_shared_bank.advance(_decoration_flow)
	for i in _mists.size():
		var mist: TextureRect = _mists[i]
		mist.position.x = -110.0 + sin(t * 0.045 + i * 2.0) * 70.0
	for i in _shimmers.size():
		var strip: ColorRect = _shimmers[i]
		strip.position.x = fposmod(t * (14.0 + 6.0 * i) + i * 350.0, 1500.0) - 110.0
		strip.position.y = 360.0 + 62.0 * i + sin(t * 0.7 + i) * 6.0
	for sway in _veg_sway:
		var node: Node2D = sway["node"]
		node.rotation = sin(t * 0.9 + float(sway["phase"])) * float(sway["amp"])
	for s in _shadows:
		_wag_shadow(s, t)
		if s == _target_shadow and (_approach or _phase == "qte" or _phase == "result"):
			continue  # 预告段/QTE 阶段的咬钩鱼影由专属逻辑驱动
		var node: Polygon2D = s["node"]
		var dir := sin(t * float(s["speed"]) + float(s["phase"]))
		node.position = (s["home"] as Vector2) \
			+ Vector2(dir * 90.0, cos(t * float(s["speed"]) * 0.8 + float(s["phase"])) * 34.0) \
			+ Vector2(0, sin(t * 2.1 + float(s["phase"])) * 1.6)  # 随波轻晃（折射感）
		node.scale.x = absf(float(s["size"])) * (1.0 if dir > 0.0 else -1.0)


## 摆尾形变：沿体的行波调制椭圆轮廓，尾部摆幅大（游动感）；点数固定，逐帧重建开销可忽略。
func _wag_shadow(s: Dictionary, t: float) -> void:
	var node: Polygon2D = s["node"]
	var pts := PackedVector2Array()
	var phase := float(s["phase"])
	var wag := sin(t * 6.0 + phase) * 0.16
	for i in 14:
		var a := TAU * float(i) / 14.0
		var x := cos(a)
		var y := sin(a) * (0.7 + 0.3 * x) * (1.0 - 0.22 * x * x)  # 头钝尾窄
		var tail := 1.0 + wag * (1.0 - smoothstep(-1.0, -0.2, x))  # x<0 为尾侧
		pts.append(Vector2(x * 30.0, y * 11.0 * tail))
	node.polygon = pts
	var texcoords := PackedVector2Array()
	for point in pts:
		texcoords.append(Vector2((point.x / 60.0) + 0.5, (point.y / 26.0) + 0.5))
	node.uv = texcoords


## 浮标静息位：轻微呼吸起伏。
func _bobber_rest_pos(t: float, extra: float) -> Vector2:
	return _cast_to + Vector2(sin(t * 1.7) * 3.0, sin(t * 2.3) * 2.0 + extra)


## 拉锯 QTE 舞台：浮标 / 鱼影 / 竿线联动（盯漂模式不出 UI 条，走浮标下沉表现）。
func _drive_qte_stage(t: float, delta: float, holding: bool) -> void:
	var tension := float(_qte.get("tension", 0.0))
	var stamina := float(_qte.get("stamina", 1.0))
	if _bite_flash > 0.0:
		_bite_flash = maxf(0.0, _bite_flash - delta)
	# 拉锯：鱼影反向挣脱、浮标被拖拽；变向时浮标位移冲量（_bobber_lunge）
	var phases: Array = _qte.get("phases", [])
	var idx := int(_qte.get("phase", 0))
	var pull := 1.0
	if idx < phases.size():
		pull = float(phases[idx].get("pull", 1.0))
	if idx != int(_qte.get("shown_phase", -1)):
		if _qte.has("shown_phase"):
			_bobber_lunge = 52.0 * pull
		_qte["shown_phase"] = idx
	_bobber_lunge = maxf(0.0, _bobber_lunge - delta * 90.0)
	var drag_dir := 1.0
	if _target_shadow.has("node") and _target_shadow["node"] is Polygon2D:
		var node: Polygon2D = _target_shadow["node"]
		drag_dir = signf((_target_shadow["home"] as Vector2).x - BOBBER_REST.x)
		if drag_dir == 0.0:
			drag_dir = 1.0
		var away := 30.0 + 80.0 * clampf(stamina, 0.0, 1.0)
		var swim := Vector2(sin(t * 3.1) * 22.0, sin(t * 4.3) * 9.0)
		node.position = _bobber.position + Vector2(drag_dir * away, 0) + swim
		node.scale.x = absf(float(_target_shadow["size"])) * (1.0 if drag_dir > 0.0 else -1.0) * 0.9
	_bobber.position = _bobber_rest_pos(t, 0.0) \
		+ Vector2(-drag_dir * _bobber_lunge, sin(t * 11.0) * (2.0 + 6.0 * tension))
	_draw_line(t, tension, holding or tension > 0.2)


## 竿线：平时自然下垂弧，绷紧时拉直且随张力泛红。
func _draw_line(t: float, tension: float, taut: bool) -> void:
	if not _bobber.visible:
		_line.points = PackedVector2Array()
		return
	var end := _bobber.position + Vector2(0, -16)
	var sag := 0.0 if taut else 26.0 + sin(t * 1.3) * 4.0
	_set_line_curve(end, sag)
	var base := Color(0.92, 0.9, 0.82, 0.75)
	_line.default_color = base.lerp(Color(0.88, 0.35, 0.28, 0.95), clampf(tension * 1.2, 0.0, 1.0))


func _update_line_to(target: Vector2, sag: float) -> void:
	_set_line_curve(target, sag)


func _update_ripples(delta: float) -> void:
	for r in _ripples.duplicate():
		var node: Line2D = r["node"]
		r["life"] = float(r["life"]) + delta
		var life := float(r["life"])
		var k := 6.0 + life * 46.0 * float(r["strength"])
		# Expand the geometry, not the stroke width: a thin surface ring.
		node.scale = Vector2.ONE
		# 扁化与 GPU 波场同一透视规则（1/_world_depth_ratio），近岸≈0.74、远处更扁；下限防极端细扁。
		var squash := maxf(1.0 / _world_depth_ratio(node.position.y - WATER_RECT.position.y), 0.22)
		var contour := PackedVector2Array()
		for i in 49:
			var angle := TAU * i / 48.0
			contour.append(Vector2(cos(angle) * k, sin(angle) * k * squash))
		node.points = contour
		node.default_color.a = maxf(0.0, 0.25 - life * 0.35)
		if life > 0.9:
			node.queue_free()
			_ripples.erase(r)


func _update_qte_visual() -> void:
	var width := _track.size.x
	var fight := str(_qte.get("mode", "default")) == "fight"
	_stamina_fill.visible = fight
	_fight_hint.visible = fight
	if not fight:
		# 盯漂模式无 UI 条：下沉深度即倒计时，由浮漂可视化承担。
		return
	_progress_fill.size.x = float(_qte.get("progress", 0.0)) * width
	_tension_fill.size.x = float(_qte.get("tension", 0.0)) * width
	_zone.position.x = (float(_qte["safe_center"]) - float(_qte["safe_width"]) * 0.5) * width
	_zone.size.x = float(_qte["safe_width"]) * width
	_needle.position.x = clampf(float(_qte["bar"]) * width, 0.0, width - _needle.size.x)
	# 拉锯戏剧感：鱼力条 + 当前段拉力染区（拉力越猛越红）+ 变向/告警提示。
	_stamina_fill.size.x = float(_qte.get("stamina", 1.0)) * width
	var phases: Array = _qte.get("phases", [])
	var idx := int(_qte.get("phase", 0))
	var pull := 1.0
	if idx < phases.size():
		pull = float(phases[idx].get("pull", 1.0))
	_zone.color = Color(0.5 + 0.4 * clampf(pull - 1.0, 0.0, 1.0),
		0.9, 0.6 - 0.35 * clampf(pull - 1.0, 0.0, 1.0), 0.25 + 0.2 * clampf(pull - 1.0, 0.0, 1.0))
	if float(_qte.get("tension", 0.0)) > 0.05:
		_fight_hint.text = "张力满了！松手缓一缓！"
	elif _bobber_lunge > 6.0:
		_fight_hint.text = "鱼变向了！追住新的张力区"
	else:
		_fight_hint.text = "大鱼拉锯中 · 鱼力 %d%%" % int(float(_qte.get("stamina", 1.0)) * 100.0)


func _soft_gradient(color: Color) -> GradientTexture2D:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
	gradient.colors = PackedColorArray([Color(color, 0.0), color, Color(color, 0.0)])
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill_from = Vector2(0, 0)
	texture.fill_to = Vector2(0, 1)
	return texture


func _panel_style(color: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.border_color = Color(0.68, 0.79, 0.69, 0.18)
	style.set_border_width_all(1)
	style.set_corner_radius_all(14)
	style.content_margin_left = 14
	style.content_margin_right = 14
	return style


func _apply_ui_theme() -> void:
	var font := SystemFont.new()
	font.font_names = PackedStringArray(["Microsoft YaHei", "SimHei", "Noto Sans CJK SC"])
	theme = PondUI.make_theme(font)


func _set_line_curve(target: Vector2, sag: float) -> void:
	var points := PackedVector2Array()
	var control := (_cast_from + target) * 0.5 + Vector2(sag * 0.24, sag)
	for i in 25:
		var weight := i / 24.0
		points.append(_cast_from.lerp(control, weight).lerp(control.lerp(target, weight), weight))
	_line.points = points
