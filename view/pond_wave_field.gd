## GPU高度场，30Hz固定步；每次只更新一个目标，无运行时读回。
class_name PondWaveField
extends Node
const COLS := 256
const STEP := 1.0/30.0
const TAIL := 8.0
var grid := Vector2i(256,125)
var views: Array[SubViewport] = []
var materials: Array[ShaderMaterial] = []
var coast_texture: ImageTexture
var _seed: ImageTexture
var _pending: Array[Vector4] = []
var _priorities: Array[int] = []
var _target := 0
var _acc := 0.0
var _remaining := 0.0
var steps := 0
var water_size := Vector2(1280,624)
var surface_material: ShaderMaterial
var transport_velocity := Vector2.ZERO
var step_seconds := STEP
var _water_test: Callable

func setup(size: Vector2, test: Callable, output: ShaderMaterial, cols: int = COLS, hz: int = 30) -> void:
	water_size=size
	_water_test=test
	surface_material=output
	step_seconds=1.0/hz
	grid=Vector2i(cols,maxi(16,roundi(cols*size.y/size.x)))
	var image := Image.create(grid.x,grid.y,false,Image.FORMAT_RGBA8)
	image.fill(Color(128.0/255.0,0.0,128.0/255.0,0.0))
	_seed=ImageTexture.create_from_image(image)
	var distances := PackedFloat32Array()
	distances.resize(grid.x*grid.y)
	for y in grid.y:
		for x in grid.x:
			var inside: bool = x>0 and y>0 and x<grid.x-1 and y<grid.y-1 and (not test.is_valid() or test.call((Vector2(x,y)+Vector2.ONE*0.5)/Vector2(grid)*size))
			distances[y*grid.x+x]=1000.0 if inside else 0.0
	# 两遍距离近似：同一岸线命中规则，无额外地图资产。
	for y in range(1,grid.y):
		for x in range(1,grid.x):
			var idx := y*grid.x+x
			distances[idx]=minf(distances[idx],minf(distances[idx-1],distances[idx-grid.x])+1.0)
	for y in range(grid.y-2,-1,-1):
		for x in range(grid.x-2,-1,-1):
			var idx := y*grid.x+x
			distances[idx]=minf(distances[idx],minf(distances[idx+1],distances[idx+grid.x])+1.0)
	# Blue stores inland distance; red/green keep their water/wave contract.
	var inland := PackedFloat32Array()
	inland.resize(grid.x * grid.y)
	for i in inland.size(): inland[i] = 0.0 if distances[i] > 0.0 else 1000.0
	for y in range(1, grid.y):
		for x in range(1, grid.x):
			var idx := y * grid.x + x
			inland[idx] = minf(inland[idx], minf(inland[idx-1], inland[idx-grid.x]) + 1.0)
	for y in range(grid.y-2, -1, -1):
		for x in range(grid.x-2, -1, -1):
			var idx := y * grid.x + x
			inland[idx] = minf(inland[idx], minf(inland[idx+1], inland[idx+grid.x]) + 1.0)
	for y in grid.y:
		for x in grid.x:
			var d := distances[y*grid.x+x]
			image.set_pixel(x,y,Color(1.0 if d>0 else 0.0,clampf(d*(size.x/cols)/25.0,0,1),clampf(inland[y*grid.x+x]*(size.x/cols)/25.0,0,1),1))
	coast_texture=ImageTexture.create_from_image(image)
	for i in 2:
		var viewport := SubViewport.new()
		viewport.name="WaveBuffer%d" % i
		viewport.size=grid
		viewport.disable_3d=true
		viewport.transparent_bg=true
		viewport.render_target_update_mode=SubViewport.UPDATE_DISABLED
		viewport.render_target_clear_mode=SubViewport.CLEAR_MODE_NEVER
		add_child(viewport)
		var rect := ColorRect.new()
		rect.size=Vector2(grid)
		var mat := ShaderMaterial.new()
		mat.shader=preload("res://view/wave_step.gdshader")
		mat.set_shader_parameter("history",_seed)
		mat.set_shader_parameter("coast",coast_texture)
		mat.set_shader_parameter("texel",Vector2.ONE/Vector2(grid))
		mat.set_shader_parameter("wave_c2",pow(90.0*step_seconds/(size.x/cols),2))
		mat.set_shader_parameter("step_ratio",step_seconds/STEP)
		mat.set_shader_parameter("impulses",_empty_impulses())
		rect.material=mat
		viewport.add_child(rect)
		views.append(viewport)
		materials.append(mat)
	surface_material.set_shader_parameter("wave_map",_seed)
	surface_material.set_shader_parameter("wave_texel",Vector2.ONE/Vector2(grid))
	surface_material.set_shader_parameter("coast",coast_texture)
	set_process(false)

func configure(cols: int, hz: int, refresh_coast: bool = false) -> void:
	if not refresh_coast and grid.x==cols and is_equal_approx(step_seconds,1.0/hz): return
	for viewport in views:
		remove_child(viewport)
		viewport.queue_free()
	views.clear()
	materials.clear()
	_pending.clear()
	_priorities.clear()
	_target=0
	_acc=0.0
	_remaining=0.0
	steps=0
	setup(water_size,_water_test,surface_material,cols,hz)

func _empty_impulses() -> PackedVector4Array:
	var values := PackedVector4Array()
	values.resize(8)
	return values

func inject(point: Vector2, strength: float, priority: int, radius_px: float = 0.0) -> void:
	var slot := _pending.size()
	if slot>=8:
		slot=-1
		for i in _priorities.size():
			if _priorities[i]<=priority: slot=i; break
		if slot<0: return
	var physical_radius := radius_px if radius_px>0.0 else (1.15+sqrt(strength)*0.65)*5.0
	var radius := clampf(physical_radius/(water_size.x/grid.x),0.8,4.0)
	var impact := Vector4(point.x/water_size.x,point.y/water_size.y,strength*0.75,radius)
	if slot==_pending.size():
		_pending.append(impact)
		_priorities.append(priority)
	else:
		_pending[slot]=impact
		_priorities[slot]=priority
	_remaining=TAIL
	set_process(true)

func _process(delta: float) -> void:
	if _remaining<=0.0: return
	_acc=minf(_acc+delta,step_seconds*2.0)
	if _acc<step_seconds-0.000001: return
	_acc-=step_seconds
	_remaining-=step_seconds
	var mat := materials[_target]
	mat.set_shader_parameter("history",_seed if steps==0 else views[1-_target].get_texture())
	mat.set_shader_parameter("reset",false)
	mat.set_shader_parameter("transport_uv",transport_velocity*step_seconds/water_size)
	var impulses := _empty_impulses()
	for i in _pending.size(): impulses[i]=_pending[i]
	mat.set_shader_parameter("impulses",impulses)
	_pending.clear()
	_priorities.clear()
	views[_target].render_target_update_mode=SubViewport.UPDATE_ONCE
	surface_material.set_shader_parameter("wave_map",views[_target].get_texture())
	_target=1-_target
	steps+=1
	if _remaining<=0.0:
		# 有限尾部后归零，避免8位目标量化残留长驻。
		surface_material.set_shader_parameter("wave_map",_seed)
		steps=0
		_acc=0.0
		set_process(false)
		if get_parent() is WaterSurface:
			(get_parent() as WaterSurface).set_reflection((get_parent() as WaterSurface).reflection_strength)

func is_active() -> bool: return _remaining>0.0
