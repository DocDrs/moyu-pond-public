class_name ShellMesh
extends KoiMesh

## 俯视 albedo + normal 图集与持久 Sprite2D。
## 螃蟹使用刚性关节与世界坐标落脚点；螺的壳和软体分离。
const SHELL_SHADER = preload("res://view/shell_life.gdshader")
const CRAB_RIG = preload("res://view/crab_rig.gd")
const SHRIMP_RIG = preload("res://view/shrimp_rig.gd")
const MUSSEL_RIG = preload("res://view/mussel_rig.gd")
const DETAIL_SHADER = preload("res://view/bottom_detail.gdshader")
static var _textures: Dictionary = {}
var art: Node2D
var shadow_art: Node2D
var body_parts: Array[Node2D] = []
var shadow_parts: Array[Node2D] = []
var crab_rig: CrabRig
var crab_shadow: CrabRig
var shrimp_rig: ShrimpRig
var shrimp_shadow: ShrimpRig
var mussel_rig: MusselRig
var mussel_shadow: MusselRig
var detail_material: ShaderMaterial
var detail_shadow_material: ShaderMaterial
var _species := ""
var _variant := "std"
var _withdrawal := 0.0
var _pose_time := 0
var _sensory_time := 0.0
var _shell_span := 48.0
var _shell_attachment := Vector2(128,128)
var _foot_attachment := Vector2(84,128)
var _aperture_body := false
var _foot_span := Vector2(70,74)
var _shell_turn_limit := 0.45

static func _texture(key: String) -> CanvasTexture:
	if not _textures.has(key):
		var tex := CanvasTexture.new()
		tex.diffuse_texture = load("res://assets/bottom_life/%s_albedo.png" % key)
		tex.normal_texture = load("res://assets/bottom_life/%s_normal.png" % ("crab_ink_std" if key=="crab_rig" else key))
		_textures[key] = tex
	return _textures[key]

func _part(parent: Node2D, key: String, span: float, offset: Vector2, mat: ShaderMaterial) -> Sprite2D:
	var sprite := Sprite2D.new()
	sprite.texture = _texture(key)
	sprite.scale = Vector2.ONE * span / 256.0
	sprite.position = offset
	sprite.material = mat
	sprite.set_instance_shader_parameter("motion_part", 2 if key == "snail_foot" else 3 if key == "snail_tentacles" else 0)
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	parent.add_child(sprite)
	return sprite

func rebuild(v: KoiView, _prepared_skin: ImageTexture = null) -> void:
	if art == null:
		_species = v.morphology
		_aperture_body = bool(v.render_profile.get("aperture_body",false))
		var foot_span: Array = v.render_profile.get("foot_span",[70,74])
		_foot_span = Vector2(foot_span[0],foot_span[1])
		_shell_turn_limit = float(v.render_profile.get("shell_turn_limit",0.45))
		shadow_art = Node2D.new()
		add_child(shadow_art)
		art = Node2D.new()
		add_child(art)
		body_material = ShaderMaterial.new()
		body_material.shader = SHELL_SHADER
		shadow_material = ShaderMaterial.new()
		shadow_material.shader = SHELL_SHADER
		shadow_material.set_shader_parameter("shadow_pass", true)
		if _species in ["shrimp","mussel"]:
			detail_material = ShaderMaterial.new()
			detail_material.shader = DETAIL_SHADER
			detail_shadow_material = ShaderMaterial.new()
			detail_shadow_material.shader = DETAIL_SHADER
			detail_shadow_material.set_shader_parameter("shadow_pass",true)
		for shadow in [false, true]:
			var parent := shadow_art if shadow else art
			var mat := shadow_material if shadow else body_material
			var parts: Array[Node2D] = []
			if _species == "crab":
				var rig := CRAB_RIG.new()
				parent.add_child(rig)
				rig.build(_texture("crab_rig"),mat,v.render_profile)
				for piece in rig.pieces: parts.append(piece)
				if shadow: crab_shadow = rig
				else: crab_rig = rig
			elif _species == "shrimp":
				var rig := SHRIMP_RIG.new()
				parent.add_child(rig)
				rig.build({"head":_texture("shrimp_head"),"segment":_texture("shrimp_segment"),"fan":_texture("shrimp_fan")},mat,detail_shadow_material if shadow else detail_material,v.body_col)
				if shadow: shrimp_shadow = rig
				else: shrimp_rig = rig
			elif _species == "mussel":
				var rig := MUSSEL_RIG.new()
				parent.add_child(rig)
				rig.build(_texture("mussel_valve"),mat,detail_shadow_material if shadow else detail_material,v.body_col)
				if shadow: mussel_shadow = rig
				else: mussel_rig = rig
			else:
				parts.append(_part(parent,"snail_foot",70.0,Vector2(5,0),mat))
				parts.append(_part(parent,"snail_tentacles",70.0,Vector2(5,0),mat))
				_shell_span = float(v.render_profile.get("shell_span",48.0))
				var shell_point: Array = v.render_profile.get("shell_attachment",[128,128])
				var foot_point: Array = v.render_profile.get("foot_attachment",[84,128])
				_shell_attachment = Vector2(shell_point[0],shell_point[1])
				_foot_attachment = Vector2(foot_point[0],foot_point[1])
				var shell := _part(parent,str(v.render_profile.get("shell_texture","snail_shell")),_shell_span,Vector2.ZERO,mat)
				# Texture-space aperture, not the image centre, is the shell's pivot.
				shell.offset = Vector2(128,128) - _shell_attachment
				parts.append(shell)
			if shadow: shadow_parts = parts
			else: body_parts = parts
	_variant = "fan" if bool(v.shape.get("claw_fan", false)) else "grand" if float(v.shape.get("claw",1.0)) > 1.2 else "std"
	for parts in [body_parts, shadow_parts]:
		for part in parts:
			part.self_modulate = v.body_col
		if _species == "snail":
			parts[0].self_modulate = v.body_col.darkened(0.22)
			parts[1].self_modulate = v.body_col.darkened(0.12)
	if _species=="shrimp":
		shrimp_rig.tint(v.body_col)
		shrimp_shadow.tint(v.body_col)
	elif _species=="mussel":
		mussel_rig.tint(v.body_col)
		mussel_shadow.tint(v.body_col)
	body_material.set_shader_parameter("pond_crab", _species == "crab")
	body_material.set_shader_parameter("crab_pattern",int(v.render_profile.get("crab_pattern",0)))
	body_material.set_shader_parameter("depth", v.depth)
	update_pose(v)

func update_pose(v: KoiView) -> void:
	var now := Time.get_ticks_usec()
	var dt := minf(float(now - _pose_time) / 1000000.0,0.1) if _pose_time > 0 else 0.0
	_pose_time = now
	advance_pose(v,dt)

func advance_pose(v: KoiView, dt: float) -> void:
	position = v.pos
	rotation = v.heading
	scale = Vector2.ONE * v.size_mul
	_sensory_time += dt
	for mat in [body_material, shadow_material]:
		mat.set_shader_parameter("gait_phase", v.swim_cycle)
		mat.set_shader_parameter("sensory_time",_sensory_time)
	if _species == "crab":
		crab_rig.update_contacts(dt,_variant)
		crab_shadow.copy_pose(crab_rig)
		return
	if _species in ["shrimp","mussel"]:
		for parameter in ["ambient_light","direct_light","sun_color","moon_light","moon_color","shadow_direction","shadow_stretch"]:
			var value: Variant = body_material.get_shader_parameter(parameter)
			if value!=null: detail_material.set_shader_parameter(parameter,value)
			value = shadow_material.get_shader_parameter(parameter)
			if value!=null: detail_shadow_material.set_shader_parameter(parameter,value)
		if _species=="shrimp":
			# A separated, softer bed shadow makes takeoff legible in a top view.
			shadow_art.position = Vector2(0.53,0.85)*v.shrimp_swim*3.5
			shadow_art.modulate.a = 1.0-v.shrimp_swim*0.25
			body_material.set_shader_parameter("depth",minf(0.98,v.depth+v.shrimp_swim*0.08))
			shrimp_rig.advance(v,dt)
			shrimp_shadow.copy_pose(shrimp_rig)
		else:
			mussel_rig.advance(v,dt)
			mussel_shadow.copy_pose(mussel_rig)
		return
	# Withdrawal eases in independently of distance while a frightened snail rests.
	var target := 1.0 if v.last_behavior == "withdraw" else 0.0
	_withdrawal = move_toward(_withdrawal,target,dt * (2.8 if target>0.0 else 0.9))
	for parts in [body_parts, shadow_parts]:
		var foot: Sprite2D = parts[0]
		if _aperture_body:
			_pose_aperture_body(parts,v)
			continue
		foot.scale = Vector2(70.0*(1.0-_withdrawal*0.13),74.0)/256.0
		var head_extension := sin(v.swim_cycle) * 0.25 - _withdrawal * 3.0
		foot.position.x = 5.0 + head_extension
		var feelers: Sprite2D = parts[1]
		var extent := 1.0 - _withdrawal * 0.9
		feelers.scale.x = 70.0 / 256.0 * extent
		feelers.position.x = 5.0 + head_extension + (1.0 - extent) * 18.0
		feelers.self_modulate.a = 1.0 - _withdrawal*0.7
		var shell: Sprite2D = parts[2]
		# Keep the aperture embedded in the foot as it extends or withdraws.
		shell.position = foot.position + (_foot_attachment-Vector2(128,128))*foot.scale
		shell.rotation = clampf(angle_difference(v.heading,v.body_angle)*0.7,-_shell_turn_limit,_shell_turn_limit)

func _pose_aperture_body(parts: Array[Node2D], v: KoiView) -> void:
	var foot := parts[0] as Sprite2D
	var feelers := parts[1] as Sprite2D
	var shell := parts[2] as Sprite2D
	# A short head/foot emerges from under the last whorl; no exposed slug tail
	# runs the full length of the spire. Retraction happens inside a stable shell.
	var opening := Vector2(9,0)
	var extension := (1.0-_withdrawal*0.85)*(1.0+sin(v.swim_cycle)*0.015)
	foot.scale = _foot_span*Vector2(extension,1.0-_withdrawal*0.25)/256.0
	foot.position = opening-(_foot_attachment-Vector2(128,128))*foot.scale
	feelers.offset = Vector2(-57,0)
	feelers.position = foot.position+Vector2(57,0)*foot.scale
	feelers.scale = Vector2(38.0*(1.0-_withdrawal*0.95),_foot_span.y*(1.0-_withdrawal*0.7))/256.0
	feelers.self_modulate.a = 1.0-_withdrawal
	shell.position = opening
	shell.rotation = clampf(angle_difference(v.heading,v.body_angle)*0.3,-_shell_turn_limit,_shell_turn_limit)
