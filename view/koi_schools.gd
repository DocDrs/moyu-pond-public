class_name KoiSchools
extends RefCounted

## 原文件出处记录（非以下候选实现的说明，原文保留）：
## 领头鱼群系统（移植自「摸鱼 (Touch Fish)」MIT 协议 schools.js）：
## 3 个领头巡游者，各自绕 home 点漂移、边缘回避，身后留下弧长参数化轨迹；
## 跟随鱼按 schoolFrac 挂在轨迹队列的不同位置，形成弯曲队形。

## Original analytic formation: equal arc distance around smooth courses.
## No leader simulation, steering queue, or wall-clock position sampling.
const SOLO_RATIO := .28
const LANE_COUNT := 4
const TABLE_STEPS := 240
const SCHOOL_PERCEIVE_K := .81
const SCHOOL_PERCEIVE_MIN := 64.0
const SEP_W := .51
const ALIGN_W := .24
const COH_W := .25
const MAX_STEER := 1.12
const QUEUE_LEN := 156.0

var schools: Array[Dictionary] = []
var _assign_counter := 0
var open_water := false
var wrap_edges := false
var wrap_padding := 256.0
var _vp := Vector2.ZERO
var _path_wrap := false
var _path_padding := 0.0

func build(vp: Vector2) -> void:
	_vp = vp
	_assign_counter=0
	schools.clear()
	_path_wrap=wrap_edges and open_water
	_path_padding=wrap_padding
	for i in LANE_COUNT:
		var lane := {"id":i,"arc":0.0,"distance":0.0,"cur_speed":0.0,"heading":0.0}
		_build_track(lane)
		lane.distance=float(lane.total)*(.11+.187*i)
		schools.append(lane)
		_refresh_heading(lane)

func resize(vp: Vector2) -> void:
	if vp.is_equal_approx(_vp): return
	_vp=vp
	_rebuild()

func next_school() -> int:
	var index := _assign_counter % LANE_COUNT
	_assign_counter += 1
	return index

func update(dt: float) -> void:
	var track_wrap := open_water and wrap_edges
	if track_wrap!=_path_wrap or (track_wrap and not is_equal_approx(_path_padding,wrap_padding)):
		_path_wrap=track_wrap
		_path_padding=wrap_padding
		_rebuild()
	for lane in schools:
		var advance := maxf(0.,dt)*float(lane.cur_speed)
		lane.distance=fposmod(float(lane.distance)+advance,float(lane.total))
		lane.arc=float(lane.arc)+advance
		_refresh_heading(lane)

func _rebuild() -> void:
	for lane in schools:
		var f := float(lane.distance)/maxf(.001,float(lane.total))
		_build_track(lane)
		lane.distance=f*float(lane.total)
		_refresh_heading(lane)

func _build_track(lane: Dictionary) -> void:
	var metric := PackedFloat32Array([0.])
	var points := PackedVector2Array([_route(int(lane.id),0.)])
	var length := 0.0
	for i in range(1,TABLE_STEPS+1):
		var p := _route(int(lane.id),float(i)/TABLE_STEPS)
		length += (p-points[-1]).length()
		points.append(p)
		metric.append(length)
	lane.points=points
	lane.metric=metric
	lane.total=maxf(1.,length)
	lane.cur_speed=44.+7.25*int(lane.id)

func _route(index: int, t: float) -> Vector2:
	var a := TAU*t
	var lane := float(index)
	if _path_wrap:
		var direction := 1.0 if index%2==0 else -1.0
		var progress := t if direction>0 else 1.0-t
		var x := lerpf(-_path_padding,_vp.x+_path_padding,progress)
		var y := _vp.y*(.28+.14*lane+.085*sin(a+lane*.57)+.025*sin(2.*a-.8))
		return Vector2(x,y)
	# Offset ovals have central clearance and slightly different directions.
	var w := .18+.026*lane
	var h := .17+.019*lane
	var theta := a*(1. if index%2==0 else -1.)+.4*lane
	var x := .48+.022*lane+w*cos(theta)+.034*sin(theta*2.)
	var y := .47+.018*lane+h*sin(theta)+.031*cos(theta*3.)
	return _vp*Vector2(x,y)

func _refresh_heading(lane: Dictionary) -> void:
	var pose := trail_point(lane,0.)
	lane.heading=(pose.t as Vector2).angle()

## Compatibility name: trail_point samples the mathematical route, not history.
func trail_point(lane: Dictionary, back: float) -> Dictionary:
	var track: PackedVector2Array=lane.points
	var metric: PackedFloat32Array=lane.metric
	var d := fposmod(float(lane.distance)-back,float(lane.total))
	var lo := 0
	var hi := metric.size()-1
	while hi-lo>1:
		var m := (lo+hi)>>1
		if metric[m]<=d: lo=m
		else: hi=m
	var fraction := (d-metric[lo])/maxf(.0001,metric[hi]-metric[lo])
	var p := track[lo].lerp(track[hi],fraction)
	var theta := (float(lo)+fraction)/TABLE_STEPS
	# Differentiate the analytical curve, so tangents stay continuous through
	# the polyline approximation's segment boundaries and at the route seam.
	var tangent := (_route(int(lane.id),theta+.001)-_route(int(lane.id),theta-.001)).normalized()
	return {"p":p,"t":tangent}

static func _wrap(a: float) -> float:
	return wrapf(a,-PI,PI)
