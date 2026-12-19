## Static authored modules are baked once; no per-frame terrain assembly.
class_name PondBedComposer
extends Node
const CATALOG_PATH := "res://data/pond_bed_modules.json"
const MAX_MODULES := 128
static var _catalog: Dictionary = {}
class DetailDraw extends Node2D:
	var atlases: Dictionary = {}
	var meshes: Array[ArrayMesh]=[]
	var modules: Array[Dictionary]=[]
	var tint := Color.WHITE
	func _draw() -> void:
		meshes.clear()
		for entry in modules:
			draw_set_transform(entry.position,entry.angle,Vector2.ONE)
			var atlas: Texture2D = atlases[entry.atlas]
			var grid: Vector2i = entry.grid
			var cell := atlas.get_size()/Vector2(grid)
			var source := Rect2(Vector2(entry.index%grid.x,entry.index/grid.x)*cell,cell)
			if entry.has("region"):
				var region: Array=entry.region
				source=Rect2(Vector2(float(region[0]),float(region[1]))*atlas.get_size(),Vector2(float(region[2]),float(region[3]))*atlas.get_size())
			var color := Color(tint, tint.a*float(entry.get("opacity",1.0)))
			if bool(entry.get("feather_edges",false)):
				# Legacy sheets can contain opaque substrate at the cell boundary.
				# Fade that boundary during the bake instead of rotating a hard square.
				var mesh := ArrayMesh.new()
				var vertices := PackedVector3Array()
				var uvs := PackedVector2Array()
				var colors := PackedColorArray()
				var indices := PackedInt32Array()
				const STEPS := 8
				for y in STEPS+1:
					for x in STEPS+1:
						var local := Vector2(x,y)/float(STEPS)
						var position: Vector2=(local-Vector2.ONE*.5)*Vector2(entry.size)
						vertices.append(Vector3(position.x,position.y,0))
						uvs.append((source.position+local*source.size)/atlas.get_size())
						var border := minf(minf(local.x,1.0-local.x),minf(local.y,1.0-local.y))
						colors.append(Color(color,color.a*smoothstep(0.0,.18,border)))
				for y in STEPS:
					for x in STEPS:
						var a := y*(STEPS+1)+x
						indices.append_array(PackedInt32Array([a,a+1,a+STEPS+2,a,a+STEPS+2,a+STEPS+1]))
				var arrays := []
				arrays.resize(Mesh.ARRAY_MAX)
				arrays[Mesh.ARRAY_VERTEX]=vertices
				arrays[Mesh.ARRAY_TEX_UV]=uvs
				arrays[Mesh.ARRAY_COLOR]=colors
				arrays[Mesh.ARRAY_INDEX]=indices
				mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
				meshes.append(mesh)
				draw_mesh(mesh,atlas)
			else:
				draw_texture_rect_region(atlas,Rect2(-entry.size*0.5,entry.size),source,color)

var target: ShaderMaterial
var viewport: SubViewport
var modules: Array[Dictionary]=[]
var bake_count := 0
var last_bake_ms := 0.0
var world_size := Vector2.ZERO
var ready_texture := false
var _key := ""
var _generation := 0
var _bake_callback := Callable()

func setup(material: ShaderMaterial) -> void:
	target=material

func configure(extent: Vector2, tier: String) -> void:
	var preset := PondLandscape.selected_preset()
	var assets: Dictionary=PondLandscape.bed_profile()
	if assets.is_empty(): return
	# Shore masks differ between the design canvas and anchored desktop layout.
	var key := "%s:%s:%s:%s:%d:%d" % [PondLandscape._type_id,extent,tier,PondLandscape.expanded,PondLandscape.instance_seed,PondLandscape.instance_version]
	if key==_key:
		if ready_texture:
			target.set_shader_parameter("bed_texture",viewport.get_texture())
			target.set_shader_parameter("bed_uv_scale",Vector2.ONE)
		return
	release()
	_key=key
	world_size=extent
	var started := Time.get_ticks_usec()
	modules=plan(extent,str(preset.id))
	var base: Texture2D=load(str(assets.base))
	var palette: Array=assets.tint
	var tint := Color(float(palette[0]),float(palette[1]),float(palette[2]))
	viewport=SubViewport.new()
	viewport.name="StaticPondBed"
	viewport.disable_3d=true
	viewport.gui_disable_input=true
	viewport.render_target_update_mode=SubViewport.UPDATE_DISABLED
	# One active colour target, with a bounded size even on 4K/ultrawide desktops.
	var cap: float={"low":2560.0,"medium":3072.0,"high":3840.0}.get(tier,2560.0)
	var scale_factor := minf(1.0,cap/maxf(extent.x,extent.y))
	viewport.size=Vector2i(extent*scale_factor)
	add_child(viewport)
	viewport.canvas_transform=Transform2D(Vector2(scale_factor,0),Vector2(0,scale_factor),Vector2.ZERO)
	var ground := ColorRect.new()
	ground.size=extent
	var ground_material := ShaderMaterial.new()
	ground_material.shader=preload("res://view/bed_base.gdshader")
	ground_material.set_shader_parameter("base",base)
	ground_material.set_shader_parameter("world_size",extent)
	ground_material.set_shader_parameter("ground_tint",tint)
	ground_material.set_shader_parameter("silt_strength",float(assets.get("silt_strength",0.0)))
	ground_material.set_shader_parameter("channel_strength",float(assets.get("channel_strength",0.0)))
	ground_material.set_shader_parameter("channel_parameters",PondLandscape.channel_parameters())
	if PondLandscape.generation_rule().has("channel"):
		var channel: Dictionary=PondLandscape.generation_rule().channel
		ground_material.set_shader_parameter("channel_layout",Vector4(channel.slope,channel.meander[0],channel.meander[1],channel.width[0]))
		ground_material.set_shader_parameter("channel_width_variation",Vector2(channel.width[1],channel.width[2]))
	ground_material.set_shader_parameter("has_terrain_depth",PondLandscape._selected=="stream")
	if PondLandscape._selected=="stream": ground_material.set_shader_parameter("terrain_depth",PondLandscape.terrain_texture(extent))
	ground_material.set_shader_parameter("layout_offset",Vector2(PondLandscape.instance_seed%997,PondLandscape.instance_seed%619)*0.017)
	ground.material=ground_material
	viewport.add_child(ground)
	# Preserve the original large corner geology and its connection to the shore.
	var original := PondLandscape.bed(extent)
	var corners := [Vector2(0,0),Vector2(1,0),Vector2(0,1),Vector2(1,1)]
	var geology_rng := RandomNumberGenerator.new()
	geology_rng.seed=hash("pond-geology-v1:%d" % PondLandscape.instance_seed)
	var shift := geology_rng.randi_range(0,3) if PondLandscape.instance_seed>0 else 0
	for index in corners.size():
		var corner: Vector2=corners[index]
		var source_corner: Vector2=corners[(index+shift)%4]
		var geology := Sprite2D.new()
		geology.texture=original
		geology.centered=false
		geology.region_enabled=true
		geology.region_rect=Rect2(source_corner*original.get_size()*0.5,original.get_size()*0.5)
		var flip := Vector2(-1.0 if corner.x!=source_corner.x else 1.0,-1.0 if corner.y!=source_corner.y else 1.0)
		geology.scale=PondLandscape.DESIGN_SIZE/original.get_size()*flip
		geology.position=(extent-PondLandscape.DESIGN_SIZE*0.5)*corner+PondLandscape.DESIGN_SIZE*0.5*Vector2(1.0 if flip.x<0.0 else 0.0,1.0 if flip.y<0.0 else 0.0)
		var fade := ShaderMaterial.new()
		fade.shader=preload("res://view/bed_corner.gdshader")
		fade.set_shader_parameter("source_origin",source_corner*0.5)
		fade.set_shader_parameter("corner",source_corner)
		fade.set_shader_parameter("strength",float(assets.get("corner_strength",1.0)))
		geology.material=fade
		viewport.add_child(geology)
	var details := DetailDraw.new()
	for entry in modules:
		if not details.atlases.has(entry.atlas):
			details.atlases[entry.atlas]=load(entry.atlas)
	details.modules=modules.duplicate()
	var draw_order := {"sediment":0,"stone":2,"wood":3,"groundcover":4,"leaf_litter":5,"transition":6}
	details.modules.sort_custom(func(a: Dictionary,b: Dictionary): return draw_order[a.family]<draw_order[b.family])
	details.tint=tint
	details.texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var module_material := ShaderMaterial.new()
	module_material.shader=preload("res://view/bed_module.gdshader")
	details.material=module_material
	viewport.add_child(details)
	viewport.render_target_update_mode=SubViewport.UPDATE_ONCE
	bake_count+=1
	# Keep only scalar arguments pending; a suspended coroutine retains every
	# source material/image if a headless renderer never finishes a frame.
	_bake_callback=_finish_bake.bind(_generation,started)
	RenderingServer.frame_post_draw.connect(_bake_callback,CONNECT_ONE_SHOT)

func _finish_bake(generation: int, started: int) -> void:
	_bake_callback=Callable()
	if generation!=_generation or not is_instance_valid(viewport): return
	viewport.render_target_update_mode=SubViewport.UPDATE_DISABLED
	target.set_shader_parameter("bed_texture",viewport.get_texture())
	target.set_shader_parameter("bed_uv_scale",Vector2.ONE)
	ready_texture=true
	last_bake_ms=(Time.get_ticks_usec()-started)/1000.0
	# The colour target retains the bake; source sheets and draw nodes can be freed.
	# Resize/environment changes load them again, without a permanent atlas cache.
	for child in viewport.get_children():
		viewport.remove_child(child)
		child.queue_free()

## Authored module catalog; the planner uses family relationships, not atlas order.
static func catalog(environment: String) -> Array[Dictionary]:
	if _catalog.is_empty():
		_catalog=SimJson.read_object(CATALOG_PATH).get("environments",{})
	var result: Array[Dictionary]=[]
	var assets: Dictionary=PondLandscape.presets().get(environment,{}).get("bed_assets",{})
	var source := str(assets.get("module_source",environment))
	for entry in _catalog.get(source,[]): result.append(entry)
	for entry in _catalog.get(str(assets.get("extra_module_source","")),[]): result.append(entry)
	for entry in _catalog.get(str(assets.get("shared_module_source","")),[]): result.append(entry)
	for entry in _catalog.get(str(assets.get("edge_module_source","")),[]): result.append(entry)
	return result

## A deterministic permutation spreads distinct authored types over adjacent cells.
## The catalog is a list: adding types requires no renderer or enum changes.
static func palette(environment: String, layer: String) -> Array[Dictionary]:
	var result: Array[Dictionary]=[]
	for entry in catalog(environment):
		if entry.layer==layer: result.append(entry)
	var rng := RandomNumberGenerator.new()
	rng.seed=hash("bed-palette:%s:%s" % [environment,layer])
	for i in range(result.size()-1,0,-1):
		var j := rng.randi_range(0,i)
		var swap := result[i]
		result[i]=result[j]
		result[j]=swap
	return result

## Distance and direction to the actual shore silhouette, with the frame as a
## shallow outer shelf. Planning only: no terrain work runs during animation.
static func shore_context(point: Vector2, extent: Vector2) -> Dictionary:
	var distances := [point.x,extent.x-point.x,point.y,extent.y-point.y]
	var directions := [Vector2.LEFT,Vector2.RIGHT,Vector2.UP,Vector2.DOWN]
	var nearest := 0
	for i in range(1,4):
		if distances[i]<distances[nearest]: nearest=i
	var distance: float=distances[nearest]
	var toward: Vector2=directions[nearest]
	for ray in 12:
		var direction := Vector2.from_angle(float(ray)*TAU/12.0)
		for step in range(48,mini(480,int(distance))+1,48):
			if not PondLandscape.is_water(point+direction*step,extent):
				distance=float(step)
				toward=direction
				break
	return {"distance":distance,"toward":toward}

static func footprint_fits(point: Vector2, width: float, extent: Vector2) -> bool:
	if not PondLandscape.is_water(point,extent): return false
	# Atlas cells have generous padding. Check the occupied core, not just centre.
	for i in 8:
		if not PondLandscape.is_water(point+Vector2.from_angle(float(i)*TAU/8.0)*width*0.30,extent): return false
	return true

static func family_choices(environment: String, family: String) -> Array[Dictionary]:
	var choices: Array[Dictionary]=[]
	for spec in catalog(environment):
		if str(spec.family)==family: choices.append(spec)
	return choices

static func prefer_theme(choices: Array, rng: RandomNumberGenerator, chance: float, shared_chance: float = 0.3) -> Array:
	var themed: Array=[]
	var shared: Array=[]
	var heritage: Array=[]
	for spec in choices:
		if str(spec.get("pool",""))=="shared": shared.append(spec)
		elif bool(spec.get("theme_extra",false)): themed.append(spec)
		else: heritage.append(spec)
	var roll := rng.randf()
	if roll<chance and not themed.is_empty(): return themed
	if roll<chance+shared_chance and not shared.is_empty(): return shared
	return heritage if not heritage.is_empty() else choices

static func module_entry(spec: Dictionary, point: Vector2, width: float, angle: float, cell: Vector3i, anchor: Vector2) -> Dictionary:
	var result := {"cell":cell,"position":point,"kind":spec.id,"family":spec.family,"atlas":str(spec.atlas),"index":int(spec.index),"grid":Vector2i(int(spec.grid[0]),int(spec.grid[1])),"angle":angle,"size":Vector2.ONE*width,"anchor":anchor}
	if spec.has("region"): result["region"]=spec.region
	result["feather_edges"]=str(spec.get("pool",""))=="heritage" and str(spec.family)=="sediment"
	result["ports"]=spec.get("ports",[])
	result["pool"]=spec.get("pool","heritage")
	return result

## Attachment points lie inside the painted fringe so joins overlap both ends.
static func attachment(entry: Dictionary, toward: Vector2) -> Vector2:
	var direction := (toward-Vector2(entry.position)).normalized()
	var best := Vector2.ZERO
	var score := -INF
	for port in entry.get("ports",[]):
		var at: Array=port.at
		var offset := (Vector2(float(at[0]),float(at[1]))*Vector2(entry.size)).rotated(float(entry.angle))
		var facing := offset.normalized().dot(direction)
		if facing>score:
			score=facing
			best=offset
	return Vector2(entry.position)+best

static func join_patch(output: Array[Dictionary], a: Dictionary, b: Dictionary, environment: String, extent: Vector2) -> void:
	if output.size()>=MAX_MODULES: return
	var from := attachment(a,Vector2(b.position))
	var to := attachment(b,Vector2(a.position))
	var span := from.distance_to(to)
	if span<12.0 or span>160.0: return
	var choices: Array[Dictionary]=[]
	for spec in catalog(environment):
		if str(spec.family)!="transition" or bool(spec.get("edge_fragment",false)): continue
		for pair in spec.get("joins",[]):
			if str(pair[0])==str(a.family) and str(pair[1])==str(b.family): choices.append({"spec":spec,"reverse":false})
			elif str(pair[1])==str(a.family) and str(pair[0])==str(b.family): choices.append({"spec":spec,"reverse":true})
	if choices.is_empty(): return
	var selection: Dictionary=choices[absi(hash("join:%s:%s:%s" % [a.kind,b.kind,a.position]))%choices.size()]
	# Art always runs from its left material to its right material.
	if bool(selection.reverse):
		var swap := from
		from=to
		to=swap
	var from_family := str(b.family) if bool(selection.reverse) else str(a.family)
	var to_family := str(a.family) if bool(selection.reverse) else str(b.family)
	var normal := (to-from).normalized().orthogonal()
	for i in 9:
		var t := float(i)/8.0
		var point := from.lerp(to,t)
		var feather := normal*minf(10.0,span*.10)*sin(PI*t)
		if not PondLandscape.is_water(point,extent) or not PondLandscape.is_water(point+feather,extent) or not PondLandscape.is_water(point-feather,extent): return
	var fragments: Array[Dictionary]=[]
	for fragment in catalog(environment):
		if bool(fragment.get("edge_fragment",false)): fragments.append(fragment)
	if fragments.is_empty(): return
	var rng := RandomNumberGenerator.new()
	rng.seed=hash("edge-overlap-v1:%s:%s:%s:%s:%d" % [environment,a.kind,b.kind,a.position,PondLandscape.instance_seed])
	var count := clampi(3+int(span/24.0),3,8)
	var group := hash("edge:%s:%s:%s:%s" % [a.kind,b.kind,a.position,b.position])
	for i in count:
		if output.size()>=MAX_MODULES: break
		var t := float(i)/float(count-1)
		if i>0 and i<count-1: t=clampf(t+rng.randf_range(-.08,.08),.08,.92)
		var family := from_family if t<.35 else to_family if t>.65 else (from_family if rng.randf()<.5 else to_family)
		var desired := "gravel" if family=="stone" else "organic" if family in ["wood","groundcover","leaf_litter"] else ("sand" if rng.randf()<.6 else "silt")
		var options: Array[Dictionary]=[]
		for fragment in fragments:
			if str(fragment.patch_material)==desired: options.append(fragment)
		if options.is_empty(): continue
		var fragment: Dictionary=options[rng.randi_range(0,options.size()-1)]
		var width := rng.randf_range(48.0,78.0)
		var point := from.lerp(to,t)+normal*rng.randf_range(-12.0,12.0)
		# Small fringes may extend under the opaque shoreline; their centres stay wet.
		if not PondLandscape.is_water(point,extent):
			point=from.lerp(to,t)
			if not PondLandscape.is_water(point,extent): continue
		var angle := (to-from).angle()+rng.randf_range(-1.2,1.2)
		var entry := module_entry(fragment,point,width,angle,Vector3i(a.cell.x,a.cell.y,4),Vector2(a.position))
		entry["links"]=[a.kind,b.kind]
		entry["endpoints"]=[from,to]
		entry["connection_group"]=group
		entry["opacity"]=rng.randf_range(.42,.66)
		output.append(entry)

static func join_shore(output: Array[Dictionary], core: Dictionary, toward: Vector2, environment: String, extent: Vector2, family: String) -> void:
	var edge := Vector2(core.position)
	var found := false
	for distance in range(4,201,4):
		var next := Vector2(core.position)+toward*float(distance)
		if not PondLandscape.is_water(next,extent):
			found=true
			break
		edge=next
	if not found: return
	var bank := {"position":edge,"size":Vector2.ZERO,"angle":0.0,"ports":[],"family":family,"kind":"shore","cell":core.cell}
	join_patch(output,core,bank,environment,extent)

static func plan(extent: Vector2, environment: String) -> Array[Dictionary]:
	var output: Array[Dictionary]=[]
	var profile: Dictionary=PondLandscape.bed_profile()
	var families: Dictionary={}
	for family in ["stone","sediment","groundcover","wood","leaf_litter"]:
		families[family]=family_choices(environment,family)
	var cell_values: Array = profile.get("habitat_cell",[340,280])
	var cell := Vector2(float(cell_values[0]),float(cell_values[1]))
	var corner_guard := ((extent-PondLandscape.DESIGN_SIZE)*0.25+Vector2(230,150)).clamp(Vector2(100,75),Vector2(540,310))
	var current := Vector2(0.30,0.95).normalized()
	for y in ceili(extent.y/cell.y):
		for x in ceili(extent.x/cell.x):
			if output.size()>=MAX_MODULES: break
			var rng := RandomNumberGenerator.new()
			rng.seed=hash("bed-habitat-v6:%s:%d:%d:%d" % [environment,x,y,PondLandscape.instance_seed]) if PondLandscape.instance_seed>0 else hash("bed-habitat-v6:%s:%d:%d" % [environment,x,y])
			var point := (Vector2(x,y)+Vector2(rng.randf_range(0.18,0.82),rng.randf_range(0.18,0.82)))*cell
			if not Rect2(Vector2.ONE*65,extent-Vector2.ONE*130).has_point(point): continue
			if not PondLandscape.is_water(point,extent): continue
			var corner_distance := point.min(extent-point)
			if corner_distance.x<corner_guard.x and corner_distance.y<corner_guard.y: continue
			var shore := shore_context(point,extent)
			var bank: float=shore.distance
			# The same curved channel as bed_base.gdshader; rock shelves frame it.
			var channel := PondLandscape.channel_parameters()
			var centre := PondLandscape.stream_centre_x(point.y,extent)
			var channel_distance := absf(point.x-centre)
			var in_open_water := channel_distance<150.0*channel.z if environment=="stream" else ((point/extent-Vector2(0.54,0.49))*Vector2(1.15,1.0)).length()<0.23
			var probability := float(profile.get("margin_density",0.78)) if bank<290.0 else float(profile.get("bed_density",0.43))
			if in_open_water: probability=0.12
			if rng.randf()>probability: continue
			var bank_stone := bank<350.0 and not in_open_water
			if profile.has("bank_stone_chance"): bank_stone = bank_stone and rng.randf()<float(profile.bank_stone_chance)
			var family := "stone" if bank_stone else "sediment"
			var choices: Array=prefer_theme(families[family],rng,float(profile.get("theme_module_chance",0.55)),float(profile.get("shared_module_chance",0.3)))
			if choices.is_empty(): continue
			# Patches shift the local material palette; neighbouring cells also vary
			# their selection so the same large silhouette is not repeated.
			var patch := Vector2i(point/Vector2(850,700))
			var patch_seed := absi(hash("bed-patch:%s:%s:%s:%d" % [environment,patch,family,PondLandscape.instance_seed]))
			var spec: Dictionary=choices[(patch_seed+x*3+y*5+rng.randi_range(0,2))%choices.size()]
			# Avoid immediately recognisable clones on adjacent shelves.
			var nearby: Dictionary={}
			for previous in output:
				if previous.cell.z==0 and previous.position.distance_to(point)<900.0:
					nearby[str(previous.kind)]=true
			var unique: Array=[]
			for candidate in choices:
				if not nearby.has(str(candidate.id)): unique.append(candidate)
			if unique.is_empty():
				for candidate in families[family]:
					if not nearby.has(str(candidate.id)): unique.append(candidate)
			if nearby.has(str(spec.id)) and not unique.is_empty():
				spec=unique[(patch_seed+x*3+y*5)%unique.size()]
			var width := rng.randf_range(float(spec.width[0]),float(spec.width[1]))*0.82
			var tangent: Vector2=Vector2(shore.toward).orthogonal()
			var direction := current if family=="sediment" else tangent
			var angle := direction.angle()+rng.randf_range(-0.65,0.65)
			if not footprint_fits(point,width,extent): continue
			var core := module_entry(spec,point,width,angle,Vector3i(x,y,0),point)
			output.append(core)
			if bank<200.0: join_shore(output,core,Vector2(shore.toward),environment,extent,str(profile.get("shore_material","stone")))
			# A tapering shoulder connects the main mass to smaller stones. It uses
			# a different authored rock, independently rotated and partially overlapped.
			if family=="stone" and rng.randf()<0.82:
				var small_spec: Dictionary=choices[(choices.find(spec)+rng.randi_range(1,choices.size()-1))%choices.size()]
				var small_width := width*rng.randf_range(0.42,0.62)
				var side := -1.0 if rng.randf()<0.5 else 1.0
				var shoulder := point+tangent*side*width*0.50+Vector2(shore.toward)*width*0.08
				if footprint_fits(shoulder,small_width,extent) and float(shore_context(shoulder,extent).distance)<350.0:
					var small := module_entry(small_spec,shoulder,small_width,angle+rng.randf_range(-1.1,1.1),Vector3i(x,y,2),point)
					output.append(small)
					join_patch(output,core,small,environment,extent)
				# A fine-gravel apron sits underneath both rocks, fading into substrate.
				var sands: Array=families["sediment"]
				if not sands.is_empty():
					var sand: Dictionary=sands[rng.randi_range(0,sands.size()-1)]
					var apron := point+current*width*0.18
					var apron_width := width*1.03
					if footprint_fits(apron,apron_width,extent):
						output.append(module_entry(sand,apron,apron_width,current.angle()+rng.randf_range(-0.45,0.45),Vector3i(x,y,3),point))
			# Cover belongs to the sheltered margin of this patch. Roots/wood stay
			# near shore; leaves collect downstream, not in a uniform second grid.
			if rng.randf()>float(profile.get("cover_chance",0.80)) or in_open_water:
				if output.size()>MAX_MODULES: output.resize(MAX_MODULES)
				continue
			var cover_family := "groundcover"
			if bank<240.0 and rng.randf()<float(profile.get("wood_chance",0.45)): cover_family="wood"
			elif family=="sediment" or rng.randf()<0.24: cover_family="leaf_litter"
			if environment=="reed":
				cover_family="wood" if bank<260.0 else "groundcover"
			var covers: Array=prefer_theme(families[cover_family],rng,float(profile.get("organic_theme_chance",profile.get("theme_module_chance",0.55))),float(profile.get("shared_module_chance",0.3)))
			if covers.is_empty(): continue
			var cover: Dictionary=covers[rng.randi_range(0,covers.size()-1)]
			var cover_width := rng.randf_range(float(cover.width[0]),float(cover.width[1]))*0.78
			var offset_direction := current if cover_family=="leaf_litter" else Vector2(shore.toward).rotated(rng.randf_range(-0.40,0.40))
			var location := point+offset_direction*(width*0.38+cover_width*0.20)
			if footprint_fits(location,cover_width,extent):
				var cover_entry := module_entry(cover,location,cover_width,angle+rng.randf_range(-0.75,0.75),Vector3i(x,y,1),point)
				output.append(cover_entry)
				join_patch(output,core,cover_entry,environment,extent)
			if output.size()>=MAX_MODULES:
				output.resize(MAX_MODULES)
				return output
	if output.size()>MAX_MODULES: output.resize(MAX_MODULES)
	return output

func _cancel_bake() -> void:
	if _bake_callback.is_valid() and RenderingServer.frame_post_draw.is_connected(_bake_callback):
		RenderingServer.frame_post_draw.disconnect(_bake_callback)
	_bake_callback=Callable()

func _exit_tree() -> void:
	_cancel_bake()
	_generation+=1
	ready_texture=false
	_key=""
	modules.clear()
	# Keep child ownership intact; release() can also rebuild after re-entry.

func release() -> void:
	_cancel_bake()
	_generation+=1
	_key=""
	ready_texture=false
	modules.clear()
	if is_instance_valid(viewport):
		remove_child(viewport)
		viewport.queue_free()
	viewport=null
