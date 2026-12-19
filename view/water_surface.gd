## 固定容量事件入口；鱼、落叶、雨点注入同一GPU水波场，不参与 sim。
class_name WaterSurface
extends ColorRect
const SLOT_COUNT := 4
const LIFE := 2.5
const RAIN_SLOTS := 16
var _rain_events := PackedVector4Array()
var _rain_next := 0
var water_test: Callable
var _events := PackedVector4Array()
var _next := 0
var _priorities := PackedInt32Array()
var surface_material: ShaderMaterial
var reflection_strength := 0.14
static var _normal_noise: NoiseTexture2D
var wave: PondWaveField

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = PondLayers.SURFACE
	surface_material = ShaderMaterial.new()
	surface_material.shader = preload("res://view/water_surface.gdshader")
	if _normal_noise == null:
		_normal_noise = NoiseTexture2D.new()
		_normal_noise.width = 256
		_normal_noise.height = 256
		_normal_noise.seamless = true
		var noise := FastNoiseLite.new()
		noise.seed = 240930
		noise.frequency = 0.016
		noise.fractal_octaves = 2
		_normal_noise.noise = noise
	surface_material.set_shader_parameter("normal_noise",_normal_noise)
	material = surface_material
	_events.resize(SLOT_COUNT)
	_rain_events.resize(RAIN_SLOTS)
	for i in RAIN_SLOTS: _rain_events[i]=Vector4(0,0,-1,0)
	_priorities.resize(SLOT_COUNT)
	for i in SLOT_COUNT: _events[i] = Vector4(0, 0, -1, 0)
	_push()
	wave=PondWaveField.new()
	wave.name="SharedWaveField"
	add_child(wave)
	wave.setup(size,water_test,surface_material)
	set_reflection(reflection_strength)
	set_process(false)

func set_reflection(strength: float) -> void:
	reflection_strength = clampf(strength,0.0,0.3)
	surface_material.set_shader_parameter("reflection_strength",reflection_strength)
	visible = reflection_strength > 0.0 or active_count() > 0 or rain_count()>0 or (wave != null and wave.is_active())

## local 是水域设计坐标，strength 表示落水力度；拒绝岸上事件。
func emit_impact(local: Vector2, strength: float = 1.0, priority: int = 1, radius_px: float = 0.0) -> bool:
	if not local.is_finite() or not is_finite(strength) or strength <= 0.0: return false
	if not is_finite(radius_px) or radius_px < 0.0: return false
	if not Rect2(Vector2.ZERO, size).has_point(local): return false
	if water_test.is_valid() and not water_test.call(local): return false
	# 雨点优先使用空闲/较旧的雨槽，不能顶掉点击或落叶的反馈。
	var chosen := -1
	var oldest := -1.0
	for i in SLOT_COUNT:
		if _events[i].z < 0.0:
			chosen = i
			break
		if _priorities[i] <= priority and _events[i].z > oldest:
			chosen = i
			oldest = _events[i].z
	if chosen < 0: return false
	_next = chosen
	_events[_next] = Vector4(local.x, local.y, 0.0, clampf(strength, 0.05, 1.0))
	_priorities[_next] = priority
	_next = (_next + 1) % SLOT_COUNT
	_push()
	wave.inject(local,clampf(strength,0.05,1.0),priority,radius_px)
	show()
	set_process(true)
	return true

func active_count() -> int:
	var count := 0
	for event in _events:
		if event.z >= 0.0: count += 1
	return count

static func rain_lifetime(drop_size: float) -> float:
	return lerpf(.75,1.65,clampf((drop_size-.4)/.9,0,1))

func emit_rain(local: Vector2, drop_size: float, strength: float, radius_px: float) -> bool:
	if not is_finite(drop_size): return false
	if not emit_impact(local,strength,0,radius_px): return false
	_rain_events[_rain_next]=Vector4(local.x,local.y,0,clampf(drop_size,.4,1.3))
	_rain_next=(_rain_next+1)%RAIN_SLOTS
	_push()
	return true

func rain_count() -> int:
	var count := 0
	for event in _rain_events:
		if event.z>=0: count+=1
	return count

func _push() -> void:
	surface_material.set_shader_parameter("water_size", size)
	surface_material.set_shader_parameter("rain_events",_rain_events)

func _process(delta: float) -> void:
	for i in RAIN_SLOTS:
		if _rain_events[i].z<0: continue
		_rain_events[i].z+=delta
		if _rain_events[i].z>rain_lifetime(_rain_events[i].w): _rain_events[i].z=-1
	for i in SLOT_COUNT:
		if _events[i].z < 0.0: continue
		_events[i].z += delta
		if _events[i].z > LIFE: _events[i].z = -1.0
	_push()
	if active_count() == 0 and rain_count()==0:
		visible = reflection_strength > 0.0 or wave.is_active()
		set_process(false)
