## Shared directional exposure/shafts, at most one small viewport update per light tick.
## R=sun visibility, G=moon visibility, B=bed footprint, A=surface entry. No sim state.
class_name PondLightField
extends Node
var viewport: SubViewport
var material: ShaderMaterial
var rect: ColorRect
var updates := 0
var ready_texture := false
var shaft_strength := 0.85
var _pending := false
var _configuration: Array = []

func update(lighting: Dictionary, extent: Vector2, tier: String, coast: Texture2D, flow_offset: Vector2, weather_sun: float) -> void:
	var cap: float={"low":256.0,"medium":384.0,"high":512.0}.get(tier,256.0)
	var grid := Vector2i((extent*minf(1.0,cap/maxf(extent.x,extent.y))).ceil())
	grid=grid.max(Vector2i(16,16))
	if viewport==null:
		viewport=SubViewport.new()
		viewport.name="DirectionalLightField"
		viewport.disable_3d=true
		viewport.transparent_bg=true
		viewport.gui_disable_input=true
		viewport.render_target_update_mode=SubViewport.UPDATE_DISABLED
		add_child(viewport)
		rect=ColorRect.new()
		material=ShaderMaterial.new()
		material.shader=preload("res://view/light_field.gdshader")
		material.set_shader_parameter("normal_noise",WaterSurface._normal_noise)
		material.set_shader_parameter("shore_height",32.0)
		rect.material=material
		viewport.add_child(rect)
	if viewport.size!=grid:
		viewport.size=grid
		rect.size=Vector2(grid)
	var configuration: Array=[extent,coast]
	if configuration!=_configuration:
		material.set_shader_parameter("water_size",extent)
		material.set_shader_parameter("coast",coast)
		_configuration=configuration
	material.set_shader_parameter("light_direction",lighting.direction)
	material.set_shader_parameter("direct_light",lighting.direct)
	material.set_shader_parameter("moon_direction",lighting.moon_direction)
	material.set_shader_parameter("moon_light",lighting.moon_light)
	material.set_shader_parameter("shaft_bed_offset",lighting.shaft_bed_offset)
	material.set_shader_parameter("flow_offset",flow_offset)
	material.set_shader_parameter("shaft_strength",shaft_strength)
	material.set_shader_parameter("weather_sun",weather_sun)
	if _pending: return
	_pending=true
	viewport.render_target_update_mode=SubViewport.UPDATE_ONCE
	updates+=1
	RenderingServer.frame_post_draw.connect(_finish_update,CONNECT_ONE_SHOT)

func _finish_update() -> void:
	if not is_instance_valid(viewport): return
	viewport.render_target_update_mode=SubViewport.UPDATE_DISABLED
	ready_texture=true
	_pending=false

func bind(output: ShaderMaterial) -> void:
	if viewport==null: return
	output.set_shader_parameter("light_field",viewport.get_texture())
	output.set_shader_parameter("has_light_field",true)


func _exit_tree() -> void:
	if RenderingServer.frame_post_draw.is_connected(_finish_update):
		RenderingServer.frame_post_draw.disconnect(_finish_update)
	_pending=false
	ready_texture=false
	_configuration.clear()
