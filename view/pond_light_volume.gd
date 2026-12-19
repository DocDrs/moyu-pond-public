## Two bounded water strata. Fish sort between them using their existing visual depth.
extends Node2D
var layers: Array[ColorRect] = []
var materials: Array[ShaderMaterial] = []
var _water := Rect2()
var _tier := ""
var _quality := -1.0
func _init() -> void:
	for stratum in [[0.02,0.52,0.50],[0.52,0.98,0.94]]:
		var layer := ColorRect.new()
		layer.name="WaterLightLower" if layers.is_empty() else "WaterLightUpper"
		layer.mouse_filter=Control.MOUSE_FILTER_IGNORE
		layer.z_index=PondLayers.fish_z(float(stratum[2]))
		var mat := ShaderMaterial.new()
		mat.shader=preload("res://view/pond_light_volume.gdshader")
		mat.set_shader_parameter("height_range",Vector2(float(stratum[0]),float(stratum[1])))
		layer.material=mat
		add_child(layer)
		layers.append(layer)
		materials.append(mat)
func configure(water: Rect2, tier: String, quality: float) -> void:
	if water!=_water:
		for layer in layers:
			layer.position=water.position
			layer.size=water.size
		for mat in materials: mat.set_shader_parameter("water_size",water.size)
		_water=water
	if tier!=_tier:
		for mat in materials: mat.set_shader_parameter("depth_samples",2 if tier=="low" else 3 if tier=="medium" else 4)
		_tier=tier
	if quality!=_quality:
		for mat in materials: mat.set_shader_parameter("quality",quality)
		_quality=quality
