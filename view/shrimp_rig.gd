class_name ShrimpRig
extends Node2D

var pieces: Array[CanvasItem] = []
var legs: Array[Dictionary] = []
var abdomen: Array[Sprite2D] = []
var antennae: Array[Line2D] = []
var head: Sprite2D
var fan: Sprite2D
var _clock := 0.0
var _previous := Vector2.ZERO
var _scale_before := 0.0
var _initialized := false
var _group := 0
var joint_gap := 0.0
var dorsal: Line2D
var thorax: Node2D
var torso_pose := Transform2D.IDENTITY
var _stride_phase := 0.0
var _activity := 0.0
var _torso_offset := Vector2.ZERO
var _torso_angle := 0.0
var _turn_follow := 0.0
var _previous_rotation := 0.0
var _escape_amount := 0.0
var _was_escape := false
var _trail: Array[Vector2] = []
var swimmerets: Array[Line2D] = []
var eyes: Array[Line2D] = []
var paddle_tips: Array[Line2D] = []
var _swim_before := 0.0

func sprite(tex: CanvasTexture, span: float, mat: ShaderMaterial) -> Sprite2D:
	var p := Sprite2D.new()
	p.texture = tex
	p.scale = Vector2.ONE*span/256.0
	p.material = mat
	p.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	add_child(p)
	pieces.append(p)
	return p

func line(width: float, mat: ShaderMaterial, col: Color) -> Line2D:
	var p := Line2D.new()
	p.width = width
	p.antialiased = true
	p.default_color = col
	p.material = mat
	p.begin_cap_mode = Line2D.LINE_CAP_ROUND
	p.end_cap_mode = Line2D.LINE_CAP_ROUND
	add_child(p)
	pieces.append(p)
	return p

func build(textures: Dictionary, mat: ShaderMaterial, detail: ShaderMaterial, color: Color) -> void:
	# Front two pairs gather food; rear three pairs support the walking body.
	for side in [-1,1]:
		for i in 5:
			var hip := Vector2(10-i*3.5,side*3.0)
			var rest := hip+Vector2(-2.0,side*(7.2+(i-2)*0.35))
			legs.append({"hip":hip,"rest":rest,"side":float(side),"index":i,
				"line":line(0.48,detail,color.lightened(0.18)),"anchor":Vector2.ZERO,
				"foot":Vector2.ZERO,"swing":false,"t":0.0,"from":Vector2.ZERO,
				"to":Vector2.ZERO,"group":(i+(1 if side==1 else 0))%2})
	thorax = Node2D.new()
	thorax.z_index = 2
	add_child(thorax)
	for side in [-1,1]:
		antennae.append(line(0.30,detail,color.lightened(0.32)))
		antennae.append(line(0.25,detail,color.lightened(0.24)))
	for feeler in antennae: feeler.reparent(thorax)
	for i in 10:
		swimmerets.append(line(0.32,detail,color.lightened(0.12)))
		paddle_tips.append(line(0.62,detail,color.lightened(0.16)))
	for i in 6:
		var p := sprite(textures.segment,12,mat)
		p.self_modulate = color
		abdomen.append(p)
	fan = sprite(textures.fan,20,mat)
	fan.self_modulate = color.lightened(0.08)
	head = sprite(textures.head,40,mat)
	head.reparent(thorax)
	head.self_modulate = color
	# Opaque eyes and a faint dorsal organ give the translucent cuticle depth.
	for side in [-1,1]:
		var eye := line(1.65,detail,Color("20352a"))
		eye.reparent(thorax)
		eye.points = PackedVector2Array([Vector2(12.3,side*3.1),Vector2(13.1,side*3.1)])
		eyes.append(eye)
	dorsal = line(0.75,detail,color.darkened(0.28))
	dorsal.reparent(thorax)
	dorsal.points = PackedVector2Array([Vector2(-4,0),Vector2(6,0)])
	reset_contacts()

func tint(color: Color) -> void:
	head.self_modulate = color
	fan.self_modulate = color.lightened(0.08)
	for p in abdomen: p.self_modulate = color
	for leg in legs: (leg.line as Line2D).default_color = color.lightened(0.18)
	for i in antennae.size(): antennae[i].default_color = color.lightened(0.32 if i%2==0 else 0.24)
	for p in swimmerets: p.default_color = color.lightened(0.12)
	for p in paddle_tips: p.default_color = color.lightened(0.16)
	dorsal.default_color = color.darkened(0.28)

func reset_contacts() -> void:
	for leg in legs:
		leg.anchor = to_global(leg.rest)
		leg.foot = leg.anchor
		leg.swing = false
	_previous = global_position
	_scale_before = absf(global_scale.x)
	_previous_rotation = global_rotation
	_initialized = true
	_reset_trail()

func _reset_trail() -> void:
	_trail.clear()
	for i in 45: _trail.append(to_global(Vector2(-5-i,0)))

func _trail_at(distance: float, start: Vector2) -> Vector2:
	var remaining := distance*maxf(absf(global_scale.x),0.01)
	var previous := start
	for point in _trail:
		var length := previous.distance_to(point)
		if length>0.0001:
			if remaining<=length: return to_local(previous.lerp(point,remaining/length))
			remaining -= length
		previous = point
	return to_local(previous)

static func _ease_step(t: float) -> float:
	return t*t*t*(10.0+t*(-15.0+6.0*t))

func advance(v: KoiView, dt: float) -> void:
	_clock += dt
	var animal_scale := maxf(absf(global_scale.x),0.01)
	var displacement := global_position-_previous
	if not _initialized or displacement.length()>20*animal_scale or not is_equal_approx(animal_scale,_scale_before):
		reset_contacts()
		displacement = Vector2.ZERO
	var local_speed := displacement.length()/animal_scale/maxf(dt,0.001)
	_activity = lerpf(_activity,clampf(local_speed/2.5,0.0,1.0),1.0-exp(-dt*6.0))
	if v.shrimp_escape<=0.01: _stride_phase += displacement.length()/animal_scale*TAU/5.4
	var yaw := angle_difference(_previous_rotation,global_rotation)/maxf(dt,0.001)
	_turn_follow = lerpf(_turn_follow,clampf(yaw,-1.0,1.0),1.0-exp(-dt*5.0))
	_escape_amount = lerpf(_escape_amount,v.shrimp_escape,1.0-exp(-dt*28.0))
	var escape := _escape_amount
	var swimming := v.shrimp_swim
	var paddling := swimming if v.last_behavior=="swim" else 0.0
	if _swim_before>0.01 and swimming<=0.01:
		for leg in legs:
			leg.anchor = to_global(torso_pose*Vector2(leg.rest))
			leg.foot = leg.anchor
			leg.swing = false
	_swim_before = swimming
	var forage := v.last_behavior=="forage"
	# A supported weight shift moves the thorax, its hips, eyes and antennae
	# together. The stance feet remain fixed while both limb joints respond.
	var offset := Vector2(sin(_stride_phase)*0.32,sin(_stride_phase*2.0+0.4)*0.22)*_activity*(1.0-escape)*(1.0-swimming)
	var body_turn := sin(_stride_phase+0.5)*0.027*_activity*(1.0-swimming)-_turn_follow*0.055
	if forage: body_turn += sin(_clock*2.2)*0.010
	_torso_offset = _torso_offset.lerp(offset,1.0-exp(-dt*12.0))
	_torso_angle = lerp_angle(_torso_angle,body_turn,1.0-exp(-dt*10.0))
	torso_pose = Transform2D(_torso_angle,_torso_offset)
	thorax.transform = torso_pose
	var joint := torso_pose*Vector2(-5,0)
	var front_world := to_global(joint)
	if escape<=0.02:
		if _was_escape:
			_reset_trail()
			_was_escape = false
		if _trail.is_empty() or front_world.distance_to(_trail[0])>0.28*animal_scale:
			_trail.push_front(front_world)
			if _trail.size()>240: _trail.pop_back()
	else: _was_escape = true
	var angle := _torso_angle
	joint_gap = 0.0
	for i in abdomen.size():
		var p := abdomen[i]
		var length := 4.0
		if escape>0.02:
			# Tail flexion is in the body's vertical plane: from above it
			# foreshortens and folds under the thorax, rather than waving sideways.
			var projection := cos((i+0.5)*0.43*escape)
			length *= maxf(0.015,absf(projection))
			angle = _torso_angle+(PI if projection<0.0 else 0.0)
		else:
			var trail_point := _trail_at(float(i+1)*4.0,front_world)
			var desired := (joint-trail_point).angle()
			angle = rotate_toward(angle,desired,0.16)
			# A shallow sagittal arch shortens the overhead projection. Each
			# plate still joins its neighbour; the abdomen does not wag like a fish.
			var pitch := swimming*(float(i)/5.0)*(0.28+0.06*sin(v.shrimp_paddle_phase*0.5-float(i)*0.3))
			length *= cos(pitch)
		p.position = joint
		p.rotation = angle
		p.scale = Vector2(12.0*length/4.0,12.0*(1.0-i*0.075))/256.0
		var end := joint+Vector2(-length,0).rotated(angle)
		if i>0:
			var previous := abdomen[i-1]
			var expected := previous.position+Vector2(-4.0*previous.scale.x*256.0/12.0,0).rotated(previous.rotation)
			joint_gap = maxf(joint_gap,expected.distance_to(joint))
		if i<5:
			for side_index in 2:
				var side := -1.0 if side_index==0 else 1.0
				var swimmer := swimmerets[i*2+side_index]
				# Posterior pairs lead; left/right paddles beat together. The
				# broad power stroke sweeps aft, the recovery folds underneath.
				var phase := fposmod(v.shrimp_paddle_phase+float(i)*0.85,TAU)/TAU
				var power := phase<0.58
				var t := phase/0.58 if power else (phase-0.58)/0.42
				var sweep := lerpf(2.4,-2.5,_ease_step(t)) if power else lerpf(-2.5,2.4,_ease_step(t))
				var spread := 0.65+2.05*pow(sin(PI*t),2.0) if power else 0.65
				var idle := sin(_clock*1.7-i*0.70)
				var base := joint+Vector2(-length*0.5,side*(2.5-i*0.15)).rotated(angle)
				var ray := Vector2(lerpf(-0.7+idle*0.4,sweep,paddling),side*lerpf(1.0,spread,paddling))*(1.0-escape*0.8)
				var tip := base+ray.rotated(angle)
				swimmer.points = PackedVector2Array([base,base+Vector2(ray.x*0.35,ray.y*0.60).rotated(angle),tip])
				paddle_tips[i*2+side_index].points = PackedVector2Array([tip+Vector2(-0.6,-side*0.4).rotated(angle),tip,tip+Vector2(0.5,side*0.35).rotated(angle)])
				paddle_tips[i*2+side_index].modulate.a = paddling*0.70*(1.0-escape)
		joint = end
	fan.position = joint
	fan.rotation = angle
	# The fan opens to brake / steer, while vertical flexion foreshortens it.
	var fan_spread := lerpf(1.0,0.92+0.08*sin(v.shrimp_paddle_phase*0.5-0.7),paddling)
	fan_spread = lerpf(fan_spread,1.15,escape)
	fan.scale = Vector2(20*(1.0-escape*0.55),20*fan_spread)/256.0
	for i in antennae.size():
		var side := -1.0 if i<2 else 1.0
		var long_feeler := i%2==0
		var scan := sin(_clock*(0.7+i*0.09)+i*1.9)*0.08
		var base := Vector2(13,side*2.0)
		var points := PackedVector2Array()
		for j in 13:
			var t := j/12.0
			var flow := paddling*clampf(local_speed/25.0,0.0,1.0)
			var x := t*(25 if long_feeler else 14)-flow*t*t*4.0
			var y := side*(t*t*(13 if long_feeler else 6)+flow*t*t*2.0)+sin(t*PI)*scan*9.0
			points.append(base+Vector2(x,y)*(1.0-escape*0.30))
		antennae[i].points = points
	var swinging := false
	for leg in legs: swinging = swinging or bool(leg.swing)
	if escape<=0.01 and swimming<=0.01 and not swinging:
		var needs_step := false
		for leg in legs:
			if int(leg.index)<2 or int(leg.group)!=_group: continue
			if to_global(leg.rest).distance_to(leg.anchor)>1.35*animal_scale: needs_step = true
		if needs_step:
			for leg in legs:
				if int(leg.index)<2 or int(leg.group)!=_group: continue
				leg.swing = true
				leg.t = -float(int(leg.index)-2)*0.08
				leg.from = leg.anchor
				leg.to = to_global(leg.rest)+displacement.normalized()*1.35*animal_scale
			_group = 1-_group
	for leg in legs:
		var hip: Vector2 = torso_pose*Vector2(leg.hip)
		var side: float = leg.side
		var toe: Vector2
		var tuck := maxf(swimming,escape)
		if tuck>0.01:
			# Ordinary swimming leaves trailing fine legs visible below the
			# thorax; a tailflip draws them much closer to the body.
			var trailing := Vector2(-5.6,side*2.7)
			var folded := Vector2(-4.1,side*0.9)
			var tucked := hip+trailing.lerp(folded,escape)+Vector2(sin(_clock*1.4+float(leg.index))*0.18,0)
			toe = (torso_pose*Vector2(leg.rest)).lerp(tucked,_ease_step(tuck))
			leg.anchor = to_global(leg.rest)
			leg.swing = false
		elif int(leg.index)<2:
			var phase := _clock*(5.8 if forage else 2.2)+float(leg.index)*1.8+side
			toe = torso_pose*(Vector2(leg.hip)+Vector2(3.0+sin(phase)*1.7,side*(3.5+cos(phase)*1.1)))
		elif escape>0.01:
			toe = (torso_pose*Vector2(leg.rest)).lerp(hip+Vector2(-2,side*2.3),_ease_step(escape))
			leg.anchor = to_global(leg.rest)
			leg.swing = false
		else:
			if leg.swing:
				leg.t = minf(1.0,float(leg.t)+dt/0.24)
				var t := maxf(0.0,float(leg.t))
				leg.foot = Vector2(leg.from).lerp(leg.to,_ease_step(t))
				var lift := 64.0*pow(t*(1.0-t),3.0)
				leg.foot += (to_global(hip)-Vector2(leg.foot)).normalized()*lift*0.65*animal_scale
				if t>=1:
					leg.anchor = leg.to
					leg.swing = false
			else: leg.foot = leg.anchor
			toe = to_local(leg.foot)
		var ray := toe-hip
		var distance := clampf(ray.length(),1.01,10.99)
		var direction := ray.normalized()
		var bend := acos(clampf((25+distance*distance-36)/(10*distance),-1.0,1.0))
		var knee := hip+direction.rotated(-side*bend)*5.0
		toe = hip+direction*distance
		# Swimming folds these limbs vertically under the carapace, so their
		# overhead projection shortens instead of showing upright walking knees.
		var swim_knee := Vector2(-2.0,side*1.4).lerp(Vector2(-1.7,side*0.35),escape)
		knee = knee.lerp(hip+swim_knee,_ease_step(tuck))
		(leg.line as Line2D).points = PackedVector2Array([hip,knee,toe])
		leg.foot = to_global(toe)
	_previous = global_position
	_scale_before = animal_scale
	_previous_rotation = global_rotation

func copy_pose(other: ShrimpRig) -> void:
	thorax.transform = other.thorax.transform
	for i in pieces.size():
		pieces[i].transform = other.pieces[i].transform
		pieces[i].modulate = other.pieces[i].modulate
		if pieces[i] is Line2D: (pieces[i] as Line2D).points = (other.pieces[i] as Line2D).points
