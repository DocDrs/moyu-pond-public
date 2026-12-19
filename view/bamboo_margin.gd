## Actual bamboo crowns on dry banks, rather than bamboo-colored leaf litter.
class_name BambooMargin
extends Node2D
const ATLAS_PATH := "res://assets/pond/ink-v1/bamboo-canopies-v3.png"
const REGIONS_PATH := "res://assets/pond/ink-v1/bamboo-canopies-v3-regions.json"
const MAX_CLUMPS := 72
var plants: Array[Dictionary]=[]
var _materials: Array[ShaderMaterial]=[]

# A canopy may overhang water; its root footprint must remain on land.
static func has_dry_roots(at: Vector2, size: Vector2, clearance: float) -> bool:
	if PondLandscape.is_banked_water(at,size): return false
	for i in 12:
		var probe := at+Vector2.from_angle(TAU*float(i)/12.0)*clearance
		if Rect2(Vector2.ZERO,size).has_point(probe) and PondLandscape.is_banked_water(probe,size): return false
	return true

static func append_crown(result: Array[Dictionary], at: Vector2, young: bool, rng: RandomNumberGenerator, size: Vector2, rule: Dictionary) -> bool:
	if result.size()>=int(rule.maximum) or not Rect2(Vector2.ONE*8,size-Vector2.ONE*16).has_point(at): return false
	if not has_dry_roots(at,size,float(rule.get("dry_root_clearance",0))): return false
	for other in result:
		if at.distance_to(other.position)<float(rule.root_spacing): return false
	var widths: Array=rule.young_width if young else rule.mature_width
	result.append({"position":at,"width":rng.randf_range(float(widths[0]),float(widths[1])),"angle":rng.randf_range(-PI,PI),"variant":[1,3,5][rng.randi_range(0,2)] if young else [0,2,4][rng.randi_range(0,2)]})
	return true

static func plan(size: Vector2) -> Array[Dictionary]:
	var result: Array[Dictionary]=[]
	if PondLandscape._selected!="bamboo": return result
	var rule: Dictionary=PondLandscape.generation_rule().vegetation
	var rng := RandomNumberGenerator.new()
	rng.seed=hash("bamboo-canopy-v3:%d"%PondLandscape.instance_seed)
	for cluster in PondLandscape.bank_clusters():
		var side: int=cluster.side
		var length := size.x if side<2 else size.y
		var count := rng.randi_range(int(rule.shore_count[0]),int(rule.shore_count[1]))
		var accepted := 0
		for attempt in count*16:
			if accepted>=count: break
			var local := rng.randf_range(-.95,.95)
			var along := length*(float(cluster.centre)+local*float(cluster.radius))
			var depth := PondLandscape.bank_depth(side,along,size)
			var inward := maxf(10,depth*rng.randf_range(.16,.44))
			var at := Vector2(along,inward) if side==0 else Vector2(along,size.y-inward) if side==1 else Vector2(inward,along) if side==2 else Vector2(size.x-inward,along)
			if append_crown(result,at,absf(local)>.60 and rng.randf()<.65,rng,size,rule): accepted+=1
	# Corner groves use actual dry art, merging with nearby margin crowns.
	for piece in PondLandscape.shore_pieces(size):
		if piece.get("border",false): continue
		var bounds: Rect2=piece.world.intersection(Rect2(Vector2.ONE*8,size-Vector2.ONE*16))
		if not bounds.has_area(): continue
		var accepted := 0
		var count := rng.randi_range(int(rule.corner_count[0]),int(rule.corner_count[1]))
		for attempt in 100:
			if accepted>=count: break
			var at := bounds.position+Vector2(rng.randf(),rng.randf())*bounds.size
			if append_crown(result,at,rng.randf()<.20,rng,size,rule): accepted+=1
	return result

func rebuild(size: Vector2) -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_materials.clear()
	plants=plan(size)
	if plants.is_empty(): return
	var atlas: Texture2D=load(ATLAS_PATH)
	var regions: Array=SimJson.read_object(REGIONS_PATH).regions
	var pool: Dictionary={}
	for plant in plants:
		var uv: Array=regions[int(plant.variant)]
		var region := Rect2(Vector2(float(uv[0]),float(uv[1]))*atlas.get_size(),Vector2(float(uv[2]),float(uv[3]))*atlas.get_size())
		var texture := AtlasTexture.new()
		texture.atlas=atlas
		texture.region=region
		texture.filter_clip=true
		var sprite := Sprite2D.new()
		sprite.texture=texture
		sprite.position=plant.position
		sprite.rotation=plant.angle
		sprite.scale=Vector2.ONE*float(plant.width)/maxf(region.size.x,region.size.y)
		sprite.texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		if not pool.has(int(plant.variant)):
			var mat := ShaderMaterial.new()
			mat.shader=preload("res://view/reed_topdown.gdshader")
			mat.set_shader_parameter("sprite_region",Vector4(float(uv[0]),float(uv[1]),float(uv[2]),float(uv[3])))
			mat.set_shader_parameter("motion_active",0.0)
			pool[int(plant.variant)]=mat
			_materials.append(mat)
		sprite.material=pool[int(plant.variant)]
		add_child(sprite)

func render_materials() -> Array[ShaderMaterial]:
	return _materials
