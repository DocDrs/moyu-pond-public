class_name SpeciesPortraits
extends Node

## Read-only catalog portraits: one transient viewport, asynchronous fish skin,
## and cached textures. No simulated individuals or gameplay RNG are touched.
signal portrait_ready(portrait_key: String, texture: Texture2D)

const CAPTURE_SIZE := Vector2i(1024,512)
const PORTRAIT_SIZE := Vector2i(288,176)
var textures: Dictionary = {}
var source_bounds: Dictionary = {}
var render_count := 0
var _queue: Array[String] = []
var _entries: Dictionary = {}
var _species := ""
var _view: KoiView
var _viewport: SubViewport
var _task := -1
var _job: KoiSkin.BakeJob
var _drawing := false
var _individual_order: Array[String] = []

static func individual_key(ind: Individual) -> String:
	# Growth is presented separately; cache only the appearance, not each clock tick.
	return "individual:" + ind.uid + ":" + str(hash(ind.genotype))

func request_individual(ind: Individual) -> Texture2D:
	return _request(individual_key(ind), {"kind":"individual", "id":ind.species_id,
		"traits":Phenotype.express_map(ind.genotype), "identity":ind.uid})

func _ready() -> void:
	set_process(false)

func request(species_id: String) -> Texture2D:
	if SpeciesCodex.has(species_id): return _request(species_id,{"kind":"species","id":species_id})
	return null

func request_decoration(deco_id: String) -> Texture2D:
	if DecorationCodex.has(deco_id): return _request("deco:"+deco_id,{"kind":"decoration","id":deco_id})
	return null

func request_allele(locus: String, allele_id: String) -> Texture2D:
	var reference := allele_reference(locus,allele_id)
	if not reference.is_empty(): return _request("allele:"+locus+":"+allele_id,{"kind":"allele","id":allele_id,"reference":reference})
	return null

func _request(key: String, entry: Dictionary) -> Texture2D:
	if textures.has(key):
		if key.begins_with("individual:"):
			_individual_order.erase(key)
			_individual_order.append(key)
		return textures[key]
	if key!=_species and not _queue.has(key):
		_entries[key] = entry
		_queue.append(key)
		set_process(true)
	return null

static func allele_reference(locus: String, allele_id: String) -> Dictionary:
	if not LociCodex.has_allele(locus,allele_id): return {}
	var host := ""
	for sid in SpeciesCodex.ids():
		if SpeciesCodex.get_def(sid).get("gene_template",[]).has(locus):
			host = str(sid)
			break
	if host.is_empty(): return {}
	var traits := {}
	var note := "常见基底"
	var target := LociCodex.render_of(locus,allele_id)
	# Pattern modifiers need visible pigment. Choose the most common light
	# base and marked pattern from definitions, rather than new art or alleles.
	if target.has("patches") or target.has("scatter") or target.has("head_spot"):
		var best_weight := -1.0
		for allele in LociCodex.get_locus("base_color").get("alleles",[]):
			var color := Color(str(allele.get("render",{}).get("body","#000000")))
			if minf(color.r,minf(color.g,color.b))>0.85 and float(allele.get("rarity_weight",0))>best_weight:
				traits["base_color"] = str(allele.id)
				best_weight = float(allele.rarity_weight)
		note = "浅色基底示例"
		if target.has("scatter") or target.has("head_spot"):
			best_weight = -1.0
			for allele in LociCodex.get_locus("pattern").get("alleles",[]):
				if not allele.get("render",{}).get("patches",[]).is_empty() and float(allele.get("rarity_weight",0))>best_weight:
					traits["pattern"] = str(allele.id)
					best_weight = float(allele.rarity_weight)
			note = "斑纹基底示例"
	traits[locus] = allele_id
	return {"species_id":host,"traits":traits,"note":note}

static func make_allele_view(locus: String, allele_id: String) -> KoiView:
	var reference := allele_reference(locus,allele_id)
	if reference.is_empty(): return null
	return make_view(str(reference.species_id),reference.traits,"allele-reference:"+str(reference.species_id))

static func make_view(species_id: String, overrides: Dictionary = {}, identity: String = "") -> KoiView:
	# Static pose needs no random movement state. The same phenotype, growth,
	# skin snapshot and mesh builders used by FishSchool supply its appearance.
	var v := KoiView.new()
	v.ind_id = hash("species-portrait:"+species_id if identity.is_empty() else identity)
	v.configure_species(species_id)
	var layer := str(SpeciesCodex.get_def(species_id).get("layer","mid"))
	v.depth = float(FishSchool.LAYER_DEPTH.get(layer,0.55))
	v.pos = Vector2(650,256)
	v.heading = 0.0
	v.body_angle = 0.0
	v.swim_cycle = 0.25
	v._wave_env_k = 0.0
	for i in KoiView.NUM_SEGMENTS: v.segments.append({"p":v.pos,"ja":0.0})
	var traits := {}
	for lid in LociCodex.locus_ids(): traits[lid] = LociCodex.wild_type(lid)
	traits.merge(overrides,true)
	v.set_phenotype(traits)
	v.apply_growth(1.0)
	v._layout_segments()
	return v

func _process(_delta: float) -> void:
	if _drawing: return
	if _task>=0:
		if not WorkerThreadPool.is_task_completed(_task): return
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		if _job.image==null:
			push_error("Catalog portrait skin failed: "+_species)
			_finish()
			return
		_draw_mesh(ImageTexture.create_from_image(_job.image))
		_job = null
		return
	if _species.is_empty():
		if _queue.is_empty():
			set_process(false)
			return
		_species = _queue.pop_front()
		var entry: Dictionary = _entries[_species]
		if entry.kind=="decoration":
			_new_viewport()
			var decoration := DecorationLayer.new()
			_viewport.add_child(decoration)
			decoration.setup_portrait(str(entry.id),Vector2(650,256))
			decoration.scale = Vector2.ONE*2.0
			# Scaling the draw node also scales its local origin.
			decoration.position = Vector2(-650,-256)
			_start_capture()
			return
		if entry.kind=="individual":
			_view = make_view(str(entry.id), entry.traits, str(entry.identity))
		elif entry.kind=="allele":
			var reference: Dictionary = entry.reference
			_view = make_view(str(reference.species_id),reference.traits,"allele-reference:"+str(reference.species_id))
		else:
			_view = make_view(str(entry.id))
		if _view.morphology=="fish":
			_job = KoiSkin.BakeJob.new()
			_job.description = KoiSkin.snapshot(_view)
			_task = WorkerThreadPool.add_task(_job.run,false,"Bake catalog portrait")
		else:
			_draw_mesh(null)

func _new_viewport() -> void:
	_viewport = SubViewport.new()
	_viewport.size = CAPTURE_SIZE
	_viewport.transparent_bg = true
	_viewport.disable_3d = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_viewport)

func _draw_mesh(skin: ImageTexture) -> void:
	_new_viewport()
	_view.mesh = KoiMesh.new() if _view.morphology=="fish" else ShellMesh.new()
	_viewport.add_child(_view.mesh)
	_view.mesh.rebuild(_view,skin)
	# Each species keeps its pond appearance; portraits omit the bed shadow so
	# the transparent crop follows the animal rather than an offset silhouette.
	if _view.mesh is ShellMesh:
		(_view.mesh as ShellMesh).shadow_art.hide()
		_view.mesh.scale *= 2.0
	else:
		_view.mesh.shadow_node.hide()
		_view.mesh.scale = Vector2.ONE*2.0
	_start_capture()

func _start_capture() -> void:
	_drawing = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	RenderingServer.frame_post_draw.connect(_capture,CONNECT_ONE_SHOT)

func _capture() -> void:
	var image := _viewport.get_texture().get_image()
	var bounds := image.get_used_rect()
	if bounds.has_area():
		source_bounds[_species] = bounds
		var crop := bounds.grow(3)
		var entry: Dictionary = _entries[_species]
		if entry.kind=="allele":
			# One camera for each reference species: giant bodies and long tails
			# remain larger instead of being normalized back to the same size.
			var baseline := make_view(str(entry.reference.species_id))
			if baseline.morphology=="fish":
				var length := baseline.body_length()*2.0
				crop = Rect2i(Vector2i(baseline.pos-Vector2(length*1.4,length*0.42)),Vector2i(length*1.52,length*0.84))
			else:
				crop = Rect2i(560,179,180,154)
		var cropped := image.get_region(crop.intersection(Rect2i(Vector2i.ZERO,CAPTURE_SIZE)))
		var factor := minf(float(PORTRAIT_SIZE.x-24)/cropped.get_width(),float(PORTRAIT_SIZE.y-24)/cropped.get_height())
		cropped.resize(maxi(1,roundi(cropped.get_width()*factor)),maxi(1,roundi(cropped.get_height()*factor)),Image.INTERPOLATE_LANCZOS)
		var portrait := Image.create(PORTRAIT_SIZE.x,PORTRAIT_SIZE.y,false,Image.FORMAT_RGBA8)
		portrait.fill(Color.TRANSPARENT)
		portrait.blit_rect(cropped,Rect2i(Vector2i.ZERO,cropped.get_size()),(PORTRAIT_SIZE-cropped.get_size())/2)
		portrait.generate_mipmaps()
		var texture := ImageTexture.create_from_image(portrait)
		textures[_species] = texture
		if _species.begins_with("individual:"):
			_individual_order.append(_species)
			while _individual_order.size() > 96:
				var oldest: String = _individual_order.pop_front()
				textures.erase(oldest)
				source_bounds.erase(oldest)
		render_count += 1
		portrait_ready.emit(_species,texture)
	else:
		push_error("Catalog portrait has no visible geometry: "+_species)
	_finish()

func _finish() -> void:
	if is_instance_valid(_viewport): _viewport.queue_free()
	_viewport = null
	_view = null
	_job = null
	_entries.erase(_species)
	_species = ""
	_drawing = false

func is_idle() -> bool:
	return _queue.is_empty() and _species.is_empty() and _task<0 and not _drawing

func _exit_tree() -> void:
	if _task>=0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
