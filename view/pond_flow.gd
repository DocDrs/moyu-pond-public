## 共用视觉风/流场，设计像素/秒，不参与生态结算。
class_name PondFlow
extends Node
var clock := 0.0
var wind := Vector2.ZERO
var surface_offset := Vector2.ZERO
var _direction := Vector2(0.95,0.3)
var _wind_speed := 12.0
var _current_speed := 2.0
var surface: WaterSurface
var bed_material: ShaderMaterial
func configure(preset: Dictionary) -> void:
	var direction: Array = preset.get("wind_direction",[0.95,0.3])
	_direction = Vector2(float(direction[0]),float(direction[1])).normalized()
	_wind_speed = float(preset.get("wind_speed",12.0))
	_current_speed = float(preset.get("current_speed",2.0))
	_update_wind()
func _update_wind() -> void:
	var gust := 0.70+0.22*sin(clock*0.17)+0.12*sin(clock*0.071+1.3)
	wind = _direction.rotated(sin(clock*0.083)*0.12)*_wind_speed*maxf(0.25,gust)
func current_at(point: Vector2, depth: float = 1.0) -> Vector2:
	var cross := Vector2(-_direction.y,_direction.x)
	var local := sin(point.x*0.003+point.y*0.002+clock*0.09)*0.35*minf(1.0,_current_speed)
	return _direction*_current_speed+wind*0.10*clampf(depth,0.0,1.0)+cross*local
func _process(delta: float) -> void:
	var dt := minf(delta,0.1)
	clock += dt
	_update_wind()
	surface_offset += wind*dt*0.25
	if surface != null:
		surface.surface_material.set_shader_parameter("flow_time",clock)
		surface.surface_material.set_shader_parameter("flow_offset",surface_offset)
		surface.surface_material.set_shader_parameter("wind_velocity",wind)
		surface.surface_material.set_shader_parameter("water_velocity",current_at(surface.size*0.5))
		surface.wave.transport_velocity=current_at(surface.size*0.5)
		if bed_material != null: bed_material.set_shader_parameter("flow_offset",surface_offset)
