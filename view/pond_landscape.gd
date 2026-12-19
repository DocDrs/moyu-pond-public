## Authored modules assembled by pond-type rules and a persistent instance seed.
class_name PondLandscape
extends RefCounted
const ENVIRONMENT_PATH := "res://data/environments.json"
static var _bed: Texture2D
static var _shore: Texture2D
static var _land: BitMap
static var _land_size := Vector2i.ZERO
static var _mask_world_size := Vector2.ZERO
static var _mask_pixel_scale := Vector2.ONE
static var _mask_pixel_offset := Vector2.ZERO
static var _presets: Dictionary = {}
static var _selected := "stream"
static var _type_id := "stream_pond"
static var _rule_type := ""
static var _generation_rule: Dictionary={}
static var _generation_sides: Array=[]
static var _profile_type := ""
static var _bed_profile: Dictionary={}
static var instance_seed := 0
static var instance_version := 1
static var _shore_cache: Dictionary = {}
static var _land_cache: Dictionary = {}
static var expanded := false
static var shore_enabled := true

static func set_shore_enabled(enabled: bool) -> void:
	if shore_enabled == enabled: return
	shore_enabled = enabled
	_swim_environment = ""

const SWIM_CELL := 8.0
static var _swim_environment := ""
static var _swim_size := Vector2.ZERO
static var _swim_expanded := false
static var _swim_grid := Vector2i.ZERO
static var _swim_reachable := PackedByteArray()
static var _swim_distances := PackedFloat32Array()
const DESIGN_SIZE := Vector2(1280,720)
static var _pieces: Array[Dictionary]=[]
static var _piece_bins: Dictionary={}
static var _pieces_size := Vector2.ZERO
static var _pieces_environment := ""
static var _pieces_seed := -1
static var _pieces_expanded := false

## Authored corner masses and overlapping fringe pieces form a continuous bank.
## The foreground and navigation share these exact UV/world transforms.
# The stream runs diagonally with the bed channel: only its left/right banks
# are closed. All scenery and navigation use the same two-side topology.
static func bank_sides() -> Array:
	generation_rule()
	return _generation_sides

static func shore_pieces(size: Vector2) -> Array[Dictionary]:
	if bank_sides().is_empty():
		_pieces=[]
		_piece_bins.clear()
		return []
	if _pieces_size==size and _pieces_environment==_selected+":"+_type_id and _pieces_seed==instance_seed and _pieces_expanded==expanded: return _pieces
	if _land==null: shore(size,Rect2(Vector2.ZERO,size))
	var pieces: Array[Dictionary]=[]
	var entries: Array = shore_definition().get("shore_pieces",[])
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("pond-shore-v1:%s:%d" % [_selected,instance_seed])
	var rotation := rng.randi_range(0,entries.size()-1) if instance_seed > 0 else 0
	var mirror := Vector2(rng.randi_range(0,1),rng.randi_range(0,1))
	for i in entries.size():
		var entry: Dictionary = entries[(i+rotation)%entries.size()]
		var region: Array=entry.region
		var source_anchor := Vector2(float(entry.anchor[0]),float(entry.anchor[1]))
		var destination: Array = entries[i].anchor
		var anchor := Vector2(float(destination[0]),float(destination[1]))
		if _selected=="stream" and anchor.x==anchor.y: continue
		var uv := Rect2(float(region[0]),float(region[1]),float(region[2]),float(region[3]))
		var world: Rect2
		var flip := Vector2.ONE
		if instance_seed > 0 or shore_definition().get("atlas",false):
			if _selected!="stream" and mirror.x > 0.0: anchor.x = 1.0-anchor.x
			if _selected!="stream" and mirror.y > 0.0: anchor.y = 1.0-anchor.y
			flip = Vector2(-1.0 if source_anchor.x != anchor.x else 1.0,-1.0 if source_anchor.y != anchor.y else 1.0)
			var authored: Array=entry.get("dimensions",[uv.size.x*DESIGN_SIZE.x,uv.size.y*DESIGN_SIZE.y])
			var dimensions := Vector2(float(authored[0]),float(authored[1]))
			var is_atlas := bool(shore_definition().get("atlas",false))
			if is_atlas:
				# Preserve both the cutout's aspect and the intended patch area.
				# A wide authored box must not squash an almost-square atlas cell.
				var source_size := uv.size*Vector2(_land_size)
				dimensions=source_size*sqrt(dimensions.x*dimensions.y/(source_size.x*source_size.y))
			dimensions *= rng.randf_range(.88,1.08)
			# Hide the transparent outside padding beyond the screen edge. The
			# inner silhouette and the hit mask still use this same world rectangle.
			var bleed := dimensions*.18 if is_atlas else Vector2.ZERO
			var design := Rect2((DESIGN_SIZE-dimensions)*anchor+bleed*(anchor*2.0-Vector2.ONE),dimensions)
			if expanded:
				world=Rect2(design.position+(size-DESIGN_SIZE)*anchor,dimensions)
			else:
				var scale := maxf(size.x/DESIGN_SIZE.x,size.y/DESIGN_SIZE.y)
				world=Rect2(design.position*scale+(size-DESIGN_SIZE*scale)*0.5,dimensions*scale)
		else:
			world=Rect2(uv.position*DESIGN_SIZE+(size-DESIGN_SIZE)*anchor,uv.size*DESIGN_SIZE)
		var pixel_span := uv.size*Vector2(_land_size)
		var pixel_scale := pixel_span/world.size*flip
		var pixel_offset := uv.position*Vector2(_land_size)-world.position*pixel_scale+pixel_span*Vector2(1.0 if flip.x<0.0 else 0.0,1.0 if flip.y<0.0 else 0.0)
		pieces.append({"uv":uv,"world":world,"flip":flip,"anchor":anchor,"pixel_scale":pixel_scale,"pixel_offset":pixel_offset,"bank_clipped":_selected=="stream"})
	# Sparse accents sit on the continuous substrate bank, never a tiled garland.
	var corners := pieces.duplicate()
	pieces=border_pieces(size,entries)
	# Corner scenery carries stones, soil and low bank vegetation. It remains
	# underneath the separate animated reed layer on both dry land and shallows.
	pieces.append_array(corners)
	_pieces=pieces
	_piece_bins.clear()
	for piece in pieces:
		var bounds: Rect2=piece.world.intersection(Rect2(Vector2.ZERO,size))
		if not bounds.has_area(): continue
		var first := Vector2i(bounds.position/128.0)
		var last := Vector2i(bounds.end/128.0)
		for y in range(first.y,last.y+1):
			for x in range(first.x,last.x+1):
				var key := Vector2i(x,y)
				if not _piece_bins.has(key): _piece_bins[key]=[]
				_piece_bins[key].append(piece)
	_pieces_size=size
	_pieces_environment=_selected+":"+_type_id
	_pieces_seed=instance_seed
	_pieces_expanded=expanded
	return _pieces

static var _cluster_key := ""
static var _clusters: Array[Dictionary]=[]
static var _bank_phases: Array[float]=[]
static var _bank_roughness: Array=[]

## Broad habitat patches, separated by quiet stretches of bare bank.
static func bank_clusters() -> Array[Dictionary]:
	var key := "%s:%d"%[_selected,instance_seed] if _type_id not in ["mud_pond","sea_pond","display_fresh"] else "%s:%s:%d"%[_selected,_type_id,instance_seed]
	if key==_cluster_key: return _clusters
	_cluster_key=key
	_clusters=[]
	_bank_phases=[]
	_bank_roughness=[]
	for side in 4:
		_bank_phases.append(float(absi(hash("bank-ribbon:%s:%d:%d"%[_selected,instance_seed,side]))%10000)*.001)
	var rng := RandomNumberGenerator.new()
	rng.seed=hash("shore-habitats-v1:"+key)
	var edge_rng := RandomNumberGenerator.new()
	edge_rng.seed=hash("shore-erosion-v1:"+key)
	for side in 4:
		var values := PackedFloat32Array()
		for i in 512: values.append(edge_rng.randf_range(-1.0,1.0))
		_bank_roughness.append(values)
	var sides: Array=bank_sides().duplicate()
	for i in range(sides.size()-1,0,-1):
		var j := rng.randi_range(0,i)
		var swap: int=sides[i]
		sides[i]=sides[j]
		sides[j]=swap
	var group_range: Array=generation_rule().bank.clusters
	for i in rng.randi_range(int(group_range[0]),int(group_range[1])):
		_clusters.append({"side":sides[i],"centre":rng.randf_range(.24,.76),"radius":rng.randf_range(.15,.24),"strength":rng.randf_range(.65,1.0),"count":rng.randi_range(2,4)})
	return _clusters

static func border_pieces(size: Vector2, _entries: Array) -> Array[Dictionary]:
	var output: Array[Dictionary]=[]
	var rng := RandomNumberGenerator.new()
	rng.seed=hash("shore-habitat-art-v1:%s:%d"%[_selected,instance_seed])
	var specs := PondBedComposer.catalog(_selected)
	var used: Dictionary={}
	var group := 0
	for cluster in bank_clusters():
		var side: int=cluster.side
		var horizontal := side<2
		var length := size.x if horizontal else size.y
		var count: int=cluster.count
		for i in count:
			var family := "stone" if i==count/2 else "groundcover" if i%2==0 else "wood"
			if _selected=="reed": family="wood" if i%2==0 else "groundcover"
			var choices: Array=[]
			for spec in specs:
				if not spec.get("placements",["bed","bank"]).has("bank"): continue
				if str(spec.family)==family and str(spec.get("pool","")) in ["exclusive","shared"] and not used.has(str(spec.id)): choices.append(spec)
			if _selected=="reed":
				var dedicated: Array=[]
				for candidate in choices:
					if candidate.get("pool","")=="exclusive": dedicated.append(candidate)
				if not dedicated.is_empty(): choices=dedicated
			if choices.is_empty(): continue
			var spec: Dictionary=choices[rng.randi_range(0,choices.size()-1)]
			used[str(spec.id)]=true
			var path := str(spec.atlas)
			if not _shore_cache.has(path):
				var tex: Texture2D=load(path)
				var image := tex.get_image()
				if image.is_compressed(): image.decompress()
				var mask := BitMap.new()
				mask.create_from_image_alpha(image,.35)
				_shore_cache[path]=tex
				_land_cache[path]=mask
			var texture: Texture2D=_shore_cache[path]
			var mask: BitMap=_land_cache[path]
			var grid: Array=spec.grid
			var index: int=spec.index
			var uv := Rect2(float(index%int(grid[0]))/float(grid[0]),float(index/int(grid[0]))/float(grid[1]),1.0/float(grid[0]),1.0/float(grid[1]))
			if spec.has("region"):
				var r: Array=spec.region
				uv=Rect2(float(r[0]),float(r[1]),float(r[2]),float(r[3]))
			var source_size := uv.size*Vector2(mask.get_size())
			var width := rng.randf_range(140,190) if i==count/2 else rng.randf_range(80,130)
			var dimensions := source_size*(width/maxf(source_size.x,source_size.y))
			var local := float(i)/float(maxi(1,count-1))-.5
			var along := length*(float(cluster.centre)+local*float(cluster.radius)*1.25)+rng.randf_range(-15,15)
			# The foreground shader clips accents to the smooth dry-bank mask.
			# Rich art can overlap the edge without creating jagged fish traps.
			var exposure := bank_depth(side,along,size)+(dimensions.y if horizontal else dimensions.x)*.12
			var position := Vector2(along-dimensions.x*.5,exposure-dimensions.y) if horizontal else Vector2(exposure-dimensions.x,along-dimensions.y*.5)
			if side==1: position.y=size.y-exposure
			if side==3: position.x=size.x-exposure
			var world := Rect2(position,dimensions)
			var flip := Vector2(-1 if rng.randf()<.5 else 1,-1 if rng.randf()<.5 else 1)
			var pixel_span := uv.size*Vector2(mask.get_size())
			var pixel_scale := pixel_span/world.size*flip
			var pixel_offset := uv.position*Vector2(mask.get_size())-world.position*pixel_scale+pixel_span*Vector2(1 if flip.x<0 else 0,1 if flip.y<0 else 0)
			output.append({"uv":uv,"world":world,"flip":flip,"anchor":Vector2.ZERO,"pixel_scale":pixel_scale,"pixel_offset":pixel_offset,"border":true,"side":side,"texture":texture,"mask":mask,"kind":spec.id,"group":group,"bank_clipped":true})
		group+=1
	return output

static func bank_erosion(side: int, along: float, spacing: float, offset: int) -> float:
	var values: PackedFloat32Array=_bank_roughness[side]
	var coordinate := maxf(0.0,along)/spacing
	var first := floori(coordinate)
	var fraction := coordinate-float(first)
	fraction=fraction*fraction*(3.0-2.0*fraction)
	return lerpf(values[(first+offset)%values.size()],values[(first+offset+1)%values.size()],fraction)

static func stream_centre_x(y: float, size: Vector2) -> float:
	var channel := channel_parameters()
	var t := y/size.y
	var rule: Dictionary=generation_rule().get("channel",{"slope":.78,"meander":[.085,.025]})
	return size.x*(channel.x+float(rule.slope)*(t-.5)+.025*sin(t*4.2+channel.y)+sin(PI*t)*(float(rule.meander[0])*sin(t*7.0+channel.y)+float(rule.meander[1])*sin(t*13.4+channel.y*1.7)))

static var _bank_rows_type := ""
static var _bank_rows_environment := ""
static var _bank_rows_seed := -1
static var _bank_rows_version := -1
static var _bank_rows_size := Vector2.ZERO
static var _bank_rows: Array = []
const BANK_SAMPLE_STEP := 0.5
static func bank_depth(side: int, along: float, size: Vector2=DESIGN_SIZE) -> float:
	if not bank_sides().has(side): return 0.0
	# Every pond's body probes reuse its static bank graph. Cache each side
	# lazily; include the type so two ponds with the same seed cannot share it.
	if _bank_rows_type != _type_id or _bank_rows_environment != _selected or _bank_rows_seed != instance_seed or _bank_rows_version != instance_version or _bank_rows_size != size:
		_bank_rows_type = _type_id
		_bank_rows_environment = _selected
		_bank_rows_seed = instance_seed
		_bank_rows_version = instance_version
		_bank_rows_size = size
		_bank_rows = [PackedFloat32Array(),PackedFloat32Array(),PackedFloat32Array(),PackedFloat32Array()]
	var length := size.x if side < 2 else size.y
	if _bank_rows[side].is_empty():
		var samples := PackedFloat32Array()
		for coordinate in range(ceili(length/BANK_SAMPLE_STEP)+1): samples.append(_raw_bank_depth(side,float(coordinate)*BANK_SAMPLE_STEP,size))
		_bank_rows[side] = samples
	var row: PackedFloat32Array = _bank_rows[side]
	var coordinate := clampf(along,0.0,length)/BANK_SAMPLE_STEP
	var first := floori(coordinate)
	return lerpf(row[first],row[mini(first+1,row.size()-1)],coordinate-float(first))

static func _raw_bank_depth(side: int, along: float, size: Vector2=DESIGN_SIZE) -> float:
	if not bank_sides().has(side): return 0.0
	var clusters := bank_clusters()
	var phase := _bank_phases[side]
	var profile: Dictionary=bed_profile()
	var depth := float(profile.get("bank_base_depth",17.0))+5.0*sin(along*.009+phase)+3.0*sin(along*.022+phase*1.7)
	var length := size.x if side<2 else size.y
	for cluster in clusters:
		if int(cluster.side)!=side: continue
		var d := absf(along/length-float(cluster.centre))/float(cluster.radius)
		if d<1.0: depth+=float(profile.get("bank_cluster_depth",75.0))*float(cluster.strength)*pow(1.0-d*d,2)
	# Unequal recesses and protrusions at three scales break the smooth arcs.
	# The bank remains a single continuous graph: no isolated tiny water holes.
	var rough: Array=generation_rule().bank.roughness
	depth+=float(rough[0])*bank_erosion(side,along,72.0,0)+float(rough[1])*bank_erosion(side,along,24.0,137)+float(rough[2])*bank_erosion(side,along,9.0,289)
	if _selected=="stream":
		# Two broad, opposing wedges follow the oblique water corridor. The
		# channel stays open even when habitat bumps grow along its banks.
		var centre := stream_centre_x(along,size)
		var channel := channel_parameters()
		var t := along/size.y
		var width: Array=generation_rule().channel.width
		var half_width := size.x*channel.z*(float(width[0])+float(width[1])*sin(t*8.5+channel.y*1.3)+float(width[2])*sin(t*17.0+channel.y))
		var wedge := centre-half_width if side==2 else size.x-centre-half_width
		var irregular := (depth-17.0)*1.15+size.x*.035*sin(t*11.0+phase)
		# Independent cut banks and shoals may narrow the water, but never pinch
		# off its centre corridor. Ends remain unsealed.
		var maximum := maxf(0.0,(centre if side==2 else size.x-centre)-size.x*float(generation_rule().channel.minimum_half_corridor))
		return clampf(wedge+irregular,0.0,maximum)*float(generation_rule().bank.dry_scale)
	return maxf(6.0,depth)*float(generation_rule().bank.dry_scale)

static func bank_contains(point: Vector2, size: Vector2) -> bool:
	if _selected=="stream": return point.x<bank_depth(2,point.y,size) or size.x-point.x<bank_depth(3,point.y,size)
	# Bamboo groves and marshes need a wider perimeter lookup matching their dry banks.
	var guard := size.x if _selected=="stream" else 240.0 if _selected=="bamboo" else 224.0 if _selected=="reed" else 144.0
	return (point.y<guard and point.y<bank_depth(0,point.x,size)) or (size.y-point.y<guard and size.y-point.y<bank_depth(1,point.x,size)) or (point.x<guard and point.x<bank_depth(2,point.y,size)) or (size.x-point.x<guard and size.x-point.x<bank_depth(3,point.y,size))

static func bank_polygon(side: int, size: Vector2, wet_fringe: float=0.0) -> PackedVector2Array:
	if not bank_sides().has(side): return PackedVector2Array()
	var horizontal := side<2
	var length := size.x if horizontal else size.y
	var points := PackedVector2Array()
	points.append(Vector2(-8,-8) if side in [0,2] else Vector2(-8,size.y+8) if side==1 else Vector2(size.x+8,-8))
	points.append(Vector2(length+8,-8) if side==0 else Vector2(length+8,size.y+8) if side==1 else Vector2(-8,length+8) if side==2 else Vector2(size.x+8,length+8))
	var steps := ceili(length/4.0)
	for i in range(steps,-1,-1):
		var along := minf(length,float(i)*4.0)
		var depth := bank_depth(side,along,size)+wet_fringe
		points.append(Vector2(along,depth) if side==0 else Vector2(along,size.y-depth) if side==1 else Vector2(depth,along) if side==2 else Vector2(size.x-depth,along))
	return points

static func presets() -> Dictionary:
	if _presets.is_empty():
		for entry in SimJson.read_array_in(ENVIRONMENT_PATH, "environments"):
			if entry is Dictionary and entry.has("id"):
				_presets[str(entry.id)] = entry
	return _presets

static func select_environment(id: String) -> String:
	for type_id in PondTypeCodex.ids():
		if str(PondTypeCodex.get_def(type_id).get("environment_id",""))==id:
			_type_id=type_id
			break
	instance_seed=0
	instance_version=1
	_swim_environment=""
	var available := presets()
	var selected := id if available.has(id) else "stream"
	# Seeds can choose different authored shore sheets even within one theme.
	_shore = null
	_land = null
	_pieces_size=Vector2.ZERO
	if selected != _selected:
		_bed = null
		_shore = null
		_land = null
		_selected = selected
	return _selected

static func select_pond(pond: Pond) -> String:
	var environment := "garden" if pond == null else str(PondTypeCodex.get_def(pond.type_id).get("environment_id","garden"))
	var seed := 0 if pond == null else pond.ensure_landscape_seed()
	var version := 1 if pond == null else pond.landscape_version
	var type_id := "garden_pond" if pond==null else pond.type_id
	if type_id!=_type_id or environment != _selected or seed != instance_seed or version != instance_version:
		select_environment(environment)
		_type_id=type_id
		instance_seed=seed
		instance_version=version
		_pieces_size=Vector2.ZERO
		_swim_environment=""
	return _selected

static var _channel_seed := -1
static var _channel_params := Vector3(0.49,0.6,1.0)
static func channel_parameters() -> Vector3:
	if instance_seed == 0: return Vector3(0.49,0.6,1.0)
	if _channel_seed==instance_seed: return _channel_params
	_channel_seed=instance_seed
	var rng := RandomNumberGenerator.new()
	rng.seed=hash("pond-channel-v1:%d" % instance_seed)
	_channel_params=Vector3(rng.randf_range(0.455,0.525),rng.randf_range(-0.4,1.6),rng.randf_range(0.84,1.16))
	return _channel_params

static func generation_rule() -> Dictionary:
	if _rule_type!=_type_id:
		_rule_type=_type_id
		_generation_rule=PondTypeCodex.generation(_type_id)
		_generation_sides=[]
		for side in _generation_rule.get("bank",{}).get("sides",[]): _generation_sides.append(int(side))
	return _generation_rule

static func bed_profile() -> Dictionary:
	if _profile_type!=_type_id:
		_profile_type=_type_id
		_bed_profile=selected_preset().get("bed_assets",{}).duplicate(true)
		_bed_profile.merge(generation_rule().get("bed",{}),true)
		var bank: Dictionary=generation_rule().get("bank",{})
		_bed_profile["bank_base_depth"]=bank.get("base_depth",17)
		_bed_profile["bank_cluster_depth"]=bank.get("cluster_depth",75)
	return _bed_profile

static func selected_preset() -> Dictionary:
	return presets().get(_selected, {})

static func shore_definition() -> Dictionary:
	var preset := selected_preset()
	var variants: Array=preset.get("shore_variants",[])
	if variants.is_empty() or instance_seed==0: return preset
	var index := absi(hash("pond-shore-sheet:%s:%d" % [_selected,instance_seed]))%(variants.size()+1)
	return preset if index==0 else variants[index-1]

static func uses_shore_pieces() -> bool:
	return _selected=="stream" or expanded or instance_seed>0 or bool(shore_definition().get("atlas",false))

static func bed(_size: Vector2) -> Texture2D:
	if _bed == null: _bed = load(str(selected_preset().get("bed", "")))
	return _bed

static func shore(_size: Vector2, _water: Rect2) -> Texture2D:
	if _shore == null:
		var definition := shore_definition()
		var path := str(definition.get("shore", ""))
		if not _shore_cache.has(path):
			var texture: Texture2D=load(path)
			var mask := BitMap.new()
			# Art variants may preserve the authored interaction silhouette separately.
			var mask_texture: Texture2D=load(str(definition.get("shore_mask",path)))
			var source := mask_texture.get_image()
			if source.is_compressed(): source.decompress()
			mask.create_from_image_alpha(source, 0.35)
			_shore_cache[path]=texture
			_land_cache[path]=mask
		_shore=_shore_cache[path]
		_land=_land_cache[path]
		_land_size=_land.get_size()
		_mask_world_size=Vector2.ZERO
		_pieces_size=Vector2.ZERO
	return _shore

## Cover crop: the shader, foreground and hit test use the identical transform.
static func uv_scale(size: Vector2, texture_size: Vector2) -> Vector2:
	var ratio := (size.x / size.y) / (texture_size.x / texture_size.y)
	return Vector2(1.0, 1.0 / ratio) if ratio >= 1.0 else Vector2(ratio, 1.0)

static func is_water(point: Vector2, size: Vector2) -> bool:
	if not Rect2(Vector2.ZERO,size).has_point(point): return false
	if not shore_enabled: return true
	return is_banked_water(point,size)

## Scenery keeps its authored shore relationship even while banks are hidden.
static func is_banked_water(point: Vector2, size: Vector2) -> bool:
	if not Rect2(Vector2.ZERO,size).has_point(point): return false
	if _land == null: shore(size, Rect2(Vector2.ZERO,size))
	var uv: Vector2
	if uses_shore_pieces():
		if bank_contains(point,size): return false
		shore_pieces(size)
		for piece in _piece_bins.get(Vector2i(point/128.0),[]):
			if bool(piece.get("bank_clipped",false)): continue
			if piece.world.has_point(point):
				var pixel := Vector2i(point*piece.pixel_scale+piece.pixel_offset)
				var piece_mask: BitMap=piece.get("mask",_land)
				var first := Vector2i(piece.uv.position*Vector2(piece_mask.get_size()))
				var last := Vector2i(piece.uv.end*Vector2(piece_mask.get_size()))-Vector2i.ONE
				pixel.x=clampi(pixel.x,first.x,last.x)
				pixel.y=clampi(pixel.y,first.y,last.y)
				if piece_mask.get_bitv(pixel): return false
		return true
	if _mask_world_size != size:
		var scale := uv_scale(size,Vector2(_land_size))
		_mask_pixel_scale = scale * Vector2(_land_size) / size
		_mask_pixel_offset = (Vector2.ONE-scale) * 0.5 * Vector2(_land_size)
		_mask_world_size = size
	var pixel := Vector2i(point * _mask_pixel_scale + _mask_pixel_offset)
	pixel.x = clampi(pixel.x,0,_land_size.x-1)
	pixel.y = clampi(pixel.y,0,_land_size.y-1)
	return not _land.get_bitv(pixel)

# Relative playable depth, not metres or the decorative fish layer depth.
# The same field drives shallow-water pigment and individual navigation.
static func shallow_band(y: float, size: Vector2) -> float:
	var phase := channel_parameters().y
	var band: Array=generation_rule().water.shallow_band
	return size.x/1280.0*(float(band[0])+float(band[1])*sin(y/size.y*9.0+phase))

static func terrain_depth(point: Vector2, size: Vector2) -> float:
	if not Rect2(Vector2.ZERO,size).has_point(point): return 0.0
	if _selected!="stream": return 1.0 if is_banked_water(point,size) else 0.0
	var left := bank_depth(2,point.y,size)
	var right := bank_depth(3,point.y,size)
	if point.x<left or size.x-point.x<right: return 0.0
	var band := shallow_band(point.y,size)
	var taper := float(generation_rule().water.mouth_taper)*size.x/1280.0
	# Where a bank disappears through the frame, its shallow shelf fades out
	# gradually. Switching straight to deep water would create a hidden wall.
	var left_depth := lerpf(1.0,clampf((point.x-left)/band,0.0,1.0),smoothstep(0.0,taper,left))
	var right_depth := lerpf(1.0,clampf((size.x-point.x-right)/band,0.0,1.0),smoothstep(0.0,taper,right))
	return minf(left_depth,right_depth)

static func habitat_water(point: Vector2, size: Vector2, minimum: float) -> bool:
	return is_swimmable(point,size) and (not shore_enabled or _selected!="stream" or terrain_depth(point,size)>=minimum)

static func habitat_clearance(point: Vector2, size: Vector2, minimum: float) -> float:
	var room := swimming_clearance(point,size)
	if not shore_enabled or _selected!="stream": return room
	return minf(room,maxf(0.0,(terrain_depth(point,size)-minimum)*shallow_band(point.y,size)*.45))

static var _depth_texture: ImageTexture
static var _depth_texture_key := ""
static func terrain_texture(size: Vector2) -> Texture2D:
	var key := "%s:%s:%d:%s"%[_selected,_type_id,instance_seed,size]
	if key!=_depth_texture_key:
		_depth_texture_key=key
		var grid := Vector2i(ceili(size.x/8.0),ceili(size.y/8.0))
		var pixels := PackedByteArray()
		pixels.resize(grid.x*grid.y)
		for y in grid.y:
			for x in grid.x:
				pixels[y*grid.x+x]=roundi(terrain_depth((Vector2(x,y)+Vector2.ONE*.5)/Vector2(grid)*size,size)*255.0)
		_depth_texture=ImageTexture.create_from_image(Image.create_from_data(grid.x,grid.y,false,Image.FORMAT_L8,pixels))
	return _depth_texture

## Visible wet pixels include tiny cracks between bank stones. Swimming requires
## a continuous route into the main pool, with room to pass the stone edges.
static func is_swimmable(point: Vector2, size: Vector2) -> bool:
	if not shore_enabled: return Rect2(Vector2.ZERO,size).has_point(point)
	if not Rect2(Vector2.ZERO,size).has_point(point): return false
	if _swim_environment != _selected or _swim_size != size or _swim_expanded != expanded: _build_swimming_region(size)
	var cell := Vector2i(point / SWIM_CELL)
	if cell.x < 0 or cell.y < 0 or cell.x >= _swim_grid.x or cell.y >= _swim_grid.y: return false
	return _swim_reachable[cell.y * _swim_grid.x + cell.x] == 1 and is_water(point,size)

## Conservative clearance to the navigation boundary, cached with the region.
static func swimming_clearance(point: Vector2, size: Vector2) -> float:
	if not shore_enabled: return maxf(0.0,minf(minf(point.x,point.y),minf(size.x-point.x,size.y-point.y)))
	if not Rect2(Vector2.ZERO,size).has_point(point): return 0.0
	if _swim_environment != _selected or _swim_size != size or _swim_expanded != expanded: _build_swimming_region(size)
	var cell := Vector2i(point / SWIM_CELL)
	return maxf(0.0,_swim_distances[cell.y*_swim_grid.x+cell.x]*SWIM_CELL/sqrt(2.0)-12.0)

static func _build_swimming_region(size: Vector2) -> void:
	_swim_grid = Vector2i(ceili(size.x / SWIM_CELL), ceili(size.y / SWIM_CELL))
	var passable := PackedByteArray()
	passable.resize(_swim_grid.x * _swim_grid.y)
	_swim_reachable.resize(passable.size())
	_swim_reachable.fill(0)
	var start := -1
	var nearest := INF
	for y in _swim_grid.y:
		for x in _swim_grid.x:
			var point := (Vector2(x,y) + Vector2.ONE * 0.5) * SWIM_CELL
			var clear := true
			for offset in [Vector2.ZERO,Vector2(8,0),Vector2(-8,0),Vector2(0,8),Vector2(0,-8),Vector2(6,6),Vector2(-6,6),Vector2(6,-6),Vector2(-6,-6)]:
				if not is_water(point + offset, size):
					clear = false
					break
			if not clear: continue
			var index := y * _swim_grid.x + x
			passable[index] = 1
			var distance := point.distance_squared_to(size * 0.5)
			if distance < nearest:
				nearest = distance
				start = index
	if start >= 0:
		var queue := PackedInt32Array([start])
		_swim_reachable[start] = 1
		var cursor := 0
		while cursor < queue.size():
			var index := queue[cursor]
			cursor += 1
			var x := index % _swim_grid.x
			for next in [index-1 if x>0 else -1,index+1 if x<_swim_grid.x-1 else -1,index-_swim_grid.x,index+_swim_grid.x]:
				if next < 0 or next >= passable.size() or passable[next] == 0 or _swim_reachable[next] == 1: continue
				_swim_reachable[next] = 1
				queue.append(next)
	_swim_distances.resize(passable.size())
	for i in passable.size(): _swim_distances[i] = 10000.0 if _swim_reachable[i] == 1 else 0.0
	for y in range(1,_swim_grid.y):
		for x in range(1,_swim_grid.x):
			var i := y*_swim_grid.x+x
			_swim_distances[i] = minf(_swim_distances[i],minf(_swim_distances[i-1],_swim_distances[i-_swim_grid.x])+1.0)
	for y in range(_swim_grid.y-2,-1,-1):
		for x in range(_swim_grid.x-2,-1,-1):
			var i := y*_swim_grid.x+x
			_swim_distances[i] = minf(_swim_distances[i],minf(_swim_distances[i+1],_swim_distances[i+_swim_grid.x])+1.0)
	_swim_environment = _selected
	_swim_size = size
	_swim_expanded = expanded
