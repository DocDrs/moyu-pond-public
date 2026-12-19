class_name ReedMargin
extends Node2D
## Overhead crowns belong to this pond view; side-view fishing art stays separate.
const ATLAS_PATH := "res://assets/pond/ink-v1/reed-plumes-v2.png"
const VARIANTS := 9
const MAX_REEDS := 320
const DENSE_VARIANTS := [0,1,2,4,5,6,8]
const REGIONS_PATH := "res://assets/pond/ink-v1/reed-plumes-v2-regions.json"
var main: Control
var extent := Vector2.ZERO
var plants: Array[Dictionary]=[]
var _visuals: Array[Sprite2D]=[]
var _clock := 0.0

static func crown_width(variation: float, shallow: bool, young: bool) -> float:
	if shallow: return lerpf(88,110,variation) if young else lerpf(132,172,variation)
	return lerpf(96,118,variation) if young else lerpf(128,168,variation)

static func presentation_scale(size: Vector2) -> float:
	# Desktop reveals more pond. Grow a stand modestly with the wider view, rather
	# than turning its extra pixels into ever more tiny repeated crown cutouts.
	# The bound keeps mature clumps readable beside unchanged world-size fish.
	var view_ratio := minf(size.x/PondLandscape.DESIGN_SIZE.x,size.y/PondLandscape.DESIGN_SIZE.y)
	return clampf(sqrt(maxf(1.0,view_ratio)),1.0,sqrt(2.0))

static func plan(size: Vector2) -> Array[Dictionary]:
	var result: Array[Dictionary]=[]
	if PondLandscape._selected != "reed": return result
	var rng := RandomNumberGenerator.new()
	rng.seed=hash("reed-margin-v1:%d"%PondLandscape.instance_seed)
	var vegetation: Dictionary=PondLandscape.generation_rule().get("vegetation",{})
	var maximum := int(vegetation.get("maximum",MAX_REEDS))
	var view_scale := presentation_scale(size)
	var crown_scale := view_scale*.90
	var root_spacing := maxf(38.0,float(vegetation.get("root_spacing",30.0)))*view_scale
	var view_ratio := sqrt(size.x*size.y/(PondLandscape.DESIGN_SIZE.x*PondLandscape.DESIGN_SIZE.y))
	var density_scale := pow(clampf(view_ratio,1.0,2.0),2.2)*.25
	var ordinal := 0
	var clusters := PondLandscape.bank_clusters()
	var group_budget := maxi(1,maximum/(clusters.size()*2))
	# Cover a broad reed margin, reserving room for every dry/wet group.
	for cluster in clusters:
		var side: int=cluster.side
		var length := size.x if side<2 else size.y
		for shallow in [false,true]:
			var count_range: Array=vegetation.get("shallow_count" if shallow else "shore_count",[30,38] if shallow else [22,28])
			var count := roundi(float(rng.randi_range(int(count_range[0]),int(count_range[1])))*density_scale)
			var accepted := 0
			# Overlapping crowns form a thicket; retries fill it without duplicate roots.
			for attempt in count*5:
				if accepted>=count or result.size()>=maximum or accepted>=group_budget: break
				var spreads: Array=vegetation.get("spread",[1.10,1.08])
				var spread := float(spreads[1] if shallow else spreads[0])
				var local := rng.randf_range(-spread,spread)
				var along := length*(float(cluster.centre)+local*float(cluster.radius))
				var depth := PondLandscape.bank_depth(side,along,size)
				var inward := depth+rng.randf_range(float(vegetation.get("shallow_reach",[18,142])[0]),float(vegetation.get("shallow_reach",[18,142])[1]))*view_scale*.85 if shallow else depth*rng.randf_range(.35,.94)
				var at := Vector2(along,inward) if side==0 else Vector2(along,size.y-inward) if side==1 else Vector2(inward,along) if side==2 else Vector2(size.x-inward,along)
				if not Rect2(Vector2.ONE*25,size-Vector2.ONE*50).has_point(at): continue
				if shallow and not PondLandscape.is_banked_water(at,size): continue
				if not shallow and PondLandscape.is_banked_water(at,size): continue
				var crowded := false
				for previous in result:
					if at.distance_to(previous.position)<root_spacing: crowded=true
				if crowded: continue
				var variant: int=DENSE_VARIANTS[posmod(ordinal+PondLandscape.instance_seed,DENSE_VARIANTS.size())]
				# A few young/aged crowns taper the outside edge, not the whole stand.
				if shallow and absf(local)>.40 and rng.randf()<.35: variant=3 if rng.randf()<.5 else 7
				# Keep the existing RNG draw order and roots; water is not a miniature
				# scale band. Mature crowns dominate, with young plants mixed between.
				var original_width := rng.randf_range(82,106) if shallow else rng.randf_range(102,132)
				var variation := inverse_lerp(82,106,original_width) if shallow else inverse_lerp(102,132,original_width)
				var age := float(posmod(hash("reed-scale-v2:%d:%d" % [PondLandscape.instance_seed,ordinal]),10000))/10000.0
				var young := variant in [3,7] or age<.20
				var width := crown_width(variation,shallow,young)*crown_scale
				result.append({"position":at,"shallow":shallow,"width":width,"angle":rng.randf_range(-PI,PI),"variant":variant,"seed":rng.randi(),"group":int(cluster.side)})
				ordinal+=1
				accepted+=1
	# Corner paintings now contain only soil, stones and low groundcover.
	# Seed animated reeds on that restored dry habitat as well as side margins.
	var corner_rng := RandomNumberGenerator.new()
	corner_rng.seed=hash("reed-bank-corners-v1:%d"%PondLandscape.instance_seed)
	var corner_index := 0
	for piece in PondLandscape.shore_pieces(size):
		if piece.get("border",false): continue
		var accepted := 0
		var count := roundi(6.0*view_scale)
		for attempt in 160:
			if accepted>=count or result.size()>=maximum: break
			var bounds: Rect2=piece.world.intersection(Rect2(Vector2.ONE*25,size-Vector2.ONE*50))
			if not bounds.has_area(): break
			var at := bounds.position+Vector2(corner_rng.randf(),corner_rng.randf())*bounds.size
			if PondLandscape.is_banked_water(at,size): continue
			# Roots must lie on this actual painted patch, not a different bank
			# visible through the transparent cutout inside its bounding rectangle.
			var pixel := Vector2i(at*piece.pixel_scale+piece.pixel_offset)
			if not PondLandscape._land.get_bitv(pixel): continue
			var crowded := false
			for previous in result:
				if at.distance_to(previous.position)<root_spacing: crowded=true
			if crowded: continue
			var variant: int=DENSE_VARIANTS[corner_rng.randi_range(0,DENSE_VARIANTS.size()-1)]
			var young := corner_rng.randf()<.25
			if young: variant=3 if corner_rng.randf()<.5 else 7
			result.append({"position":at,"shallow":false,"width":crown_width(corner_rng.randf(),false,young)*crown_scale,"angle":corner_rng.randf_range(-PI,PI),"variant":variant,"seed":corner_rng.randi(),"group":4+corner_index})
			accepted+=1
		corner_index+=1
	return result

func rebuild(size: Vector2) -> void:
	extent=size
	for visual in _visuals:
		remove_child(visual)
		visual.queue_free()
	_visuals.clear()
	plants=plan(size)
	for plant in plants:
		var visual := make_visual(plant)
		add_child(visual)
		_visuals.append(visual)
	queue_redraw()

static func make_visual(plant: Dictionary) -> Sprite2D:
	var atlas: Texture2D=load(ATLAS_PATH)
	var regions: Array=SimJson.read_object(REGIONS_PATH).regions
	var visual := Sprite2D.new()
	var uv: Array=regions[int(plant.variant)]
	var region := Rect2(Vector2(float(uv[0]),float(uv[1]))*atlas.get_size(),Vector2(float(uv[2]),float(uv[3]))*atlas.get_size())
	var cutout := AtlasTexture.new()
	cutout.atlas=atlas
	cutout.region=region
	cutout.filter_clip=true
	visual.texture=cutout
	visual.position=plant.position
	visual.rotation=plant.angle
	visual.scale=Vector2.ONE*float(plant.width)/maxf(region.size.x,region.size.y)
	visual.texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var mat := ShaderMaterial.new()
	mat.shader=preload("res://view/reed_canopy.gdshader")
	mat.set_shader_parameter("sprite_region",Vector4(region.position.x/atlas.get_width(),region.position.y/atlas.get_height(),region.size.x/atlas.get_width(),region.size.y/atlas.get_height()))
	mat.set_shader_parameter("shallow",bool(plant.shallow))
	# Nearby stands share the breeze, with a small individual delay.
	mat.set_shader_parameter("motion_phase",visual.position.dot(Vector2(.003,.002))+float(posmod(int(plant.seed),1000))*.00045)
	mat.set_shader_parameter("plant_angle",visual.rotation)
	visual.material=mat
	return visual

func render_materials() -> Array[ShaderMaterial]:
	var result: Array[ShaderMaterial]=[]
	for visual in _visuals: result.append(visual.material as ShaderMaterial)
	return result

func _process(delta: float) -> void:
	if not is_visible_in_tree() or _visuals.is_empty(): return
	_clock+=minf(delta,.1)
	var wind: Vector2 = Vector2(7,2) if main==null or main.flow==null else main.flow.wind
	for visual in _visuals:
		visual.material.set_shader_parameter("motion_time",_clock)
		visual.material.set_shader_parameter("wind_force",wind)

func _draw() -> void:
	# Small wet footprints connect emergent stems to the shallow water, without
	# turning their fine leaf outlines into solid navigation obstacles.
	for plant in plants:
		if not plant.shallow: continue
		draw_set_transform(plant.position,0,Vector2(1,.85)*float(plant.width)/100.0)
		draw_circle(Vector2.ZERO,9,Color(.51,.53,.34,.15))
		draw_arc(Vector2.ZERO,14,.15,2.8,16,Color(.76,.78,.59,.23),.8,true)
	draw_set_transform(Vector2.ZERO)
