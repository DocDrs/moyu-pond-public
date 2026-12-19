class_name FishingDecorations
extends Node2D

## Fishing camera adapter: shared decoration geometry and per-stem shaders,
## deterministic framing, perspective compression only on floating pads.
var pieces: Array[DecorationLayer] = []
var layout: Array[Dictionary] = []
var _signature := ""

func _init() -> void:
	set_process(false)

func configure(ambience: Dictionary, spot: String, on_water: bool, depth_ratio: Callable = Callable()) -> void:
	var signature := str([ambience,spot,on_water])
	if signature==_signature: return
	_signature = signature
	for piece in pieces: piece.queue_free()
	pieces.clear()
	layout.clear()
	var reed := str(ambience.get("veg","grass"))=="reed"
	var placements: Array = []
	if on_water:
		placements = [
			["lotus",Vector2(104,478),0.66], ["lotus",Vector2(180,563),0.88],
			["lotus",Vector2(1176,468),0.56], ["lotus",Vector2(1120,574),0.97]
		]
	else:
		placements = [
			["reed_bundle",Vector2(95,662),1.40 if reed else 1.05],
			["reed_bundle",Vector2(1190,626),1.30 if reed else 0.98],
			["reed_bundle",Vector2(207,697),0.88 if reed else 0.64],
			["water_grass",Vector2(504,701),0.54], ["water_grass",Vector2(822,703),0.64]
		]
	var ordinals := {}
	for placement in placements:
		var id: String = placement[0]
		var at: Vector2 = placement[1]
		var amount: float = placement[2]
		var ordinal: int = ordinals.get(id,0)
		ordinals[id] = ordinal+1
		var variant := DecorationAssemblies.choice(id,"fishing:"+spot,ordinal)
		var piece := DecorationLayer.new()
		add_child(piece)
		piece.setup_scenery(id,Vector2.ZERO,variant,hash("fishing-deco:%s:%s:%d"%[spot,id,ordinal]),"water" if on_water else "shore")
		piece.position = at
		var squash := 1.0
		if on_water:
			squash = clampf(1.0/float(depth_ratio.call(at.y-300.0)),0.22,0.74) if depth_ratio.is_valid() else 0.6
		piece.scale = Vector2(amount,amount*squash)
		pieces.append(piece)
		layout.append({"id":id,"at":at,"scale":piece.scale,"variant":variant})
		var direction: Array = ambience.get("light_dir",[-0.4,-0.5,0.8])
		for mat in piece.render_materials():
			mat.set_shader_parameter("light_direction",Vector3(float(direction[0]),float(direction[1]),float(direction[2])))
			mat.set_shader_parameter("sun_color",Color(str(ambience.get("sun_color","#f6f0da"))))
			mat.set_shader_parameter("ambient_light",Color(str(ambience.get("ambient","#cfd8d2")))*0.65)
			mat.set_shader_parameter("direct_light",0.50)

func advance(flow: PondFlow) -> void:
	for piece in pieces: piece.advance_motion(flow.clock,flow.wind,Vector2.ZERO)
