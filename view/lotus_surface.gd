## Rooted lotus groups float above fish and water, independent of dry shore art.
class_name LotusSurface
extends Node2D
var plants: Array[Dictionary]=[]
var _visuals: Array[Sprite2D]=[]
var _shadows: Array[Sprite2D]=[]
var _shadow_materials: Array[ShaderMaterial]=[]
static var _alpha_points: Dictionary={}
static var _catalogs: Dictionary={}
static var _alpha_masks: Dictionary={}

## Final placement uses opaque pixels from the actual cutout, including flowers
## and curled leaves. The circular broad phase alone is never the bank check.
static func alpha_footprint_wet(plant: Dictionary, size: Vector2) -> bool:
	var rule: Dictionary=PondLandscape.generation_rule().vegetation
	var source: Dictionary
	if plant.flower:
		var regions: Array=flower_catalog().regions
		source={"atlas":str(rule.get("flower_atlas",rule.surface_atlas)),"region":regions[int(plant.variant)]}
	else: source=leaf_catalog().leaves[int(plant.variant)]
	var key := "%s:%d"%[source.atlas,plant.variant]
	if not _alpha_points.has(key):
		var path := str(source.atlas)
		if not _alpha_masks.has(path):
			var atlas: Texture2D=load(path)
			var image := atlas.get_image()
			if image.is_compressed(): image.decompress()
			var mask := BitMap.new()
			mask.create_from_image_alpha(image,.30)
			_alpha_masks[path]=mask
		var mask: BitMap=_alpha_masks[path]
		var r: Array=source.region
		var pixels := Rect2i(Vector2(r[0],r[1])*Vector2(mask.get_size()),Vector2(r[2],r[3])*Vector2(mask.get_size()))
		var span := float(maxi(pixels.size.x,pixels.size.y))
		var points := PackedVector2Array()
		var step := maxi(2,floori(span/30.0))
		for y in range(pixels.position.y,pixels.end.y,step):
			for x in range(pixels.position.x,pixels.end.x,step):
				if mask.get_bit(x,y): points.append((Vector2(x,y)-Vector2(pixels.get_center()))/span)
		_alpha_points[key]=points
	for point in _alpha_points[key]:
		if not PondLandscape.is_banked_water(plant.position+(point*float(plant.width)).rotated(float(plant.angle)),size): return false
	return true

static func leaf_catalog() -> Dictionary:
	var rule: Dictionary=PondLandscape.generation_rule().get("vegetation",{})
	if not rule.has("surface_catalog"): return {}
	var path := str(rule.surface_catalog)
	if not _catalogs.has(path): _catalogs[path]=SimJson.read_object(path)
	return _catalogs[path]

static func flower_catalog() -> Dictionary:
	var rule: Dictionary=PondLandscape.generation_rule().vegetation
	var path := str(rule.get("flower_regions",rule.surface_regions))
	if not _catalogs.has(path): _catalogs[path]=SimJson.read_object(path)
	return _catalogs[path]

static func choose_variant(category: String, catalog: Dictionary, used: Dictionary, rng: RandomNumberGenerator) -> int:
	# Keep the complete growth library, while curating which silhouettes read
	# naturally in a flat overhead pond. Deep folds are not mature anchor shapes.
	var pool: Array=catalog.get("production_variants",{}).get(category,catalog.categories[category])
	var fresh: Array=[]
	for id in pool:
		if not used.has(int(id)): fresh.append(int(id))
	var choices: Array=fresh if not fresh.is_empty() else pool
	var selected := int(choices[rng.randi_range(0,choices.size()-1)])
	used[selected]=true
	return selected

static func footprint_wet(at: Vector2, width: float, size: Vector2) -> bool:
	# Round floating leaves need their silhouette in water. The old square was
	# 1.44 times the leaf width and rejected whole beds beside perfectly wet bays.
	# A padded circle also covers rotated, notched and cupped leaf drawings.
	if not PondLandscape.is_banked_water(at,size): return false
	var radius := width*.59+6.0
	for ring in [0.5,1.0]:
		for i in 16:
			if not PondLandscape.is_banked_water(at+Vector2.from_angle(float(i)*TAU/16.0)*radius*ring,size): return false
	return true

static func _frame_point(point: Vector2, size: Vector2, mirror: Vector2) -> Vector2:
	return (Vector2(.5,.5)+(point-Vector2(.5,.5))*mirror)*size

static func _branch_point(point: Vector2, frame: Dictionary) -> Vector2:
	var local := point-Vector2(.34,.28)
	return Vector2(.34+local.x*float(frame.reach),.28+local.y*float(frame.spread)+local.x*float(frame.tilt)+float(frame.lean))

## A single branched stand has a broad back, tapering arms and a concave bay.
## Its subsidiary stand is deliberately much smaller. These describe foliage,
## never terrain: fish still use the existing continuous water mask below it.
static func layout_description(size: Vector2) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed=hash("lotus-composition-v3:%d"%PondLandscape.instance_seed)
	var mirror := Vector2(-1 if rng.randf()<.5 else 1,-1 if rng.randf()<.5 else 1)
	var phase := rng.randf_range(-.5,.5)
	var frame := {"reach":rng.randf_range(.86,1.15),"spread":rng.randf_range(.86,1.17),"tilt":rng.randf_range(-.18,.18),"lean":rng.randf_range(-.025,.025)}
	# Fixed-world mature leaves need a minimum stand thickness at window size.
	# Keep variation in extension, tilt and inlets without pinching the main
	# stand into two tips with no room beside the water opening.
	if size.x*size.y<=1300000:
		frame.reach=maxf(1.05,float(frame.reach))
		frame.spread=maxf(1.08,float(frame.spread))
	var path := PackedVector2Array()
	for i in 33:
		var t := float(i)/32.0
		var y := .89-.63*t+.042*sin(t*TAU+phase)+.016*sin(t*TAU*2.0+phase*1.7)
		path.append(_frame_point(Vector2(t,y),size,mirror))
	var segments: Array[Dictionary]=[]
	# Unequal connected branches replace the repeated, equivalent oval islands.
	var authored := [
		[Vector2(.16,.28),Vector2(.34,.30),Vector2(.075,.10),Vector2(.105,.105),1.25],
		[Vector2(.34,.30),Vector2(.53,.225),Vector2(.105,.105),Vector2(.105,.105),1.45],
		[Vector2(.53,.225),Vector2(rng.randf_range(.61,.75),rng.randf_range(.29,.41)),Vector2(.105,.105),Vector2(.065,.075),.85],
		[Vector2(.245,.28),Vector2(.195,.49),Vector2(.10,.115),Vector2(.065,.075),1.10],
		[Vector2(.34,.30),Vector2(rng.randf_range(.36,.45),rng.randf_range(.38,.46)),Vector2(.070,.085),Vector2(.045,.055),.65],
		[Vector2(.53,.225),Vector2(rng.randf_range(.55,.66),rng.randf_range(.11,.20)),Vector2(.070,.085),Vector2(.045,.055),.45],
	]
	for spec in authored:
		var a := _branch_point(spec[0],frame)
		var b := _branch_point(spec[1],frame)
		var radius_scale := Vector2(float(frame.reach),float(frame.spread))
		segments.append({"a":_frame_point(a,size,mirror),"b":_frame_point(b,size,mirror),"radius_a":Vector2(spec[2])*size*radius_scale,"radius_b":Vector2(spec[3])*size*radius_scale,"weight":float(spec[4]),"role":"primary"})
	var secondary := [
		[Vector2(.745,.76),Vector2(.805,.71),Vector2(.080,.085),Vector2(.065,.075),1.0],
		[Vector2(.745,.76),Vector2(.675,.81),Vector2(.070,.070),Vector2(.040,.045),.45],
	]
	for spec in secondary:
		segments.append({"a":_frame_point(spec[0],size,mirror),"b":_frame_point(spec[1],size,mirror),"radius_a":Vector2(spec[2])*size,"radius_b":Vector2(spec[3])*size,"weight":float(spec[4]),"role":"secondary"})
	var inlet_progress := rng.randf_range(.43,.56)
	var bay_tip := _branch_point(Vector2(rng.randf_range(.37,.43),rng.randf_range(.365,.405)),frame)
	var bay := PackedVector2Array([path[roundi(inlet_progress*32.0)],_frame_point(Vector2(.47,.50),size,mirror),_frame_point(bay_tip+Vector2(.025,.055),size,mirror),_frame_point(bay_tip,size,mirror)])
	var windows: Array[Dictionary]=[{"position":_frame_point(_branch_point(Vector2(.51,.275),frame),size,mirror),"radius":clampf(size.y*.040,30.0,52.0)}]
	return {"path":path,"segments":segments,"bay":bay,"bay_half_width":clampf(size.y*.027,20.0,40.0),"windows":windows,"mirror":mirror,"composition":frame}

## A winding, leaf-free channel connects broad water bays. It is visual open
## water only: floating foliage never changes swimming or terrain depth.
static func open_water_path(size: Vector2) -> PackedVector2Array:
	return layout_description(size).path

static func open_water_clearance(at: Vector2, size: Vector2, path: PackedVector2Array) -> float:
	var nearest := INF
	var along := 0.0
	for i in range(path.size()-1):
		var a := path[i]
		var span := path[i+1]-a
		var t := clampf((at-a).dot(span)/span.length_squared(),0.0,1.0)
		var distance := at.distance_to(a+span*t)
		if distance<nearest:
			nearest=distance
			along=(float(i)+t)/float(path.size()-1)
	# Unequal widths make broad pools and narrow links instead of an even ribbon.
	var base_width := clampf(size.y*.043,29.0,65.0)
	var pool := exp(-pow((along-.35)/.13,2))+exp(-pow((along-.77)/.10,2))*.70
	return nearest-base_width*(.78+pool*1.05)

static func _polyline_distance(at: Vector2, path: PackedVector2Array) -> float:
	var distance := INF
	for i in range(path.size()-1):
		var span := path[i+1]-path[i]
		var t := clampf((at-path[i]).dot(span)/maxf(span.length_squared(),.001),0.0,1.0)
		distance=minf(distance,at.distance_to(path[i]+span*t))
	return distance

static func _clear_of_water_bays(at: Vector2, width: float, size: Vector2, layout: Dictionary) -> bool:
	if open_water_clearance(at,size,layout.path)<width*.51+5.0: return false
	# This is only a broad rejection. Actual rotated opaque pixels below make
	# the final bay/window decision; a half-width circle discards valid notches
	# and curled edges and starves the smaller pond's mature stand.
	if _polyline_distance(at,layout.bay)<float(layout.bay_half_width)+width*.25: return false
	for window in layout.windows:
		if at.distance_to(window.position)<float(window.radius)+width*.25: return false
	return true

static func _alpha_clear_of_water_windows(plant: Dictionary, layout: Dictionary) -> bool:
	var nearby_windows: Array[Dictionary]=[]
	for window in layout.windows:
		if Vector2(plant.position).distance_to(window.position)<float(plant.width)*.74+float(window.radius)+3.0: nearby_windows.append(window)
	var near_bay := _polyline_distance(plant.position,layout.bay)<float(plant.width)*.74+float(layout.bay_half_width)
	if nearby_windows.is_empty() and not near_bay: return true
	var rule: Dictionary=PondLandscape.generation_rule().vegetation
	var path := str(rule.get("flower_atlas",rule.surface_atlas)) if plant.flower else str(leaf_catalog().leaves[int(plant.variant)].atlas)
	var key := "%s:%d"%[path,plant.variant]
	for point in _alpha_points[key]:
		var world: Vector2=plant.position+(point*float(plant.width)).rotated(float(plant.angle))
		for window in nearby_windows:
			if world.distance_squared_to(window.position)<pow(float(window.radius)+3.0,2): return false
		if near_bay and _polyline_distance(world,layout.bay)<float(layout.bay_half_width): return false
	return true

static func _stand_field(at: Vector2, segments: Array[Dictionary], role: String) -> float:
	var field := -INF
	for branch in segments:
		if str(branch.role)!=role: continue
		var span: Vector2=branch.b-branch.a
		var t := clampf((at-Vector2(branch.a)).dot(span)/maxf(span.length_squared(),.001),0.0,1.0)
		var radius: Vector2=Vector2(branch.radius_a).lerp(branch.radius_b,t)
		var relative: Vector2=(at-Vector2(branch.a).lerp(branch.b,t))/radius
		field=maxf(field,1.0-relative.length())
	# Broad uneven lobes, rather than a sharply clipped compound ellipse.
	field+=.10*sin(at.x*.011+at.y*.007+PondLandscape.instance_seed*.01)+.055*sin(at.x*.025-at.y*.017)
	return field

static func _sample_branch(segments: Array[Dictionary], role: String, rng: RandomNumberGenerator) -> Dictionary:
	var total := 0.0
	for branch in segments:
		if str(branch.role)==role: total+=float(branch.weight)
	var roll := rng.randf()*total
	var selected: Dictionary={}
	for branch in segments:
		if str(branch.role)!=role: continue
		selected=branch
		roll-=float(branch.weight)
		if roll<=0: break
	var t := rng.randf()
	var radius: Vector2=Vector2(selected.radius_a).lerp(selected.radius_b,t)
	var centre: Vector2=Vector2(selected.a).lerp(selected.b,t)
	return {"position":centre+Vector2(rng.randfn(0,.58),rng.randfn(0,.58))*radius,"radius":radius}

static func plan(size: Vector2) -> Array[Dictionary]:
	var result: Array[Dictionary]=[]
	var rule: Dictionary=PondLandscape.generation_rule().get("vegetation",{})
	if rule.get("kind","")!="lotus": return result
	var rng := RandomNumberGenerator.new()
	rng.seed=hash("lotus-water-v3:%d"%PondLandscape.instance_seed)
	var layout := layout_description(size)
	var segments: Array[Dictionary]=layout.segments
	var foliage_budget := mini(int(rule.maximum)-7,maxi(28,roundi(size.x*size.y/23000.0)))
	var secondary_target := maxi(3,roundi(foliage_budget*.15))
	var fringe_target := maxi(4,roundi(foliage_budget*.10))
	var targets := [foliage_budget-secondary_target-fringe_target,secondary_target,fringe_target]
	var catalog := leaf_catalog()
	var used_variants: Dictionary={}
	var young_total := 0
	var sprout_total := 0
	var young_budget := maxi(4,roundi(foliage_budget*.14))
	var edge_young_reserve := mini(2,fringe_target)
	for role_id in 3:
		var role := "primary" if role_id==0 else "secondary" if role_id==1 else "fringe"
		var accepted := 0
		for leaf_id in int(targets[role_id]):
			for attempt in 180:
				var stand := "primary" if role_id!=1 else "secondary"
				var sample := _sample_branch(segments,stand,rng)
				# Establish the main stand on its broad stem before growing arms.
				# A first leaf on a narrow tip can strand the remaining foliage on
				# one side of the inlet and leave no coherent bay around it.
				if role_id==0 and accepted==0:
					var stem: Dictionary=segments[0]
					var progress := rng.randf_range(.35,.80)
					var radius: Vector2=Vector2(stem.radius_a).lerp(stem.radius_b,progress)
					sample.position=Vector2(stem.a).lerp(stem.b,progress)+Vector2(rng.randfn(0,.20),rng.randfn(0,.20))*radius
				var at: Vector2=sample.position
				var field := _stand_field(at,segments,stand)
				if field<(-.22 if role_id==2 else .03): continue
				if role_id==2 and field>.32: continue
				var edge := 1.0-field
				var young_limit := young_budget if role_id==2 else young_budget-edge_young_reserve
				# Base the growing-edge allowance on accepted foliage, since a
				# narrow seeded stand may not fit its full candidate budget.
				young_limit=mini(young_limit,maxi(2,floori(result.size()*.18)))
				var young: bool=(accepted>2 or role_id==2) and edge>.52 and young_total<young_limit and rng.randf()<(.90 if role_id==2 else .26)
				var sprout: bool=young and sprout_total<maxi(1,roundi(young_total*.35))
				var large: bool=not young and role_id==0 and (accepted==0 or (field>.48 and rng.randf()<.17))
				var medium: bool=not young and not large and (role_id==2 or rng.randf()<(.42 if edge>.55 else float(rule.medium_chance)))
				var category := "sprout" if sprout else "young" if young else "large" if large else "medium" if medium else "whole"
				if not young and not large and not medium:
					var roll := rng.randf()
					category="aged" if roll<.08 else "nibbled" if roll<.18 else "cupped" if roll<.21 else "notched" if roll<.43 else "whole"
				var widths: Array=rule.sprout_width if sprout else rule.young_width if young else rule.large_width if large else rule.medium_width if medium else rule.width
				var width := rng.randf_range(float(widths[0]),float(widths[1]))
				var crowded := false
				var connected := accepted==0
				for previous in result:
					if previous.flower: continue
					var reach := (width+float(previous.width))*.5
					var distance := at.distance_to(previous.position)
					var packing := .48 if field>.45 and role_id==0 else .64 if role_id!=2 else .83
					if distance<reach*packing:
						crowded=true
						break
					if int(previous.bed)==(1 if role_id==1 else 0) and distance<reach*(1.22 if role_id==2 else .87): connected=true
				if crowded or not connected: continue
				if not _clear_of_water_bays(at,width,size,layout): continue
				if not footprint_wet(at,width,size): continue
				var trial_used := used_variants.duplicate()
				var variant := choose_variant(category,catalog,trial_used,rng)
				var plant := {"position":at,"width":width,"angle":rng.randf_range(-PI,PI),"variant":variant,"category":category,"group":false,"young":young,"sprout":sprout,"large":large,"medium":medium,"flower":false,"bed":1 if role_id==1 else 0,"mass_role":role}
				if not alpha_footprint_wet(plant,size): continue
				if not _alpha_clear_of_water_windows(plant,layout): continue
				used_variants=trial_used
				result.append(plant)
				accepted+=1
				if young:
					young_total+=1
				if sprout: sprout_total+=1
				break
	# Blossoms belong to the main stand; they do not turn every little group into
	# an equivalent flower island. Real young leaves remain at the growing edge.
	var anchors: Array[Dictionary]=[]
	for leaf in result:
		if int(leaf.bed)==0 and not leaf.young and leaf.width>145: anchors.append(leaf)
	if not anchors.is_empty():
		var anchor: Vector2=anchors[rng.randi_range(0,anchors.size()-1)].position
		var bloom_max := 2 if size.x*size.y<=1300000 else 3
		var flowers := flower_catalog()
		var used_flowers: Dictionary={}
		for flower_id in rng.randi_range(1,bloom_max):
			for attempt in 24:
				var at := anchor+Vector2(rng.randf_range(-85,85),rng.randf_range(-70,70))
				# Keep one open bloom as a focal point, with smaller buds / cups
				# nearby. Distinct paintings avoid repeating the same flower stamp.
				var stage := "open" if flower_id==0 else "bud" if rng.randf()<.32 else "cupped" if rng.randf()<.35 else "open"
				var pool: Array=flowers.get("stages",{"open":[7],"cupped":[7],"bud":[8]})[stage]
				var fresh: Array=pool.filter(func(id): return not used_flowers.has(int(id)))
				if fresh.is_empty(): continue
				var variant := int(fresh[rng.randi_range(0,fresh.size()-1)])
				var widths: Array=rule.bud_width if stage=="bud" else rule.flower_width
				var width := rng.randf_range(float(widths[0]),float(widths[1]))
				if stage=="cupped": width*=.84
				var crowded := false
				for previous in result:
					if previous.flower and at.distance_to(previous.position)<(width+float(previous.width))*.48: crowded=true
				if crowded: continue
				if not _clear_of_water_bays(at,width,size,layout): continue
				if not footprint_wet(at,width,size): continue
				# A high overhead cup still has a camera-facing side. Arbitrary
				# full rotations made the old buds look tipped sideways/upside down.
				var plant := {"position":at,"width":width,"angle":rng.randf_range(-.24,.24),"variant":variant,"flower_stage":stage,"group":false,"young":false,"flower":true,"bed":0,"mass_role":"primary"}
				if not alpha_footprint_wet(plant,size): continue
				if not _alpha_clear_of_water_windows(plant,layout): continue
				result.append(plant)
				used_flowers[variant]=true
				break

	return result

static func leaf_height(plant: Dictionary) -> float:
	if plant.flower: return 10.0 if plant.get("flower_stage","")=="bud" else 8.0
	var category := str(plant.get("category","whole"))
	return float({"sprout":0.5,"young":0.8,"aged":1.0,"nibbled":1.2,"medium":1.6,"whole":2.0,"notched":2.0,"large":2.8,"cupped":4.0}.get(category,2.0))

func rebuild(size: Vector2) -> void:
	for visual in _visuals+_shadows:
		remove_child(visual)
		visual.queue_free()
	_visuals.clear()
	_shadows.clear()
	_shadow_materials.clear()
	plants=plan(size)
	if plants.is_empty(): return
	var rule: Dictionary=PondLandscape.generation_rule().vegetation
	var catalog := leaf_catalog()
	var leaf_textures: Dictionary={}
	var group_atlas: Texture2D=load(str(rule.group_atlas))
	var flower_atlas: Texture2D=load(str(rule.get("flower_atlas",rule.surface_atlas)))
	var flower_regions: Array=flower_catalog().regions
	var material_pool: Dictionary={}
	var shadow_pool: Dictionary={}
	# Sort only draw order: the seeded plan and swimming footprint stay intact.
	var draw_order := plants.duplicate()
	draw_order.sort_custom(func(a: Dictionary,b: Dictionary):
		var ah := leaf_height(a)
		var bh := leaf_height(b)
		return float(a.position.y)<float(b.position.y) if is_equal_approx(ah,bh) else ah<bh)
	for plant in draw_order:
		var visual := Sprite2D.new()
		var grid := 2 if plant.group else int(rule.surface_grid[0])
		var atlas: Texture2D=group_atlas if plant.group else flower_atlas
		var leaf: Dictionary={}
		if not plant.flower and not plant.group:
			leaf=catalog.leaves[int(plant.variant)]
			var path := str(leaf.atlas)
			if not leaf_textures.has(path): leaf_textures[path]=load(path)
			atlas=leaf_textures[path]
		var uv := Rect2(Vector2(int(plant.variant)%grid,int(plant.variant)/grid)/float(grid),Vector2.ONE/float(grid))
		if not plant.group:
			var r: Array=flower_regions[int(plant.variant)] if plant.flower else leaf.region
			uv=Rect2(float(r[0]),float(r[1]),float(r[2]),float(r[3]))
		var cutout := AtlasTexture.new()
		cutout.atlas=atlas
		cutout.region=Rect2(uv.position*atlas.get_size(),uv.size*atlas.get_size())
		cutout.filter_clip=true
		visual.texture=cutout
		visual.texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		visual.position=plant.position
		visual.rotation=plant.angle
		visual.scale=Vector2.ONE*float(plant.width)/maxf(cutout.region.size.x,cutout.region.size.y)
		var key := "%s:%s:%d"%[plant.group,plant.flower,plant.variant]
		if not material_pool.has(key):
			var new_mat := ShaderMaterial.new()
			new_mat.shader=preload("res://view/lotus_leaf.gdshader")
			new_mat.set_shader_parameter("leaf_atlas",atlas)
			new_mat.set_shader_parameter("sprite_region",Vector4(uv.position.x,uv.position.y,uv.size.x,uv.size.y))
			new_mat.set_shader_parameter("lotus_leaf",not plant.flower)
			material_pool[key]=new_mat
		var mat: ShaderMaterial=material_pool[key]
		visual.material=mat
		for contact in [false,true]:
			var shadow := Sprite2D.new()
			shadow.texture=cutout
			shadow.texture_filter=visual.texture_filter
			shadow.position=visual.position
			shadow.rotation=visual.rotation
			shadow.scale=visual.scale
			if not contact:
				shadow.z_as_relative=false
				shadow.z_index=PondLayers.BED+2
			var shadow_key := "%s:%s"%[key,contact]
			if not shadow_pool.has(shadow_key):
				var shadow_mat := ShaderMaterial.new()
				shadow_mat.shader=preload("res://view/lotus_shadow.gdshader")
				shadow_mat.set_shader_parameter("leaf_atlas",atlas)
				shadow_mat.set_shader_parameter("sprite_region",Vector4(uv.position.x,uv.position.y,uv.size.x,uv.size.y))
				shadow_mat.set_shader_parameter("contact_shadow",contact)
				shadow_mat.set_shader_parameter("leaf_height",leaf_height(plant))
				shadow_pool[shadow_key]=shadow_mat
				_shadow_materials.append(shadow_mat)
			shadow.material=shadow_pool[shadow_key]
			add_child(shadow)
			_shadows.append(shadow)
		add_child(visual)
		_visuals.append(visual)

func render_materials() -> Array[ShaderMaterial]:
	var result: Array[ShaderMaterial]=_shadow_materials.duplicate()
	for visual in _visuals:
		var mat: ShaderMaterial=visual.material
		if not result.has(mat): result.append(mat)
	return result
