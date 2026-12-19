class_name KoiView
extends RefCounted

## 单条锦鲤：柔性关节链运动 + 样条轮廓渲染
## （移植自「摸鱼 (Touch Fish)」MIT 协议 behavior.js + fish-renderer.js）。
## 纯 view 层：sim 零感知；大小/花色从 sim 个体表现型推导，位置与姿态归表现层。

const NUM_SEGMENTS := 12
const SEGMENT_SPACING := 8.0
const FISH_SIZE := 1.3

const FOOD_DETECT_RADIUS_SQ := 230400.0
const EAT_RADIUS_SQ := 400.0
const FEAR_RADIUS_SQ := 40000.0

# 昼夜作息（docs/38）：休眠 = 昼行鱼夜间 / 夜行鱼白天。数值【待标定】归 06。
const DORMANT_SPEED_MULT := 0.5      # 休眠游速衰减（含逗鱼逃逸，逃逸迟缓由此兑现）
const DORMANT_DEPTH_TARGET := 0.25   # 休眠贴底偏好目标深度（仅鱼形；底栖不做位移）
const DORMANT_TINT := Color(0.66, 0.70, 0.76)  # 休眠体色降饱和/偏暗（乘在 mesh.modulate）

const MAX_JOINT_TURN := 0.17
const MAX_JOINT_RATE := 3.5

const LIGHT_DIR := Vector2(0.4512, 0.8924)
const WATER_TINT := Color(0.36, 0.56, 0.52)
const SHADOW_COL := Color(0.04, 0.1, 0.11)
const OUTLINE_COL := Color(0.09, 0.14, 0.13, 0.85)
const SHEEN_COL := Color(1.0, 0.98, 0.85)
const SPOT_HI_COL := Color(1.0, 1.0, 0.92, 0.35)
const EYE_COL := Color(0.05, 0.05, 0.06)
const EYE_HI_COL := Color(0.9, 0.92, 0.9, 0.9)

# ---- 身份 ----
var species_id := "koi"
var morphology := "fish"
var render_profile: Dictionary = {}
var ind_id: int = -1
var appearance_revision := 0
var _traits: Dictionary = {}
var _appearance_rng := RandomNumberGenerator.new()
var depth := 0.0
var size_mul := 1.0

# ---- 运动学状态 ----
var pos := Vector2.ZERO
var heading := 0.0
var turn_rate := 0.0
var speed := 1.0
var base_speed := 0.6
var swim_cycle := 0.0
var _bottom_walk_timer := 0.0
var _bottom_rest_timer := 0.0
var _crab_side := 1.0
var _bottom_speed := 0.0
var _bottom_turn_velocity := 0.0
var _bottom_clock := 0.0
var shrimp_escape := 0.0
var shrimp_swim := 0.0
var shrimp_paddle_phase := 0.0
var _shrimp_move_mode := "swim"
var _shrimp_escape_time := 0.0
var _shrimp_escape_cooldown := 0.0
var _shrimp_threat_latched := false
var _shrimp_tail_motion := preload("res://view/tail_flip_swim.gd").new()
var _shrimp_tail_heading := 0.0
var mussel_open := 0.0
var _mussel_close_hold := 0.0
var body_angle := 0.0
var segments: Array = []          # [{p: Vector2, ja: float}] 头在前
var pivot_timer := 0.0
var fed_timer := 0.0
var turn_bias := 0.0
var turn_bias_target := 0.0
var turn_bias_timer := 1.0
var burst_phase := 0.0
var burst_rate := 0.3
var last_behavior := "cruise"
var dormant := false             # 昼夜作息：当前是否休眠（docs/38，逐帧由 ctx.night 推导）
var home_depth := -1.0           # _apply_depth 记录的常态深度（休眠贴底后回归）

# ---- 群体 ----
var school_id := -1
var school_frac := 0.0
var school_side := 0.0
var slot_phase := 0.0

# ---- 波动参数（个体差异）----
var wave_freq := 1.0
var wave_len := 4.3
var wave_env := 0.0
var _wave_env_k := 0.07
var _threat := 0.0
var _inward := Vector2.ZERO
var _bank_side := 0.0
var bank_contacts := 0
var _bank_stall := 0.0
var _bank_scan_timer := 0.0
var _bank_scan: Dictionary = {}
var _bank_clearance := Callable()
var _bank_clearance_certifies_water := false
var _water_revision: Variant = null
var _checked_water := Callable()
var _water_pose_dirty := true
var _spine_valid := false

# ---- 外观（由表现型推导，set_phenotype 时生成）----
var body_col := Color(0.85, 0.33, 0.16)
var color_gradient: Dictionary = {}
var sheen := 0.0
var net := 0.0
var kuchi_col := Color(0, 0, 0, 0)
var edge_col := Color(0, 0, 0, 0)
var spot_ranges: Array = []       # [u0, u1, color, pw]
var shape := {}                   # bodyLen/bodyH/headW/tailW/tailFin/fin/eye/twins
var _body_len_factor := 1.0
var _wtbl := PackedFloat32Array() # 体宽查找表（set_phenotype 预计算，避免每帧 Catmull-Rom）
# GPU renderer is owned by its scene node.
var mesh: KoiMesh


func setup(p_ind_id: int, viewport: Vector2) -> void:
	ind_id = p_ind_id
	depth = randf()
	size_mul = 1.0
	pos = Vector2(randf() * viewport.x, randf() * viewport.y)
	heading = randf() * TAU
	turn_rate = 0.0
	base_speed = (0.4 + randf() * 0.4)
	speed = base_speed
	body_angle = heading
	swim_cycle = randf() * TAU
	_bottom_walk_timer = randf_range(3.0, 9.0)
	_bottom_rest_timer = 0.0
	_crab_side = -1.0 if randf() < 0.5 else 1.0
	burst_rate = 0.3 + randf() * 0.35
	burst_phase = randf() * TAU
	_wave_env_k = 0.07 + randf() * 0.06
	turn_bias_target = (randf() - 0.5) * 0.2
	turn_bias_timer = 1.5 + randf() * 2.5
	school_frac = randf()
	school_side = (randf() - 0.5) * 110.0
	slot_phase = randf() * TAU
	wave_freq = 1.0 + randf() * 0.55
	wave_len = 4.3 + randf() * 2.3
	segments.clear()
	for i in NUM_SEGMENTS:
		segments.append({"p": pos, "ja": 0.0})
	_layout_segments()
	_update_derived()


func configure_species(id: String) -> void:
	species_id = id if not id.is_empty() else "koi"
	var definition := SpeciesCodex.get_def(species_id)
	render_profile = definition.get("render", {}).duplicate(true)
	morphology = str(render_profile.get("morphology","fish"))
	var behavior: Dictionary = definition.get("behavior", {})
	base_speed *= float(behavior.get("speed", 1.0))
	speed = base_speed
	var motion: Dictionary = render_profile.get("motion",{})
	wave_freq *= float(motion.get("wave_frequency",1.0))
	wave_len *= float(motion.get("wave_length",1.0))
	_wave_env_k *= float(motion.get("wave_amplitude",1.0))


## 新鱼生成：脊柱沿身后一字排开（全叠一点会产生退化多边形 → 三角化报错刷屏）。
func _layout_segments() -> void:
	var spacing := SEGMENT_SPACING * FISH_SIZE * size_mul * _body_len_factor
	var back := Vector2.from_angle(heading + PI)
	for i in segments.size():
		segments[i].p = pos + back * (spacing * float(i))
		segments[i].ja = heading


## 表现型 → 外观。traits: {locus_id: allele_id}
func set_phenotype(traits: Dictionary) -> void:
	if appearance_revision > 0 and traits == _traits:
		return
	_water_pose_dirty = true
	_traits = traits.duplicate(true)
	# Individual identity is persistent. Appearance randomness must not consume
	# gameplay RNG or change when the same fish is loaded into another scene.
	_appearance_rng.seed = hash("koi-skin-v1:%d" % ind_id)
	spot_ranges.clear()
	shape = {}
	if morphology != "fish":
		var shell_rd := LociCodex.render_of("shell_color", str(traits.get("shell_color", "")))
		body_col = Color(str(shell_rd.get("body", "#6f7d5a")))
		if str(traits.get("shell_color","shell_wild")) == "shell_wild" and render_profile.has("body_color"):
			body_col = Color(str(render_profile.body_color))
		shape = LociCodex.render_of("claw_type", str(traits.get("claw_type", ""))).get("shape", {}).duplicate(true)
		_body_len_factor = 0.48 if morphology == "crab" else 0.32
		appearance_revision += 1
		return
	# 底色座 → 体质（body 色 / 金属光泽 / 网纹）
	var base_rd: Dictionary = LociCodex.render_of("base_color", str(traits.get("base_color", "")))
	body_col = Color(str(base_rd.get("body", "#d8642a")))
	color_gradient = base_rd.get("gradient", {}).duplicate(true)
	# Species supplies its baseline appearance; an expressed color mutation
	# still takes precedence. Both the codex and renderer read the same profile.
	if render_profile.has("body_color") and str(traits.get("base_color",LociCodex.wild_type("base_color")))==LociCodex.wild_type("base_color"):
		body_col = Color(str(render_profile.body_color))
		color_gradient = render_profile.get("gradient",{}).duplicate(true)
	sheen = float(base_rd.get("sheen", 0.0)) * (0.8 + _appearance_rng.randf() * 0.4)
	net = float(base_rd.get("net", 0.0)) * (0.75 + _appearance_rng.randf() * 0.5)
	# 图案座 → 斑块区间（11 节坐标，s0..s1）
	var pat_rd: Dictionary = LociCodex.render_of("pattern", str(traits.get("pattern", "")))
	for pt in pat_rd.get("patches", []):
		_add_patch(float(pt.get("s0", 0)), float(pt.get("s1", 1)), str(pt.get("color", "#e0562a")), float(pt.get("pw", 0.5)))
	# 分布座 → 修饰（头斑/碎斑，view 只认 render 语义 key）
	var dist_rd: Dictionary = LociCodex.render_of("distribution", str(traits.get("distribution", "")))
	if bool(dist_rd.get("head_spot", false)) and not pat_rd.get("patches", []).is_empty():
		spot_ranges.clear()
		_add_patch(0.0, 1.2, str(pat_rd.get("patches", [{}])[0].get("color", "#e0562a")), 0.62, true)
	elif bool(dist_rd.get("scatter", false)) and not pat_rd.get("patches", []).is_empty():
		# Distribution reshapes the pattern. These ranges are already in UV
		# spine units; _add_patch expects segment indices, which collapsed the
		# old scatter patch back onto the head while retaining the large blocks.
		spot_ranges.clear()
		var patches: Array = pat_rd.get("patches",[])
		for i in 6:
			var u := 0.10+float(i)*0.095+_appearance_rng.randf_range(-0.012,0.012)
			var col := KoiShape.vary_hex(Color(str(patches[i%patches.size()].get("color","#e0562a"))),_appearance_rng.randf_range(-0.07,0.04))
			spot_ranges.append([u,u+_appearance_rng.randf_range(0.023,0.044),col,_appearance_rng.randf_range(0.22,0.36)])
	# 尾鳍 / 体型座 → shape 修饰
	shape = render_profile.get("shape",{}).duplicate(true)
	var tail_rd: Dictionary = LociCodex.render_of("tail_fin", str(traits.get("tail_fin", "")))
	shape.merge(tail_rd.get("shape", {}), true)
	var build_rd: Dictionary = LociCodex.render_of("build", str(traits.get("build", "")))
	shape.merge(build_rd.get("shape", {}), true)
	_body_len_factor = float(shape.get("bodyLen", 1.0))
	# 体宽查找表：65 个样点覆盖 bw∈[0,1]，帧内只查表不重算样条
	_wtbl = PackedFloat32Array()
	for j in 65:
		_wtbl.append(KoiShape.shape_width(float(j) / 64.0, shape, species_id == "koi"))
	# 个体色差（同品种也略有深浅）
	var tint := (_appearance_rng.randf() - 0.5) * 0.18
	body_col = KoiShape.vary_hex(body_col, tint * 1.15)
	kuchi_col = Color(0, 0, 0, 0)
	edge_col = Color(0, 0, 0, 0)
	if base_rd.has("kuchi"):
		kuchi_col = KoiShape.vary_hex(Color(str(base_rd.kuchi)), tint * 1.2)
	if base_rd.has("edge"):
		edge_col = KoiShape.vary_hex(Color(str(base_rd.edge)), tint * 1.2)
	appearance_revision += 1


func _add_patch(s0: float, s1: float, col_hex: String, pw: float, head_only: bool = false) -> void:
	var BODY_SPAN := 0.78
	var NSEG := 11.0
	var jit := func(a: float) -> float: return (_appearance_rng.randf() * 2.0 - 1.0) * a
	var u0: float = minf(BODY_SPAN, s0 / NSEG)
	var u1: float = minf(BODY_SPAN, (s1 + 1.0) / NSEG)
	var shift: float = jit.call(0.9 / NSEG)
	var mid: float = (u0 + u1) / 2.0 + shift
	var half: float = maxf(0.5 / NSEG, (u1 - u0) * (1.0 + jit.call(0.45)) / 2.0)
	var a := mid - half
	var b := mid + half
	# Keep the RNG draw so other appearance details retain their identity.
	if _appearance_rng.randf() < 0.5 and not head_only:
		var A := BODY_SPAN - b
		b = BODY_SPAN - a
		a = A
	var region_end := 0.22 if head_only else BODY_SPAN
	a = clampf(a, 0.0, region_end - 1.0 / NSEG)
	b = clampf(b, a + 1.0 / NSEG, region_end)
	var pwv: float = clampf(pw + jit.call(0.16), 0.32, 0.72)
	# vary_hex takes a 0..1 blend amount; -1.1 previously made red pigment black.
	var col := KoiShape.vary_hex(Color(col_hex), (_appearance_rng.randf() - 0.5) * 0.18 * 1.6 + (-0.11 if _appearance_rng.randf() < 0.18 else 0.0))
	spot_ranges.append([a, b, col, pwv])


## 大小由 sim 成长进度驱动（04：大小可见）。
func apply_growth(growth: float) -> void:
	_terrain_growth=growth
	var next_size := (0.45 + growth * 0.4 + depth * 0.15)*float(render_profile.get("size",1.0))
	if not is_equal_approx(next_size,size_mul): _water_pose_dirty = true
	size_mul = next_size
	_update_derived()


func _update_derived() -> void:
	var body_len := (NUM_SEGMENTS - 1) * SEGMENT_SPACING * FISH_SIZE * size_mul * _body_len_factor
	wave_env = body_len * _wave_env_k


func body_length() -> float:
	return (NUM_SEGMENTS - 1) * SEGMENT_SPACING * FISH_SIZE * size_mul * _body_len_factor


# ============================================================ 行为

## ctx: {vp, dt, schools(KoiSchools), foods(Array[{p}]), mouse(Vector2), mouse_active(bool), kois(Array[KoiView])}
var _terrain_growth := 0.0
var _terrain_size := Vector2.ZERO
var _terrain_minimum := 0.0
var _terrain_water := Callable(self,"_terrain_point_allowed")
var _terrain_clear := Callable(self,"_terrain_point_clearance")

func required_water_depth() -> float:
	var profile: Dictionary=SpeciesCodex.get_def(species_id).get("terrain_navigation",{})
	var young := float(profile.get("juvenile_depth",.12 if morphology=="fish" else .02))
	var adult := float(profile.get("adult_depth",.45 if morphology=="fish" else .02))
	var extra := float(profile.get("long_fin_extra",.08)) * clampf(float(shape.get("tailFin",1.0))-1.0,0.0,1.0)
	return clampf(lerpf(young,adult,clampf(_terrain_growth,0.0,1.0))+extra,.01,.75)

func _terrain_point_allowed(point: Vector2) -> bool:
	return PondLandscape.habitat_water(point,_terrain_size,_terrain_minimum)
func _terrain_point_clearance(point: Vector2) -> float:
	return PondLandscape.habitat_clearance(point,_terrain_size,_terrain_minimum)

func habitat_test(base: Callable, size: Vector2) -> Callable:
	if PondLandscape._selected!="stream" or not PondLandscape.shore_enabled: return base
	_terrain_size=size
	var minimum := ceilf(required_water_depth()*20.0)/20.0
	if not is_equal_approx(minimum,_terrain_minimum): _water_pose_dirty=true
	_terrain_minimum=minimum
	return _terrain_water

func update(ctx: Dictionary) -> void:
	# 昼夜作息（docs/38）：activity 与当前时段不符 = 休眠。全形态通用，
	# 鱼形走游速衰减 + 贴底；底栖只做活动量衰减（不做沉底位移，观感怪异）。
	var act := str(SpeciesCodex.get_def(species_id).get("activity", "diurnal"))
	dormant = (act == "nocturnal") != bool(ctx.get("night", false))
	if bool(ctx.get("terrain_navigation",false)) and PondLandscape._selected=="stream" and PondLandscape.shore_enabled:
		ctx=ctx.duplicate()
		ctx["water_test"]=habitat_test(ctx.get("water_test",Callable()),ctx.vp)
		ctx["water_clearance"]=_terrain_clear
		ctx["water_revision"]=[ctx.get("water_revision"),_terrain_minimum]
	if morphology != "fish":
		_update_bottom(ctx)
		return
	var wet: Callable = ctx.get("water_test", Callable())
	_bank_clearance = ctx.get("water_clearance", Callable())
	# Stream depth clearance is a steering heuristic, not a guaranteed empty
	# disk. Only explicitly conservative shore fields may bypass exact probes.
	_bank_clearance_certifies_water = bool(ctx.get("water_clearance_conservative",false)) and _bank_clearance != _terrain_clear
	var revision: Variant = ctx.get("water_revision")
	if revision == null or revision != _water_revision or wet != _checked_water or _water_pose_dirty:
		ensure_water_pose(wet, ctx.vp)
		_water_revision = revision
		_checked_water = wet
		_water_pose_dirty = false
	var previous_pos := pos
	var previous_body_angle := body_angle
	var previous_segments := segments.duplicate(true) if wet.is_valid() else []
	var dt: float = ctx.dt
	_bank_scan_timer -= dt
	var dt_mult := dt * 60.0
	var vp: Vector2 = ctx.vp
	var wrap_edges: bool = ctx.get("wrap_edges",false)
	var foods: Array = ctx.foods
	var kois: Array = ctx.kois

	if fed_timer > 0.0:
		fed_timer -= dt_mult

	# 找最近食物
	var target = null
	var min_d_sq := INF
	if fed_timer <= 0.0:
		for f in foods:
			if wet.is_valid() and not wet.call(f.p): continue
			var d_sq := pos.distance_squared_to(f.p)
			if d_sq < min_d_sq:
				min_d_sq = d_sq
				target = f

	var eff_base := base_speed
	if dormant: eff_base *= DORMANT_SPEED_MULT   # 休眠慢游（逗鱼逃逸同源衰减，docs/38）
	var body_len := body_length()
	var min_turn_radius := body_len * 0.6
	var desired_turn := 0.0
	var desired_speed := eff_base
	var behavior := "cruise"
	var want_heading := NAN

	var flock := _flock_influence(kois, vp)

	# 边缘回避
	var fwd := Vector2.from_angle(heading)
	var safe_margin := maxf(50.0, body_len)
	var probe_dist := maxf(min_turn_radius * 1.15, speed * 60.0 * 0.9)
	_threat = 0.0
	_inward = Vector2.ZERO
	if not wrap_edges:
		_consider_edge(vp.x - pos.x, fwd.x, Vector2(-1, 0), safe_margin, probe_dist)
		_consider_edge(pos.x, -fwd.x, Vector2(1, 0), safe_margin, probe_dist)
		_consider_edge(vp.y - pos.y, fwd.y, Vector2(0, -1), safe_margin, probe_dist)
		_consider_edge(pos.y, -fwd.y, Vector2(0, 1), safe_margin, probe_dist)
	# Look ahead with the body's clearance, then choose a consistent route around the bank.
	var water_test: Callable = ctx.get("water_test", Callable())
	if water_test.is_valid():
		var bank := _bank_route(water_test)
		if bank.threat > _threat:
			_threat = bank.threat
			_inward = Vector2.from_angle(bank.angle)
	var edge_threat := clampf(_threat, 0.0, 1.0)
	var food_wins: bool = target != null and min_d_sq < FOOD_DETECT_RADIUS_SQ and edge_threat < 0.5

	if edge_threat > 0.04 and not food_wins:
		behavior = "edge"
		want_heading = _inward.angle()
		desired_turn = clampf(KoiSchools._wrap(want_heading - heading) * 3.0, -1.45, 1.45)
		desired_speed = eff_base * lerpf(1.0, 0.18, edge_threat)
	elif food_wins:
		behavior = "food"
		want_heading = (target.p - pos).angle()
		desired_turn = clampf(KoiSchools._wrap(want_heading - heading) * 2.6, -1.45, 1.45)
		var fd := sqrt(min_d_sq)
		var near := clampf((fd - 14.0) / 110.0, 0.34, 1.0)
		desired_speed = eff_base * 2.2 * near
		if min_d_sq < EAT_RADIUS_SQ or _body_touches(target.p):
			foods.erase(target)
			fed_timer = 51.0
	elif ctx.mouse_active and pos.distance_squared_to(ctx.mouse) < FEAR_RADIUS_SQ:
		behavior = "flee"
		want_heading = (pos - ctx.mouse).angle()
		desired_turn = clampf(KoiSchools._wrap(want_heading - heading) * 2.7, -1.35, 1.35)
		desired_speed = eff_base * 2.8
	elif school_id >= 0 and ctx.schools.schools.size() > 0:
		behavior = "school"
		var s: Dictionary = ctx.schools.schools[school_id % ctx.schools.schools.size()]
		var want_back := lerpf(18.,ctx.schools.QUEUE_LEN,clampf(school_frac,0.,1.))
		var orbit_phase := float(s.arc)*.021 + slot_phase
		var tp = ctx.schools.trail_point(s, want_back + sin(orbit_phase)*16.0)
		var tx: Vector2 = pos
		if tp != null:
			var side_n := Vector2(-tp.t.y, tp.t.x)
			var side: float = school_side + cos(orbit_phase * .82) * 10.0
			tx = tp.p + side_n * side
		if wrap_edges:
			var span := vp + Vector2.ONE * float(ctx.get("wrap_padding",wrap_margin())) * 2.0
			tx = pos + Vector2(wrapf(tx.x-pos.x,-span.x*0.5,span.x*0.5),wrapf(tx.y-pos.y,-span.y*0.5,span.y*0.5))
		var fwd_v: Vector2 = tp.t if tp != null else Vector2.from_angle(s.heading)
		if wet.is_valid() and not wet.call(tx):
			tx=pos
			fwd_v=Vector2.from_angle(heading)
		var dv: Vector2 = fwd_v * float(s.cur_speed) + (tx - pos) * 0.008
		if dv.length() > 0.001:
			want_heading = dv.angle()
			desired_turn = clampf(KoiSchools._wrap(want_heading - heading) * 2.2, -1.2, 1.2)
			var err := pos.distance_to(tx)
			var catch_up := minf(2.6, 1.0 + err / 90.0)
			desired_speed = minf(dv.length(), float(s.cur_speed) * catch_up)
	else:
		# 自由巡游：随机偏转 + 爆发节奏
		turn_bias_timer -= dt
		if turn_bias_timer <= 0.0:
			turn_bias_target = (randf() - 0.5) * 0.26
			turn_bias_timer = 1.8 + randf() * 3.2
		turn_bias += (turn_bias_target - turn_bias) * minf(1.0, dt / 1.25)
		desired_turn = turn_bias
		burst_phase += dt * burst_rate
		desired_speed = eff_base * (0.78 + 0.34 * (0.5 + 0.5 * sin(burst_phase)))

	last_behavior = behavior
	# 群体影响叠加（除 edge 外）
	if behavior != "edge":
		if behavior == "school":
			desired_turn += flock.sep_turn * 0.3
		else:
			var fw := 0.6 if behavior == "food" else (0.45 if behavior == "flee" else 1.0)
			desired_turn += flock.turn * fw

	# 掉头（目标在身后）
	var pivot := false
	if not is_nan(want_heading) and behavior != "school":
		pivot = absf(KoiSchools._wrap(want_heading - heading)) > 2.39
	if pivot:
		pivot_timer = 0.8
	elif pivot_timer > 0.0:
		pivot_timer -= dt
		pivot = true
	if pivot and not is_nan(want_heading):
		desired_turn = clampf(KoiSchools._wrap(want_heading - heading) * 2.6, -2.6, 2.6)
		desired_speed = minf(desired_speed, eff_base * 0.36)

	# 转向限速：角速度上限 = 速度 / 转弯半径
	var speed_per_sec: float = maxf(minf(speed, desired_speed), eff_base * 0.08) * 60.0
	var turn_radius := min_turn_radius
	if pivot:
		turn_radius = min_turn_radius * 0.05
	elif behavior == "edge":
		turn_radius = min_turn_radius * 0.18
	elif behavior == "food":
		turn_radius = min_turn_radius * 0.26
	elif school_id >= 0:
		turn_radius = min_turn_radius * 0.32
	if water_test.is_valid(): turn_radius = maxf(turn_radius, body_len * 0.48)
	var cap := 2.6 if pivot else (2.0 if behavior == "edge" else (1.6 if (behavior == "food" or behavior == "flee") else 1.15))
	var max_turn_rate: float = minf(cap, speed_per_sec / turn_radius)
	if _bank_stall > 0.15 and behavior == "edge": max_turn_rate = maxf(max_turn_rate, 1.8)
	var turn_acc := 7.0 if pivot else (4.0 if behavior == "edge" else 2.6)
	desired_turn = clampf(desired_turn, -max_turn_rate, max_turn_rate)
	turn_rate += clampf(desired_turn - turn_rate, -turn_acc * dt, turn_acc * dt)
	turn_rate = clampf(turn_rate, -max_turn_rate, max_turn_rate)
	heading = KoiSchools._wrap(heading + turn_rate * dt)

	# 速度趋近
	var speed_response := 1.8 if desired_speed > speed else 1.15
	if pivot:
		speed_response = 3.5
	if behavior == "food" or behavior == "flee":
		speed_response = 4.5
	speed += (desired_speed - speed) * minf(1.0, speed_response * dt)
	speed = clampf(speed, eff_base * (0.12 if behavior == "edge" else 0.42), eff_base * 3.2)

	# 积分 + 边界防穿
	var vel := Vector2.from_angle(heading) * speed * dt_mult
	var flow: PondFlow = ctx.get("flow")
	if flow != null:
		var drift := flow.current_at(pos,depth)*dt
		var safe_drift := true
		for i in range(1, maxi(1, ceili(drift.length()/4.0)) + 1):
			if not water_pose_valid(water_test, drift * float(i) / maxi(1, ceili(drift.length()/4.0))):
				safe_drift = false
				break
		if safe_drift:
			# Current advects the whole fish; moving only its head stretches the spine.
			pos += drift
			for joint in segments: joint.p += drift
			previous_pos += drift
			for joint in previous_segments: joint.p += drift
	# Sweep the head as well as checking the final body pose: strong flow cannot tunnel through a narrow bank.
	if water_test.is_valid():
		for step_index in range(1, maxi(1, ceili(vel.length() / 4.0)) + 1):
			if not _wet_disk(pos + vel * float(step_index) / maxi(1, ceili(vel.length() / 4.0)), 4.0, water_test):
				vel = Vector2.ZERO
				break
	_bank_stall = _bank_stall + dt if vel.length_squared() < 0.0004 else 0.0
	if _bank_stall > 0.15: _bank_scan_timer = minf(_bank_scan_timer, 0.03)
	pos += vel
	if not wrap_edges:
		if pos.x < 0.0:
			pos.x = 0.0
			heading = atan2(sin(heading), absf(cos(heading)))
			turn_rate = 0.0
		elif pos.x > vp.x:
			pos.x = vp.x
			heading = atan2(sin(heading), -absf(cos(heading)))
			turn_rate = 0.0
		if pos.y < 0.0:
			pos.y = 0.0
			heading = atan2(absf(sin(heading)), cos(heading))
			turn_rate = 0.0
		elif pos.y > vp.y:
			pos.y = vp.y
			heading = atan2(-absf(sin(heading)), cos(heading))
			turn_rate = 0.0

	# 关节链跟随：头节=位置，后续节段朝前一节，限制单节转角与角速度
	swim_cycle += (1.45 + speed * 60.0 * 0.075) * dt
	_follow_spine(dt, water_test)
	if water_test.is_valid() and not _spine_valid and not water_pose_valid(water_test):
		bank_contacts += 1
		_bank_stall += dt
		var accepted := false
		# Keep swimming forwards, shortening the step while the head finishes turning.
		for fraction in [0.5, 0.2, 0.0]:
			pos = previous_pos + vel * fraction
			body_angle = previous_body_angle
			segments = previous_segments.duplicate(true)
			_follow_spine(dt, water_test)
			if water_pose_valid(water_test):
				accepted = true
				break
		if not accepted:
			pos = previous_pos
			body_angle = previous_body_angle
			segments = previous_segments
		speed = minf(speed, eff_base * 0.25)
		last_behavior = "edge"

	if wrap_edges: wrap_offscreen(vp,float(ctx.get("wrap_padding",wrap_margin())))

## A padded domain keeps the complete body, fins and tail offscreen at transfer.
func wrap_margin() -> float:
	return body_length() * 2.0 + 48.0

func wrap_offscreen(vp: Vector2, padding: float = -1.0) -> Vector2:
	if padding < 0.0: padding = wrap_margin()
	var shifted := Vector2(wrapf(pos.x,-padding,vp.x+padding),wrapf(pos.y,-padding,vp.y+padding))
	var offset := shifted-pos
	if offset.length_squared() > 0.0:
		pos = shifted
		for joint in segments: joint.p += offset
	return offset

func _follow_spine(dt: float, wet: Callable) -> void:
	_spine_valid = _wet_disk(pos,4.0,wet)
	segments[0].p = pos
	var spacing := SEGMENT_SPACING * FISH_SIZE * size_mul * _body_len_factor
	var prev_angle := body_angle
	var first_joint := NAN
	var dt_step: float = minf(MAX_JOINT_RATE * dt, MAX_JOINT_TURN)
	for i in range(1, NUM_SEGMENTS):
		var prev: Dictionary = segments[i - 1]
		var curr: Dictionary = segments[i]
		var d: Vector2 = prev.p - curr.p
		var a := d.angle() if d.length() > 0.001 else prev_angle
		var dj := KoiSchools._wrap(a - prev_angle)
		if not wet.is_valid(): a = prev_angle + clampf(dj, -MAX_JOINT_TURN, MAX_JOINT_TURN)
		var candidate: Vector2 = prev.p - Vector2.from_angle(a) * spacing
		var u := float(i) / float(NUM_SEGMENTS - 1)
		var radius := body_length() * 0.78 * 0.168 * float(shape.get("bodyH", 1.0)) * KoiMesh.BODY_WIDTH_SCALE * _width_lerp(u) + wave_env * u * u + 3.0
		if wet.is_valid() and not _wet_joint(candidate, radius, a, wet):
			# Bend the trailing joint around the local shoreline at its original spacing.
			var fitted := false
			for offset in [0.08,-0.08,0.16,-0.16,0.24,-0.24,0.36,-0.36,0.5,-0.5]:
				var trial_angle: float = a + offset
				var trial: Vector2 = prev.p - Vector2.from_angle(trial_angle) * spacing
				if _wet_joint(trial, radius, trial_angle, wet):
					candidate = trial
					a = trial_angle
					fitted = true
					break
			if not fitted:
				_spine_valid = false
				prev_angle = float(curr.ja)
				continue
		curr.p = candidate
		var dj2 := KoiSchools._wrap(a - curr.ja)
		curr.ja += clampf(dj2, -dt_step, dt_step)
		a = curr.ja if i > 1 else a
		if i == 1:
			first_joint = curr.ja
		prev_angle = a
	if not is_nan(first_joint):
		body_angle = first_joint


func _bank_route(wet: Callable) -> Dictionary:
	if _bank_scan_timer > 0.0 and not _bank_scan.is_empty(): return _bank_scan
	# Stagger the initial scan deadlines so a whole newly entered pond does
	# not repeat its expensive lookahead on the same render frame.
	_bank_scan_timer = 0.02 + float(posmod(ind_id,7))/60.0 if _bank_scan.is_empty() else 0.12
	var radius := body_length() * 0.78 * 0.168 * float(shape.get("bodyH", 1.0)) * KoiMesh.BODY_WIDTH_SCALE + 7.0
	var horizon := maxf(body_length() * 2.2, maxf(speed,base_speed) * 60.0 * 1.1) + radius
	var forward_room := _bank_room(heading, radius, horizon, wet)
	var threat := 1.0 - smoothstep(0.22, 0.96, forward_room)
	if threat < 0.04:
		_bank_side = 0.0
		_bank_scan = {"threat":0.0,"angle":heading}
		return _bank_scan
	var best_angle := heading
	var best_score := -INF
	for offset in [-2.6,-2.0,-1.4,-0.9,-0.45,0.45,0.9,1.4,2.0,2.6,PI]:
		var room := _bank_room(heading + offset, radius, horizon, wet)
		var continuity := 0.12 if signf(offset) == _bank_side else 0.0
		var score := room + cos(offset) * 0.12 + continuity
		if score > best_score:
			best_score = score
			best_angle = heading + offset
	_bank_side = signf(KoiSchools._wrap(best_angle-heading))
	_bank_scan = {"threat":threat,"angle":best_angle}
	return _bank_scan

func _bank_room(angle: float, radius: float, horizon: float, wet: Callable) -> float:
	var direction := Vector2.from_angle(angle)
	# Never skip the first few pixels: a coarse distant probe can see open water
	# on the far side of a narrow bank while the next actual swim step is blocked.
	# Fine reeds can leave a navigable pixel directly before a thin bank edge.
	# Start inside the actual next head sweep, using its same four-pixel envelope.
	var distance := minf(1.0,horizon)
	while distance <= horizon:
		var point := pos + direction * distance
		var clearance := minf(radius, 4.0 + distance * 0.18)
		var room := float(_bank_clearance.call(point)) if _bank_clearance.is_valid() else 0.0
		if room <= clearance and not _wet_disk(point, clearance, wet):
			return maxf(0.0,(distance-1.0)/horizon)
		if distance == horizon: break
		# Distance field skips only known open water; near banks retain 3 px probes.
		distance = minf(horizon,distance + maxf(3.0,room-clearance))
	return 1.0

## A conservative body envelope includes lateral swimming motion, rather than only the head.
func _wet_disk(point: Vector2, radius: float, wet: Callable) -> bool:
	if not wet.is_valid(): return true
	# The conservative distance field certifies empty water. Exact silhouette
	# probes remain necessary close to banks and for callers without a field.
	if _bank_clearance_certifies_water and _bank_clearance.is_valid() and float(_bank_clearance.call(point)) > radius:
		return true
	if not wet.call(point): return false
	for direction in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
		if not wet.call(point + direction * radius): return false
	return true

func _wet_joint(point: Vector2, radius: float, angle: float, wet: Callable) -> bool:
	if not wet.is_valid(): return true
	if _bank_clearance_certifies_water and _bank_clearance.is_valid() and float(_bank_clearance.call(point)) > radius:
		return true
	var normal := Vector2.from_angle(angle + PI * 0.5)
	for lateral in [-1.0,-0.5,0.0,0.5,1.0]:
		if not wet.call(point + normal * radius * lateral): return false
	return true

func water_pose_valid(wet: Callable, offset: Vector2 = Vector2.ZERO) -> bool:
	if not wet.is_valid(): return true
	if morphology=="shrimp":
		# The head-centred view has a long abdomen behind it. Reserve the whole
		# body and the curled escape pose, rather than checking only the head.
		return _wet_disk(pos+offset-Vector2.from_angle(heading)*16.0*size_mul,24.0*size_mul+3.0,wet)
	if morphology != "fish": return _wet_disk(pos + offset, 18.0 * size_mul + 3.0, wet)
	var half_width := body_length() * 0.78 * 0.168 * float(shape.get("bodyH", 1.0)) * KoiMesh.BODY_WIDTH_SCALE
	for i in segments.size():
		var u := float(i) / float(NUM_SEGMENTS - 1)
		var radius := half_width * _width_lerp(u) + wave_env * u * u + 3.0
		if i == 0:
			if not _wet_disk(segments[i].p + offset, 4.0, wet): return false
			continue
		var angle := Vector2(segments[i-1].p - segments[i].p).angle()
		if not _wet_joint(segments[i].p + offset, radius, angle, wet): return false
		if i > 0 and Vector2(segments[i].p).distance_to(segments[i-1].p) > body_length() / float(NUM_SEGMENTS-1) * 1.3: return false
	return true

## Used on spawn, growth or an environment change; ordinary movement retains its last wet pose.
func ensure_water_pose(wet: Callable, vp: Vector2) -> void:
	if water_pose_valid(wet): return
	# A wallpaper fish may be outside the frame when banks are restored.
	var origin := pos.clamp(Vector2.ZERO,vp)
	var old_heading := heading
	for ring in 26:
		for ray in 16:
			pos = origin + Vector2.from_angle(float(ray) * TAU / 16.0) * float(ring) * 24.0
			if not Rect2(Vector2.ZERO, vp).has_point(pos) or not _wet_disk(pos, 8.0, wet): continue
			for facing in 8:
				heading = old_heading + float(facing) * TAU / 8.0
				_layout_segments()
				if water_pose_valid(wet) and (morphology != "fish" or _bank_room(heading, body_length()*0.15+7.0, body_length()*1.5, wet) >= 0.75):
					body_angle = heading
					_bank_scan_timer = 0.0
					return
	pos = origin
	heading = old_heading
	_layout_segments()

func _consider_edge(room: float, comp: float, dir: Vector2, margin: float, probe: float) -> void:
	if comp <= 0.02:
		return
	var t := (room - margin) / (comp * probe)
	if t < 1.0:
		var w := 1.0 - maxf(0.0, t)
		if w > _threat:
			_threat = w
			_inward = dir


func _flock_influence(kois: Array, _vp: Vector2) -> Dictionary:
	var sep := Vector2.ZERO
	var align := Vector2.ZERO
	var center := Vector2.ZERO
	var neighbors := 0
	var own_len := body_length()
	for other in kois:
		var o := other as KoiView
		if o == null or o == self:
			continue
		var d := pos.distance_to(o.pos)
		if d < 0.001:
			continue
		var personal_space: float = (own_len + o.body_length()) * 0.6
		var perception: float = maxf(KoiSchools.SCHOOL_PERCEIVE_MIN, (own_len + o.body_length()) * KoiSchools.SCHOOL_PERCEIVE_K)
		if d <= perception:
			if d < personal_space:
				sep += (pos - o.pos).normalized() * (1.0 - d / personal_space)
			if school_id >= 0 and school_id == o.school_id and species_id == o.species_id:
				neighbors += 1
				align += Vector2.from_angle(o.heading) * o.speed
				center += o.pos
	var force := Vector2.ZERO
	if sep.length() > 0.001:
		force += sep.normalized() * KoiSchools.SEP_W
	if neighbors > 0:
		if align.length() > 0.001:
			force += align.normalized() * KoiSchools.ALIGN_W
		var coh: Vector2 = center / neighbors - pos
		if coh.length() > 0.001:
			force += coh.normalized() * KoiSchools.COH_W
	return {"turn": _turn_from(force, KoiSchools.MAX_STEER), "sep_turn": _turn_from(sep.normalized() * KoiSchools.SEP_W, KoiSchools.MAX_STEER)}


func _turn_from(f: Vector2, cap: float) -> float:
	if f.length() < 0.001:
		return 0.0
	var h := f.angle()
	return KoiSchools._wrap(h - heading) * minf(cap, f.length()) * 1.25


func _body_touches(food_p: Vector2) -> bool:
	var rr := body_length() * 0.16 + 11.0
	for i in mini(10, segments.size()):
		if segments[i].p.distance_squared_to(food_p) < rr * rr:
			return true
	return false


# ============================================================ 渲染采样

## 体宽查表（bw∈[0,1] → 半宽系数）。
func _width_lerp(bw: float) -> float:
	var n := _wtbl.size()
	if n < 2:
		return KoiShape.shape_width(bw, shape, species_id == "koi")
	var x := clampf(bw, 0.0, 1.0) * float(n - 1)
	var i := mini(int(x), n - 2)
	return lerpf(_wtbl[i], _wtbl[i + 1], x - float(i))


## 波动叠加后的脊柱点列。
func _wave_points() -> PackedVector2Array:
	var nl := NUM_SEGMENTS - 1
	var wpts := PackedVector2Array()
	wpts.resize(NUM_SEGMENTS)
	wpts[0] = segments[0].p
	for i in range(1, NUM_SEGMENTS):
		var d: Vector2 = segments[i].p - segments[i - 1].p
		var n := Vector2(-d.y, d.x).normalized() if d.length() > 0.001 else Vector2.ZERO
		var u := float(i) / float(nl)
		var off := sin(swim_cycle * wave_freq - u * wave_len) * wave_env * u * u
		wpts[i] = segments[i].p + n * off
	return wpts


## 脊柱弧长参数化：u∈[0,1] → {p, t(切向), n(法向)}。
func _spine_at(wpts: PackedVector2Array, cum: PackedFloat32Array, total: float, u: float) -> Dictionary:
	var d := u * total
	var i := 1
	while i < cum.size() - 1 and cum[i] < d:
		i += 1
	var seg_len: float = maxf(1e-4, cum[i] - cum[i - 1])
	var t: float = (d - cum[i - 1]) / seg_len
	var a: Vector2 = wpts[i - 1]
	var b: Vector2 = wpts[i]
	var tx := (b - a) / maxf(1e-6, a.distance_to(b))
	return {"p": a.lerp(b, t), "t": tx, "n": Vector2(-tx.y, tx.x)}


## 底栖动物不挂鱼群、不追浮饵、不受水流平移；只在有效水域缓行。
func _update_bottom(ctx: Dictionary) -> void:
	var dt: float = ctx.dt
	var frightened := bool(ctx.mouse_active) and pos.distance_squared_to(ctx.mouse) < 10000.0
	_bottom_clock += dt
	if morphology=="mussel":
		ensure_water_pose(ctx.get("water_test",Callable()),ctx.vp)
		_mussel_close_hold = 1.5 if frightened else maxf(0.0,_mussel_close_hold-dt)
		var opening := 0.0 if _mussel_close_hold>0 else 0.6+sin(_bottom_clock*0.45+float(ind_id)*0.7)*0.14
		mussel_open = lerpf(mussel_open,opening,1.0-exp(-dt*(8.0 if opening==0.0 else 0.65)))
		_bottom_speed = 0.0
		last_behavior = "closed" if _mussel_close_hold>0 else "filter"
		return
	if morphology=="shrimp":
		_update_shrimp(ctx,frightened)
		return
	_bottom_walk_timer -= dt
	_bottom_rest_timer = maxf(0.0, _bottom_rest_timer - dt)
	if _bottom_walk_timer <= 0.0:
		_bottom_walk_timer = randf_range(5.0, 11.0)
		_bottom_rest_timer = randf_range(0.7, 1.8)
		if morphology == "crab" and randf() < 0.35:
			_crab_side *= -1.0
	turn_bias_timer -= dt
	if turn_bias_timer <= 0.0:
		turn_bias_target = randf_range(-0.35, 0.35)
		turn_bias_timer = randf_range(2.0, 5.0)
	if _bottom_rest_timer <= 0.0 and not (frightened and morphology == "snail"):
		var turn_limit := 0.18 if morphology == "crab" else 0.09
		_bottom_turn_velocity = move_toward(_bottom_turn_velocity,clampf(turn_bias_target,-turn_limit,turn_limit),dt*0.25)
		heading += _bottom_turn_velocity * dt
	var move_speed := base_speed * 22.0 * size_mul
	if dormant: move_speed *= DORMANT_SPEED_MULT   # 底栖休眠：只衰减活动量，不做沉底位移（docs/38）
	if _bottom_rest_timer > 0.0 and not frightened:
		move_speed = 0.0
	if frightened:
		if morphology == "snail":
			move_speed = 0.0
		else:
			heading = rotate_toward(heading, (pos - Vector2(ctx.mouse)).angle() - _crab_side * PI * 0.5, dt * 3.0)
			move_speed *= 1.6
	# Smooth propulsion; a snail's whole body must not surge with each muscle wave.
	_bottom_speed = move_toward(_bottom_speed,move_speed,dt*maxf(base_speed*22.0*size_mul,1.0)*2.5)
	move_speed = _bottom_speed
	var travel_angle := heading + _crab_side * PI * 0.5 if morphology == "crab" else heading
	var step := Vector2.from_angle(travel_angle) * move_speed * dt
	var candidate := pos + step
	var vp: Vector2 = ctx.vp
	var wet: Callable = ctx.get("water_test", Callable())
	ensure_water_pose(wet, vp)
	candidate = pos + step
	var inside := Rect2(Vector2(18, 18), (vp - Vector2(36, 36)).max(Vector2.ONE)).has_point(candidate)
	var can_move: bool = inside and _wet_disk(candidate, 18.0 * size_mul + 3.0, wet)
	if can_move:
		pos = candidate
		swim_cycle += step.length() * (0.85 * _crab_side if morphology == "crab" else 1.4) / maxf(size_mul, 0.25)
	elif move_speed > 0.0:
		_bottom_speed = 0.0
		heading += dt * 0.8
	body_angle = heading if morphology=="crab" else lerp_angle(body_angle,heading,minf(1.0,dt*1.6))
	last_behavior = "withdraw" if frightened and morphology == "snail" else "crawl" if step.length_squared() > 0.0 and can_move else "rest"

func _update_shrimp(ctx: Dictionary, frightened: bool) -> void:
	var dt: float = ctx.dt
	var vp: Vector2 = ctx.vp
	var wet: Callable = ctx.get("water_test",Callable())
	ensure_water_pose(wet,vp)
	var wet_heading := heading
	_shrimp_escape_cooldown = maxf(0.0,_shrimp_escape_cooldown-dt)
	if not frightened: _shrimp_threat_latched = false
	if frightened and not _shrimp_threat_latched and _shrimp_escape_cooldown<=0:
		# A brief disturbance produces one startle, then a settling pause.
		# Repeated flips belong to prolonged escape, not every nearby cursor.
		_shrimp_tail_motion.start()
		_shrimp_tail_heading = heading
		_shrimp_escape_cooldown = 3.0
		_shrimp_threat_latched = true
		_shrimp_move_mode = "forage"
		_bottom_walk_timer = randf_range(1.5,2.2)
		_bottom_rest_timer = _bottom_walk_timer
	_bottom_walk_timer -= dt
	_bottom_rest_timer = maxf(0.0,_bottom_rest_timer-dt)
	if _bottom_walk_timer<=0:
		if _shrimp_move_mode=="forage":
			_shrimp_move_mode = "swim" if randf()<0.8 else "crawl"
			_bottom_walk_timer = randf_range(3.5,6.0)
			_bottom_rest_timer = 0.0
		else:
			_shrimp_move_mode = "forage"
			_bottom_walk_timer = randf_range(1.2,2.6)
			_bottom_rest_timer = _bottom_walk_timer
	turn_bias_timer -= dt
	if turn_bias_timer<=0:
		turn_bias_target = randf_range(-0.28,0.28)
		turn_bias_timer = randf_range(2.0,4.0)
	var tail_distance: float = _shrimp_tail_motion.advance(dt)*size_mul
	var escape: bool = _shrimp_tail_motion.active or tail_distance>0.0
	shrimp_escape = _shrimp_tail_motion.curl
	_shrimp_escape_time = maxf(0.0,TailFlipSwim.PERIOD-_shrimp_tail_motion.elapsed) if _shrimp_tail_motion.active else 0.0
	if escape:
		heading = _shrimp_tail_heading
	else:
		if _bottom_rest_timer<=0:
			_bottom_turn_velocity = move_toward(_bottom_turn_velocity,turn_bias_target,dt*0.4)
			heading += _bottom_turn_velocity*dt
	if not water_pose_valid(wet): heading = wet_heading
	var swimming := _shrimp_move_mode=="swim" and _bottom_rest_timer<=0 and not escape and not frightened
	# Stay off the bottom through the decelerating glide, then plant the feet.
	var lift_target := 1.0 if swimming else clampf((_bottom_speed-base_speed*22.0*size_mul)/(base_speed*60.0*size_mul),0.0,1.0)
	if escape: lift_target = 1.0
	shrimp_swim = move_toward(shrimp_swim,lift_target,dt*(2.0 if swimming else 2.8))
	var speed_limit := base_speed*lerpf(22.0,95.0,shrimp_swim)*size_mul
	if dormant: speed_limit *= DORMANT_SPEED_MULT   # 虾休眠：活动量衰减（docs/38）
	var target_speed := 0.0 if _bottom_rest_timer>0 or (frightened and not escape) else speed_limit
	_bottom_speed = move_toward(_bottom_speed,target_speed,dt*lerpf(10.0,40.0,shrimp_swim)*size_mul)
	if escape: _bottom_speed = 0.0
	# Five phased power strokes give almost continuous thrust, with a small
	# speed ripple rather than fish-like tail oscillation or walking in midwater.
	shrimp_paddle_phase += dt*TAU*lerpf(1.3,4.2,shrimp_swim)
	if swimming: _bottom_speed = minf(_bottom_speed,speed_limit*(0.98+0.02*sin(shrimp_paddle_phase*5.0)))
	var velocity := -Vector2.from_angle(heading)*tail_distance/maxf(dt,0.001) if escape else Vector2.from_angle(heading)*_bottom_speed
	var step := velocity*dt
	var candidate := pos+step
	var margin := Vector2.ONE*(24.0*size_mul+3.0)
	var center := candidate-Vector2.from_angle(heading)*16.0*size_mul
	var inside := Rect2(margin,(vp-margin*2.0).max(Vector2.ONE)).has_point(center)
	var can_move := inside and water_pose_valid(wet,step)
	if can_move:
		pos = candidate
		swim_cycle += step.length()/maxf(size_mul,0.25)
	else:
		_bottom_speed = 0.0
		if escape: _shrimp_tail_motion.stop()
		if not escape:
			var before_turn := heading
			heading += dt*0.8
			if not water_pose_valid(wet):
				heading = before_turn-dt*0.8
				if not water_pose_valid(wet): heading = before_turn
	body_angle = lerp_angle(body_angle,heading,minf(1.0,dt*2.5))
	last_behavior = "tail_flip" if escape else "swim" if swimming and can_move else "crawl" if step.length_squared()>0.001 and can_move else "forage"
