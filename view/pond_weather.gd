## 落叶/雨线固定池，三个共用绘制节点；视觉过程不写入玩家资产。
class_name PondWeather
extends Node
class PhaseLayer extends Node2D:
	var weather: PondWeather
	var phase := 0
	func _draw() -> void:
		weather.draw_phase(self, phase)

var surface: WaterSurface
var flow: PondFlow
var bounds := Vector2(1280, 624)
var leaves: Array = []
var drops: Array = []
var mode := "clear"
var density_scale := 1.0
var _config: Dictionary
var _modes: Dictionary = {}
var _layers: Array = []
var _rng := RandomNumberGenerator.new()
var _leaf_clock := 0.0
var _rain_clock := 0.0
var _impact_clock := 0.0
var _leaf_outline := PackedVector2Array([Vector2(-11,0),Vector2(-8,-3),Vector2(-4,-5),Vector2(0,-5.5),Vector2(5,-4),Vector2(9,-2),Vector2(12,0),Vector2(8,3.5),Vector2(3,5),Vector2(-2,5),Vector2(-7,3)])

func setup(p_surface: WaterSurface, air: Node2D, floating: Node2D, bottom: Node2D) -> void:
	surface = p_surface
	bounds = surface.size
	_config = SimJson.read_object("res://data/weather.json")
	for entry in _config.get("modes", []): _modes[str(entry.id)] = entry
	_rng.randomize()
	for _i in int(_config.get("leaf_capacity", 12)): leaves.append({"phase": -1})
	for _i in int(_config.get("rain_capacity", 64)): drops.append({"active": false})
	for phase in range(3):
		var layer := PhaseLayer.new()
		layer.weather = self
		layer.phase = phase
		[air, floating, bottom][phase].add_child(layer)
		_layers.append(layer)
	spawn_leaf()

func modes() -> Dictionary: return _modes

func set_mode(id: String) -> String:
	mode = id if _modes.has(id) else "clear"
	if surface != null:
		surface.surface_material.set_shader_parameter("sunlight", {"clear":1.0,"drizzle":0.65,"rain":0.28}.get(mode,1.0))
	_rain_clock = 0.0
	_impact_clock = 0.0
	for drop in drops: drop.active = false
	_redraw()
	return mode

func _water(point: Vector2) -> bool:
	return Rect2(Vector2.ZERO, bounds).has_point(point) and (not surface.water_test.is_valid() or surface.water_test.call(point))

func _target() -> Vector2:
	for _i in range(24):
		var point := Vector2(_rng.randf_range(150, bounds.x-150), _rng.randf_range(150, bounds.y-40))
		if _water(point): return point
	return Vector2(-1, -1)

func spawn_leaf() -> bool:
	var free: Dictionary = {}
	for leaf in leaves:
		if int(leaf.phase) < 0:
			free = leaf
			break
	if free.is_empty(): return false
	var point := Vector2(-1, -1)
	var start := Vector2.ZERO
	var sources: Array = _config.get("leaf_sources", [])
	if not sources.is_empty():
		var source: Dictionary = sources[_rng.randi_range(0,sources.size()-1)]
		start = Vector2(float(source.origin[0]),float(source.origin[1]))
		for _i in range(24):
			var candidate := Vector2(_rng.randf_range(float(source.target_min[0]),float(source.target_max[0])),_rng.randf_range(float(source.target_min[1]),float(source.target_max[1])))
			if _water(candidate):
				point = candidate
				break
	else:
		point = _target()
		start = point - Vector2(30,100)
	if point.x < 0: return false
	free.merge({"phase": 0, "age": 0.0, "pos": point, "target": point, "start": start, "fall": _rng.randf_range(4.0, 7.0), "float": _rng.randf_range(25.0, 45.0), "rotation": _rng.randf_range(-PI, PI), "scale": _rng.randf_range(0.8, 1.15), "seed": _rng.randf_range(0, TAU), "direction": _rng.randf_range(-1.0, 1.0), "color": [Color("958753"), Color("ad8a50"), Color("75855c")][_rng.randi_range(0, 2)]}, true)
	return true

func _spawn_drop() -> void:
	for drop in drops:
		if drop.active: continue
		var target := _target()
		if target.x < 0: return
		# Small drops are common; occasional heavy drops produce larger ring trains.
		var size_factor := lerpf(.45,1.3,pow(_rng.randf(),1.6)) if mode=="rain" else _rng.randf_range(0.45,0.85)
		drop.merge({"active": true, "target": target, "age": 0.0, "duration": _rng.randf_range(0.25, 0.45), "height": _rng.randf_range(50.0, 90.0), "size":size_factor}, true)
		return

## 同一个大小参数控制雨线与落水扰动；叶片面积大但落水速度低。
func rain_impact(size_factor: float) -> Vector2:
	var s := clampf(size_factor,0.4,1.3)
	return Vector2(0.10+0.16*s*s,3.5+2.5*s)

func leaf_impact(size_factor: float) -> Vector2:
	var s := clampf(size_factor,0.6,1.4)
	return Vector2(0.28*s*s,12.0*s)

func _process(delta: float) -> void:
	if surface == null: return
	# 视觉不补算离线粒子；恢复窗口时不瞬间堆积雨点/落叶。
	var dt := minf(delta, 0.1)
	_leaf_clock += dt
	if _leaf_clock >= float(_config.get("leaf_interval_seconds", 12.0)):
		_leaf_clock = 0.0
		spawn_leaf()
	for leaf in leaves:
		if int(leaf.phase) < 0: continue
		leaf.age = float(leaf.age) + dt
		if int(leaf.phase) == 0 and flow != null:
			var target: Vector2 = leaf.target+flow.wind*dt*0.18
			if _water(target):
				leaf.target = target
				leaf.pos = target
		if int(leaf.phase) == 0 and float(leaf.age) >= float(leaf.fall):
			leaf.phase = 1
			leaf.age = 0.0
			var impact := leaf_impact(float(leaf.scale))
			surface.emit_impact(leaf.pos,impact.x,1,impact.y)
		elif int(leaf.phase) == 1:
			var velocity := flow.current_at(leaf.pos) if flow != null else Vector2.ZERO
			var previous: Vector2 = leaf.get("velocity",Vector2.ZERO)
			leaf.velocity = previous.lerp(velocity,minf(1.0,dt*0.9))
			var next: Vector2 = leaf.pos + (leaf.velocity as Vector2)*dt
			if _water(next): leaf.pos = next
			else: leaf.velocity = Vector2.ZERO
			if velocity.length_squared() > 0.01: leaf.rotation = lerp_angle(float(leaf.rotation),velocity.angle(),dt*0.08)
			if float(leaf.age) >= float(leaf.float):
				leaf.phase = 2
				leaf.age = 0.0
		elif int(leaf.phase) == 2 and float(leaf.age) >= 12.0:
			leaf.phase = -1
	var settings: Dictionary = _modes.get(mode, {})
	var rain_rate := float(settings.get("rain_per_second", 0.0))*density_scale
	var impact_rate := float(settings.get("impact_per_second", 0.0))*density_scale
	_rain_clock += dt * rain_rate
	_impact_clock = minf(1.0, _impact_clock + dt * impact_rate)
	while _rain_clock >= 1.0:
		_spawn_drop()
		_rain_clock -= 1.0
	for drop in drops:
		if not drop.active: continue
		drop.age = float(drop.age) + dt
		if float(drop.age) >= float(drop.duration):
			drop.active = false
			if _impact_clock >= 1.0:
				var impact := rain_impact(float(drop.size))
				surface.emit_rain(drop.target,float(drop.size),impact.x,impact.y)
				_impact_clock = 0.0
	_redraw()

func _redraw() -> void:
	for layer in _layers: layer.queue_redraw()

func draw_phase(canvas: Node2D, phase: int) -> void:
	if phase == 0:
		for drop in drops:
			if not drop.active: continue
			var t := clampf(float(drop.age)/float(drop.duration), 0.0, 1.0)
			var lean := flow.wind.x*0.8 if flow != null else 8.0
			var axis := Vector2(lean,float(drop.height))
			var point: Vector2 = drop.target-axis*(1.0-t)
			var size_factor := float(drop.size)
			canvas.draw_line(point-axis.normalized()*(6.0+7.0*size_factor), point, Color(0.72,0.83,0.83,0.13+0.12*size_factor),0.6+0.55*size_factor,true)
	for leaf in leaves:
		if int(leaf.phase) < 0: continue
		if phase == 1 and int(leaf.phase) == 0:
			var t := clampf(float(leaf.age)/float(leaf.fall), 0.0, 1.0)
			canvas.draw_circle(leaf.target, 5.0+3.0*(1.0-t), Color(0.04,0.10,0.09,0.10*t))
		if int(leaf.phase) != phase: continue
		var point: Vector2 = leaf.pos
		var rotation := float(leaf.rotation)
		var scale := Vector2.ONE * float(leaf.scale)
		var color: Color = leaf.color
		if phase == 0:
			var t := clampf(float(leaf.age)/float(leaf.fall), 0.0, 1.0)
			point = (leaf.start as Vector2).lerp(leaf.target,t) + Vector2(sin(t*TAU+float(leaf.seed))*18.0,-15.0)*sin(t*PI)
			rotation += sin(t*TAU)*0.6
			scale.y *= 0.5+0.5*absf(cos(t*TAU))
		elif phase == 1:
			color = color.darkened(0.08)
		else:
			var sink := clampf(float(leaf.age)/12.0, 0.0, 1.0)
			color = color.lerp(Color("36524a"),0.4)
			color.a = (1.0-sink)*0.55
			point.y += sink*8.0
			scale *= 0.95
		canvas.draw_set_transform(point, rotation, scale)
		canvas.draw_colored_polygon(_leaf_outline, color)
		canvas.draw_line(Vector2(-12,0),Vector2(8,0),Color(0.24,0.26,0.15,color.a*0.65),0.8,true)
		canvas.draw_set_transform(Vector2.ZERO)
