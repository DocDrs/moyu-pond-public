## 鱼群视图管理 —— sim 个体 ↔ KoiView 的增删同步 + 领头鱼群 + 食物粒子。
##
## 运动学/渲染归 KoiView（移植「摸鱼 (Touch Fish)」，MIT）；本类只做：
## sim 同步、纵深映射（物种水层 → depth，显式字典禁索引）、食物视觉粒子。
## sim 结算仍走 Pond.feed——view 食物纯表现，两套互不污染。
class_name FishSchool
extends Node2D

const LAYER_DEPTH := {
	"surface": 0.85,
	"mid": 0.55,
	"bottom": 0.28,
}
const FOOD_LIFE := 60.0          # 视觉食物超时消失
const FOOD_PER_SCOOP := 6
const VISITOR_UID := "__visitor__"   # 访客鱼保留位（不在 pond.individuals，不参与 live 清理）
const VISITOR_HIT_RADIUS := 60.0     # 点击判定半径（比鱼身宽两三倍，防"点不到鱼"）

var pond: Pond
var water_clearance: Callable
var water_test: Callable
var flow: PondFlow
var surface_feedback: WaterSurface
## 昼夜作息时段探针（docs/38）：main 注入 `func() -> bool: return PondPresentation.is_night(presentation.current_hour())`。
## 作息与光照共用同一 hour 源（pond_presentation.current_hour），禁第二份实现。
var night_probe: Callable
var _wake_timer := 0.0
var _wake_index := 0
var bounds := Rect2(0, 0, 100, 100)
var _views := {}                  # uid -> KoiView
var _foods: Array = []            # [{p: Vector2, age: float}]
var _schools := KoiSchools.new()
var _mouse := Vector2.ZERO
var _mouse_timer := 0.0
var _built := false
var _us_proc := 0            # perf.gd：_process 累计微秒
var _us_draw := 0            # perf.gd：_draw 累计微秒
var _draw_cnt := 0
var _genotypes: Dictionary = {}
var _rendered_revisions: Dictionary = {}
var _skin_task := -1
var _skin_job: KoiSkin.BakeJob
var _skin_view: KoiView
var _skin_uid := ""
var _skin_revision := 0
var _visitor_snapshot: Dictionary = {}


## Expand positions and leader paths, preserving fish length, speed and identities.
func resize_bounds(extent: Vector2) -> void:
	var ratio := extent/bounds.size
	bounds.size=extent
	for fish in _views.values():
		fish.pos*=ratio
		fish._layout_segments()
	for food in _foods: food.p*=ratio
	_schools.resize(extent)
	queue_redraw()

func sync(p_pond: Pond) -> void:
	if pond != p_pond:
		for v in _views.values():
			if is_instance_valid(v.mesh):
				v.mesh.queue_free()
		_views.clear()
		_genotypes.clear()
		_rendered_revisions.clear()
		_foods.clear()
		_schools = KoiSchools.new()
		_built = false
		queue_redraw()
	pond = p_pond
	if pond == null:
		return
	if not _built:
		_built = true
		_schools.build(bounds.size)
	var live := {}
	for ind in pond.individuals:
		live[ind.uid] = true
		if not _views.has(ind.uid):
			var v := KoiView.new()
			v.setup(hash(ind.uid), bounds.size)
			v.configure_species(ind.species_id)
			v.pos = Vector2(
				randf_range(0.15, 0.85) * bounds.size.x,
				randf_range(0.1, 0.9) * bounds.size.y)
			if water_test.is_valid():
				for attempt in 32:
					if water_test.call(v.pos): break
					v.pos = Vector2(randf_range(0.2,0.8),randf_range(0.2,0.8)) * bounds.size
			_apply_depth(v, ind)
			v.set_phenotype(Phenotype.express_map(ind.genotype))
			v.apply_growth(ind.growth)
			# 群体分配：40% 独游，其余挂领头队列
			if not SpeciesCodex.get_def(v.species_id).get("traits", []).has("schooling") or (v.species_id != "tetra" and randf() < KoiSchools.SOLO_RATIO):
				v.school_id = -1
			else:
				v.school_id = _schools.next_school()
			v._layout_segments()
			v.ensure_water_pose(v.habitat_test(water_test,bounds.size), bounds.size)
			_views[ind.uid] = v
			_genotypes[ind.uid] = ind.genotype.duplicate(true)
		elif ind.genotype != _genotypes[ind.uid]:
			_views[ind.uid].set_phenotype(Phenotype.express_map(ind.genotype))
			_genotypes[ind.uid] = ind.genotype.duplicate(true)
	# 访客鱼（05 §5.5）：必须在 live 清理循环之前处理，并把保留位标记进 live，
	# 否则每帧被当死鱼删除重建，烘皮永远完不成（visuals_ready 永假）。
	var visit: Dictionary = pond.pending_visit
	var snap: Variant = visit.get("individual")
	if visit.is_empty() or typeof(snap) != TYPE_DICTIONARY:
		_drop_visitor()
	else:
		live[VISITOR_UID] = true
		_ensure_visitor(snap as Dictionary)
	for uid in _views.keys():
		if not live.has(uid):
			if is_instance_valid(_views[uid].mesh):
				_views[uid].mesh.queue_free()
			_views.erase(uid)
			_genotypes.erase(uid)
			_rendered_revisions.erase(uid)
	# 成长推进同步（大小随时间变化）
	for ind in pond.individuals:
		if _views.has(ind.uid):
			_views[ind.uid].apply_growth(ind.growth)


# ------------------------------------------------------------ 访客鱼（05 §5.5）

## 从到访快照造临时个体渲染；快照生成时基因已定死，与挽流入塘的鱼一致。
func _ensure_visitor(snap: Dictionary) -> void:
	if _views.has(VISITOR_UID):
		if snap == _visitor_snapshot:
			return
		_drop_visitor()
	var ind := Individual.from_dict(snap)
	if not ind.is_valid():
		return
	var v := KoiView.new()
	v.setup(hash(ind.uid), bounds.size)
	v.configure_species(ind.species_id)
	v.pos = Vector2(randf_range(0.15, 0.85) * bounds.size.x,
			randf_range(0.1, 0.9) * bounds.size.y)
	if water_test.is_valid():
		for attempt in 32:
			if water_test.call(v.pos): break
			v.pos = Vector2(randf_range(0.2, 0.8), randf_range(0.2, 0.8)) * bounds.size
	_apply_depth(v, ind)
	v.set_phenotype(Phenotype.express_map(ind.genotype))
	v.apply_growth(ind.growth)
	v.school_id = -1   # 访客独游，不入领头队列
	v._layout_segments()
	v.ensure_water_pose(v.habitat_test(water_test,bounds.size), bounds.size)
	_visitor_snapshot = snap.duplicate(true)
	_views[VISITOR_UID] = v
	_genotypes[VISITOR_UID] = ind.genotype.duplicate(true)


func _drop_visitor() -> void:
	_visitor_snapshot.clear()
	if _views.has(VISITOR_UID):
		var v: KoiView = _views[VISITOR_UID]
		if is_instance_valid(v.mesh):
			v.mesh.queue_free()
		_views.erase(VISITOR_UID)
		_genotypes.erase(VISITOR_UID)
		_rendered_revisions.erase(VISITOR_UID)


## 点击命中测试：光圈半径内即命中（点击移动目标，判定必须比鱼身宽松）。
func visitor_hit(local: Vector2) -> bool:
	if pond == null or pond.pending_visit.is_empty() or not _views.has(VISITOR_UID):
		return false
	return (_views[VISITOR_UID].pos - local).length() <= VISITOR_HIT_RADIUS


func _apply_depth(v: KoiView, ind: Individual) -> void:
	var sp := SpeciesCodex.get_def(ind.species_id)
	var base: float = LAYER_DEPTH.get(str(sp.get("layer", "mid")), LAYER_DEPTH["mid"])
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("koi-depth:" + ind.uid)
	v.depth = clampf(base + rng.randf_range(-0.12, 0.12), 0.05, 0.98)
	v.home_depth = v.depth   # 常态深度留档：休眠贴底后回归（docs/38）


## One background bake at a time. Only completed images are uploaded on the
## main thread. Removed fish / replaced ponds cannot receive stale results.
func _advance_skin_queue() -> void:
	if _skin_task >= 0:
		if not WorkerThreadPool.is_task_completed(_skin_task):
			return
		WorkerThreadPool.wait_for_task_completion(_skin_task)
		_skin_task = -1
		if _views.get(_skin_uid) == _skin_view and _skin_view.appearance_revision == _skin_revision:
			if _skin_job.image != null:
				if not is_instance_valid(_skin_view.mesh):
					_skin_view.mesh = KoiMesh.new()
					add_child(_skin_view.mesh)
					_skin_view.mesh.z_index = PondLayers.fish_z(_skin_view.depth)
				_skin_view.mesh.rebuild(_skin_view, ImageTexture.create_from_image(_skin_job.image))
			# Do not endlessly retry a failed SVG on every frame. The error was logged.
			_rendered_revisions[_skin_uid] = _skin_revision
		_skin_job = null
		_skin_view = null
		_skin_uid = ""
	for uid in _views:
		var v: KoiView = _views[uid]
		if int(_rendered_revisions.get(uid, 0)) == v.appearance_revision:
			continue
		if v.morphology != "fish":
			if not is_instance_valid(v.mesh):
				v.mesh = ShellMesh.new()
				add_child(v.mesh)
				v.mesh.z_index = PondLayers.BOTTOM_LIFE + 1
			v.mesh.rebuild(v)
			_rendered_revisions[uid] = v.appearance_revision
			continue
		_skin_uid = uid
		_skin_view = v
		_skin_revision = v.appearance_revision
		_skin_job = KoiSkin.BakeJob.new()
		_skin_job.description = KoiSkin.snapshot(v)
		_skin_task = WorkerThreadPool.add_task(_skin_job.run, false, "Bake koi skin")
		break


func visuals_ready() -> bool:
	if _skin_task >= 0:
		return false
	for uid in _views:
		var v: KoiView = _views[uid]
		if not is_instance_valid(v.mesh) or int(_rendered_revisions.get(uid, 0)) != v.appearance_revision:
			return false
	return true


func _exit_tree() -> void:
	# The job owns only a copied description and its own Image. Join before
	# releasing it; no worker ever touches a node or uploads a texture.
	if _skin_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_skin_task)
		_skin_task = -1
	_skin_job = null
	_skin_view = null


func feed_at(local_point: Vector2, visual_limit: int = 0) -> void:
	for i in FOOD_PER_SCOOP:
		var point := local_point + Vector2(randf_range(-34, 34), randf_range(-26, 26))
		if water_test.is_valid() and not water_test.call(point):
			if not water_test.call(local_point): continue
			point = local_point
		while visual_limit>0 and _foods.size()>=visual_limit: _foods.pop_front()
		_foods.append({
			"p": point,
			"age": 0.0,
		})


## 逗鱼：纯 view 反应（05 §6.6 白名单行为，零 sim 状态）。
func startle_at(local_point: Vector2) -> void:
	_mouse = local_point
	_mouse_timer = 1.4


## 逗鱼反馈分级（docs/38）：点击点半径 90px 内最近的一条鱼是否休眠。
## 无鱼在附近 = 活跃反馈（默认涟漪与文案）。
func startle_target_dormant(local_point: Vector2) -> bool:
	var best_d := 90.0 * 90.0
	var dormant := false
	for v in _views.values():
		var d: float = v.pos.distance_squared_to(local_point)
		if d < best_d:
			best_d = d
			dormant = v.dormant
	return dormant


func _process(delta: float) -> void:
	if pond == null:
		_advance_skin_queue()
		return
	var _t := Time.get_ticks_usec()
	sync(pond)
	_advance_skin_queue()
	_schools.open_water = not PondLandscape.shore_enabled
	_schools.wrap_edges = _schools.open_water and PondLandscape.expanded
	_schools.wrap_padding = 256.0
	for fish in _views.values():
		if fish.morphology == "fish": _schools.wrap_padding = maxf(_schools.wrap_padding,fish.wrap_margin())
	_schools.update(delta)
	if _mouse_timer > 0.0:
		_mouse_timer -= delta
	# 食物老化
	var alive: Array = []
	for f in _foods:
		f.age += delta
		if f.age < FOOD_LIFE:
			alive.append(f)
	_foods = alive
	# 行为推进
	var kois := _views.values()
	# 昼夜作息（docs/38）：hour 源与光照共用（presentation.current_hour），休眠深度/体色渐变在此。
	var night := night_probe.is_valid() and bool(night_probe.call())
	var ctx := {
		"vp": bounds.size,
		"dt": delta,
		"schools": _schools,
		"foods": _foods,
		"mouse": _mouse,
		"mouse_active": _mouse_timer > 0.0,
		"kois": kois,
		"night": night,
		"terrain_navigation": true,
		"water_test": water_test,
		"water_clearance": water_clearance,
		"water_clearance_conservative": true,
		"water_revision": [PondLandscape._selected, PondLandscape.instance_seed, PondLandscape.instance_version, PondLandscape.expanded, PondLandscape.shore_enabled, bounds.size],
		"flow": flow,
	}
	var open_ctx := ctx.duplicate()
	open_ctx["wrap_edges"] = _schools.wrap_edges
	open_ctx["wrap_padding"] = _schools.wrap_padding
	if _schools.wrap_edges:
		open_ctx["water_test"] = Callable()
		open_ctx["water_clearance"] = Callable()
	for v in kois:
		v.update(open_ctx if v.morphology == "fish" else ctx)
		# 休眠贴底偏好（仅鱼形；底栖不做位移）：深度缓移 + 渲染层与体色同步（docs/38）。
		if v.morphology == "fish" and v.home_depth >= 0.0:
			var target_depth: float = KoiView.DORMANT_DEPTH_TARGET if v.dormant else v.home_depth
			if not is_equal_approx(v.depth, target_depth):
				v.depth = lerpf(v.depth, target_depth, minf(1.0, delta * 0.4))
				if is_instance_valid(v.mesh):
					v.mesh.z_index = PondLayers.fish_z(v.depth)
		if is_instance_valid(v.mesh):
			var tint := KoiView.DORMANT_TINT if v.dormant else Color.WHITE
			v.mesh.modulate = v.mesh.modulate.lerp(tint, minf(1.0, delta * 2.0))
		if is_instance_valid(v.mesh):
			v.mesh.update_pose(v)
	_wake_timer += delta
	if surface_feedback != null and _wake_timer > 0.8 and not kois.is_empty():
		_wake_timer = 0.0
		var candidate: KoiView = kois[_wake_index % kois.size()]
		_wake_index += 1
		if candidate.depth > 0.62:
			surface_feedback.emit_impact(candidate.pos-Vector2.from_angle(candidate.heading)*18.0,0.20,0)
	queue_redraw()
	_us_proc += Time.get_ticks_usec() - _t


func _draw() -> void:
	var _t := Time.get_ticks_usec()
	# 视觉食物颗粒
	for f in _foods:
		var t: float = clampf(f.age / 2.0, 0.0, 1.0)   # 前 2 秒缓沉
		var col := Color(0.82, 0.68, 0.4, clampf(FOOD_LIFE - float(f.age), 0.0, 1.0) * 0.9)
		draw_circle(f.p + Vector2(0, 6.0 * t), 3.2 - 1.2 * t, col)
	# 访客鱼金色呼吸光圈：常态缓脉动；停留期剩 ≤2h 变急促闪烁（快走了）
	if pond != null and not pond.pending_visit.is_empty() and _views.has(VISITOR_UID):
		var v: KoiView = _views[VISITOR_UID]
		var now := Time.get_ticks_msec() / 1000.0
		var urgent := float(pond.pending_visit.get("expires_hours", 24.0)) <= 2.0
		var speed := 7.0 if urgent else 1.6
		var pulse := 0.5 + 0.5 * sin(now * TAU * speed * 0.25)
		var radius := 44.0 + 5.0 * sin(now * 1.8)
		draw_arc(v.pos, radius, 0.0, TAU, 48, Color(1.0, 0.82, 0.3, 0.28 + 0.5 * pulse), 3.0, true)
		draw_arc(v.pos, radius + 9.0, 0.0, TAU, 48, Color(1.0, 0.82, 0.3, 0.14 * pulse), 2.0, true)
	_us_draw += Time.get_ticks_usec() - _t
	_draw_cnt += 1
