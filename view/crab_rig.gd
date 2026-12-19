class_name CrabRig
extends Node2D

## Painted cutouts on rigid two-link legs. Stance toes are stored in world space.
## Only airborne legs change their ground contact; shell pixels never deform.
const UNIT := 76.666667 / 1280.0
const STEP_REACH := 1.8
const LEG_DATA := [
	[[400,490],[190,366],[53,520], [425,518,363,465,300,442,226,382,197,361,155,385,90,433,45,542,48,457,79,404,140,351,194,330,252,341,322,399,392,446]],
	[[414,434],[258,233],[83,265], [441,453,364,411,318,347,284,285,249,257,201,229,138,237,76,273,96,237,148,201,240,171,294,195,345,256,382,333,419,390]],
	[[486,375],[353,157],[516,60], [509,405,458,375,414,331,375,273,343,225,314,192,308,150,334,112,397,84,498,54,545,54,460,88,400,126,366,157,379,202,411,249,464,290,506,350]],
	[[560,364],[505,261],[769,144], [598,389,529,375,502,333,471,287,465,247,483,200,517,159,590,138,657,122,706,114,782,147,744,155,698,151,638,172,581,192,553,233,537,258,560,301,594,348]],
	[[400,794],[207,895],[53,738], [423,760,371,774,322,813,266,853,216,886,177,878,126,852,82,813,50,728,43,773,62,851,116,888,172,922,223,930,291,891,355,842,419,803]],
	[[441,854],[244,1015],[82,983], [465,824,410,842,373,884,328,929,275,973,232,997,182,1008,131,997,72,963,87,1005,146,1035,206,1053,259,1036,303,1000,362,958,422,899,468,867]],
	[[501,882],[417,1083],[513,1198], [520,851,462,879,429,925,405,983,383,1047,388,1100,423,1144,467,1186,533,1210,498,1166,467,1126,447,1084,454,1032,470,993,499,939,532,893]],
	[[567,905],[547,1045],[815,1188], [582,868,534,896,506,958,493,1012,515,1068,567,1109,635,1138,709,1147,764,1161,825,1197,785,1135,741,1110,684,1084,628,1066,592,1018,585,977,605,924]],
]
const CLAWS := [
	[583,393,620,350,677,298,759,246,820,222,879,215,949,216,981,247,1051,275,1141,328,1219,427,1167,391,1100,360,1041,341,1000,341,1057,399,1120,434,1218,481,1244,492,1154,484,1067,463,1004,441,933,421,880,386,847,363,793,375,735,402,690,423],
	[596,881,653,872,724,860,790,863,843,881,888,837,953,794,1024,773,1104,739,1223,699,1197,741,1140,784,1099,811,1054,855,1144,833,1202,764,1225,735,1210,810,1176,865,1109,908,1062,938,1006,957,936,988,864,1011,794,994,729,965,665,945],
]
const BODY := [350,532,374,488,409,442,501,399,600,371,684,382,733,397,782,433,815,444,822,477,801,503,881,455,845,513,831,533,914,546,862,589,906,620,868,651,904,690,859,706,884,742,834,756,842,800,799,825,776,858,698,886,604,908,512,894,455,863,404,812,366,754,346,685,341,608]

var pieces: Array[Polygon2D] = []
var legs: Array[Dictionary] = []
var claws: Array[Polygon2D] = []
var claw_chains: Array[Dictionary] = []
var carapace: Polygon2D
var torso_pose := Transform2D.IDENTITY
var _stride_phase := 0.0
var _activity := 0.0
var _torso_offset := Vector2.ZERO
var _torso_angle := 0.0
var _turn_follow := 0.0
var _initialized := false
var _previous_position := Vector2.ZERO
var _previous_scale := 1.0
var _previous_rotation := 0.0
var _next_group := 0
var _clock := 0.0

static func point(a: Array) -> Vector2:
	return Vector2(float(a[0]), float(a[1]))

static func local_point(p: Vector2) -> Vector2:
	return (p - Vector2(640,640)) * UNIT

static func contour(data: Array) -> PackedVector2Array:
	var result := PackedVector2Array()
	for i in range(0,data.size(),2): result.append(Vector2(data[i],data[i+1]))
	return result

func _piece(outline: PackedVector2Array, pivot: Vector2, tex: CanvasTexture, mat: ShaderMaterial) -> Polygon2D:
	var p := Polygon2D.new()
	var vertices := PackedVector2Array()
	for xy in outline: vertices.append((xy-pivot)*UNIT)
	p.polygon = vertices
	p.uv = outline
	p.texture = tex
	p.material = mat
	p.position = local_point(pivot)
	p.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	p.set_instance_shader_parameter("motion_part",4)
	add_child(p)
	pieces.append(p)
	return p

static func _cut(outline: PackedVector2Array, pivot: Vector2, axis: Vector2, forward: bool) -> PackedVector2Array:
	var direction := axis.normalized()*(1.0 if forward else -1.0)
	var across := direction.orthogonal()*2000.0
	var edge := pivot-direction*5.0
	var halves := Geometry2D.intersect_polygons(outline,PackedVector2Array([edge+across,edge-across,edge+direction*2000.0-across,edge+direction*2000.0+across]))
	assert(halves.size()==1,"Invalid articulated claw cutout")
	return halves[0]

static func _ease(t: float) -> float:
	return t*t*t*(10.0+t*(-15.0+6.0*t))

static func _reshape_piece(piece: Polygon2D, basis: Vector2, length_scale: float, width_scale: float) -> void:
	var axis := basis.normalized()
	var across := axis.orthogonal()
	var vertices := piece.polygon
	for i in vertices.size():
		vertices[i] = axis*vertices[i].dot(axis)*length_scale+across*vertices[i].dot(across)*width_scale
	piece.polygon = vertices

func build(tex: CanvasTexture, mat: ShaderMaterial, profile: Dictionary = {}) -> void:
	var body_shape: Array = profile.get("body_scale",[1.0,1.0])
	var body_scale := Vector2(float(body_shape[0]),float(body_shape[1]))
	var leg_length := float(profile.get("leg_length",1.0))
	var leg_width := float(profile.get("leg_width",1.0))
	var claw_size := float(profile.get("claw_size",1.0))
	for i in LEG_DATA.size():
		var data: Array = LEG_DATA[i]
		var hip := point(data[0])
		var knee := point(data[1])
		var toe := point(data[2])
		var outline := contour(data[3])
		# Cut at the anatomical knee, with a small overlap over its dark joint.
		var axis := ((knee-hip).normalized()+(toe-knee).normalized()).normalized()
		var across := axis.orthogonal()*2000.0
		var upper_clip := PackedVector2Array([knee+axis*5.0+across,knee+axis*5.0-across,knee-axis*2000.0-across,knee-axis*2000.0+across])
		var lower_clip := PackedVector2Array([knee-axis*5.0+across,knee-axis*5.0-across,knee+axis*2000.0-across,knee+axis*2000.0+across])
		var upper_shape := Geometry2D.intersect_polygons(outline,upper_clip)
		var lower_shape := Geometry2D.intersect_polygons(outline,lower_clip)
		assert(upper_shape.size()==1 and lower_shape.size()==1,"Invalid crab limb cutout")
		var upper := _piece(upper_shape[0],hip,tex,mat)
		var lower := _piece(lower_shape[0],knee,tex,mat)
		_reshape_piece(upper,knee-hip,leg_length,leg_width)
		_reshape_piece(lower,toe-knee,leg_length,leg_width)
		var rig_hip := local_point(hip)*body_scale
		var rig_knee := rig_hip+(knee-hip)*UNIT*leg_length
		var rig_toe := rig_knee+(toe-knee)*UNIT*leg_length
		# Reserve extension on either side of the stance, rather than planting
		# the painted, nearly straight leg at its maximum reach.
		legs.append({"hip":rig_hip,"knee":rig_knee,"rest":rig_hip.lerp(rig_toe,0.84),
			"upper":upper,"lower":lower,"l1":hip.distance_to(knee)*UNIT*leg_length,"l2":knee.distance_to(toe)*UNIT*leg_length,
			"a1":(knee-hip).angle(),"a2":(toe-knee).angle(),"bend":signf((toe-hip).cross(knee-hip)),
			"group":(i+i/4)%2,"swing":false,"t":1.0,"anchor":Vector2.ZERO,"from":Vector2.ZERO,"to":Vector2.ZERO,"foot":Vector2.ZERO})
	for i in 2:
		var shoulder := Vector2(660,397) if i==0 else Vector2(669,900)
		var wrist := Vector2(866,320) if i==0 else Vector2(871,930)
		var jaw_root := Vector2(949,366) if i==0 else Vector2(1000,840)
		var outline := contour(CLAWS[i])
		var arm := _piece(_cut(outline,wrist,wrist-shoulder,false),shoulder,tex,mat)
		var hand_shape := _cut(outline,wrist,wrist-shoulder,true)
		var jaw_mask := contour([910,330,961,320,1008,343,1060,390,1250,500,1150,495,1055,471,994,450,928,424,890,386] if i==0 else [932,789,1270,661,1260,752,1110,836,1028,879,964,868])
		var palm_shapes := Geometry2D.clip_polygons(hand_shape,jaw_mask)
		var jaw_shapes := Geometry2D.intersect_polygons(hand_shape,jaw_mask)
		assert(not palm_shapes.is_empty() and not jaw_shapes.is_empty(),"Invalid crab pincer cutout")
		var palm_parts: Array[Polygon2D] = []
		var jaw_parts: Array[Polygon2D] = []
		for outline_part in palm_shapes: palm_parts.append(_piece(outline_part,wrist,tex,mat))
		for outline_part in jaw_shapes: jaw_parts.append(_piece(outline_part,jaw_root,tex,mat))
		var palm := palm_parts[0]
		var jaw := jaw_parts[0]
		_reshape_piece(arm,Vector2.RIGHT,claw_size,claw_size)
		for piece in palm_parts+jaw_parts: _reshape_piece(piece,Vector2.RIGHT,claw_size,claw_size)
		var rig_shoulder := local_point(shoulder)*body_scale
		var rig_wrist := rig_shoulder+(wrist-shoulder)*UNIT*claw_size
		var rig_jaw := rig_wrist+(jaw_root-wrist)*UNIT*claw_size
		claws.append(palm)
		claw_chains.append({"arm":arm,"palm":palm,"jaw":jaw,"palm_parts":palm_parts,"jaw_parts":jaw_parts,"shoulder":rig_shoulder,"wrist":rig_wrist,"jaw_root":rig_jaw,"arm_angle":0.0,"wrist_angle":0.0,"jaw_angle":0.0})
	carapace = _piece(contour(BODY),Vector2(640,640),tex,mat)
	_reshape_piece(carapace,Vector2.RIGHT,body_scale.x,body_scale.y)

func reset_contacts() -> void:
	for leg in legs:
		leg.anchor = to_global(leg.rest)
		leg.foot = leg.anchor
		leg.swing = false
		leg.t = 1.0
	_initialized = true
	_previous_position = global_position
	_previous_scale = global_scale.x
	_previous_rotation = global_rotation

func update_contacts(dt: float, variant: String) -> void:
	_clock += dt
	var displacement := global_position - _previous_position
	var animal_scale := maxf(absf(global_scale.x),0.01)
	if not _initialized or displacement.length() > 25.0*animal_scale or not is_equal_approx(_previous_scale,global_scale.x):
		reset_contacts()
		displacement = Vector2.ZERO
	var moving := displacement.length_squared() > 0.000001 or absf(angle_difference(_previous_rotation,global_rotation)) > 0.00001
	var local_speed := displacement.length()/animal_scale/maxf(dt,0.001)
	_activity = lerpf(_activity,clampf(local_speed/3.0,0.0,1.0),1.0-exp(-dt*6.0))
	_stride_phase += displacement.length()/animal_scale*TAU/(STEP_REACH*4.0)
	var yaw_speed := angle_difference(_previous_rotation,global_rotation)/maxf(dt,0.001)
	_turn_follow = lerpf(_turn_follow,clampf(yaw_speed,-1.0,1.0),1.0-exp(-dt*5.0))
	# A small weight transfer moves the thorax and every attached hip together.
	# IK is then solved from these moving hips to the unchanged ground contacts.
	var target_offset := Vector2(sin(_stride_phase)*0.50,sin(_stride_phase*2.0+0.5)*0.28)*_activity
	var target_angle := sin(_stride_phase+0.4)*0.025*_activity-_turn_follow*0.06
	_torso_offset = _torso_offset.lerp(target_offset,1.0-exp(-dt*12.0))
	_torso_angle = lerpf(_torso_angle,target_angle,1.0-exp(-dt*12.0))
	torso_pose = Transform2D(_torso_angle,_torso_offset)
	carapace.transform = torso_pose
	var direction := displacement.normalized()
	var swinging := false
	for leg in legs: swinging = swinging or bool(leg.swing)
	if moving and not swinging:
		var needs_step := false
		for leg in legs:
			if leg.group == _next_group and to_global(leg.rest).distance_to(leg.anchor) > STEP_REACH*animal_scale:
				needs_step = true
		if needs_step:
			for leg in legs:
				if leg.group != _next_group: continue
				leg.swing = true
				# Slightly stagger the four recovery legs instead of lifting as a block.
				leg.t = -float(legs.find(leg)%4)*0.07
				leg.from = leg.anchor
				leg.to = to_global(leg.rest) + direction*STEP_REACH*animal_scale
				leg.duration = clampf(STEP_REACH*animal_scale/maxf(displacement.length()/maxf(dt,0.001),1.0),0.10,0.32)
			_next_group = 1-_next_group
	for leg in legs:
		var foot_world: Vector2 = leg.anchor
		if leg.swing:
			leg.t = minf(1.0,float(leg.t)+dt/float(leg.duration))
			var t: float = maxf(0.0,leg.t)
			foot_world = Vector2(leg.from).lerp(leg.to,_ease(t))
			# Zero velocity AND acceleration at takeoff / touchdown remove the kick
			# caused by the former sine arc, whose endpoint velocity was nonzero.
			var lift := 64.0*pow(t*(1.0-t),3.0)
			foot_world += (to_global(torso_pose*Vector2(leg.hip))-foot_world).normalized()*lift*1.7*animal_scale
			if t >= 1.0:
				leg.anchor = leg.to
				leg.swing = false
		var hip: Vector2 = torso_pose*Vector2(leg.hip)
		var target := to_local(foot_world)
		var ray := target-hip
		var l1: float = leg.l1
		var l2: float = leg.l2
		var distance := clampf(ray.length(),absf(l1-l2)+0.01,l1+l2-0.01)
		var direction_local := ray.normalized()
		var angle := acos(clampf((l1*l1+distance*distance-l2*l2)/(2.0*l1*distance),-1.0,1.0))
		var knee := hip+direction_local.rotated(angle*float(leg.bend))*l1
		var toe := hip+direction_local*distance
		leg.upper.position = hip
		leg.upper.rotation = (knee-hip).angle()-float(leg.a1)
		leg.lower.position = knee
		leg.lower.rotation = (toe-knee).angle()-float(leg.a2)
		leg.foot = to_global(toe)
	for i in claw_chains.size():
		var chain: Dictionary = claw_chains[i]
		var side := -1.0 if i==0 else 1.0
		# The shoulder leads; the wrist follows with a delayed counter-swing.
		var arm_target := side*0.025+sin(_stride_phase-0.6+float(i)*1.7)*0.075*_activity + sin(_clock*0.73+float(i)*2.1)*0.026-_turn_follow*0.08
		var wrist_target := sin(_stride_phase-1.15+float(i)*1.7)*-0.085*_activity+sin(_clock*0.9+float(i)*1.6)*0.035
		var jaw_target := side*(0.018+0.027*(0.5+0.5*sin(_clock*1.05+float(i)*2.2)))
		chain.arm_angle = lerp_angle(chain.arm_angle,arm_target,1.0-exp(-dt*7.0))
		chain.wrist_angle = lerp_angle(chain.wrist_angle,wrist_target,1.0-exp(-dt*5.0))
		chain.jaw_angle = lerp_angle(chain.jaw_angle,jaw_target,1.0-exp(-dt*5.0))
		var growth := 1.17 if variant=="grand" else 1.10 if variant=="fan" else 1.0
		var proportions := Vector2(growth,growth*(1.16 if variant=="fan" else 1.0))
		var arm_pose := torso_pose*Transform2D(chain.arm_angle,proportions,0.0,chain.shoulder)
		var hand_pose := arm_pose*Transform2D(chain.wrist_angle,Vector2(chain.wrist)-Vector2(chain.shoulder))
		chain.arm.transform = arm_pose
		for piece in chain.palm_parts: piece.transform = hand_pose
		for piece in chain.jaw_parts: piece.transform = hand_pose*Transform2D(chain.jaw_angle,Vector2(chain.jaw_root)-Vector2(chain.wrist))
	_previous_position = global_position
	_previous_scale = global_scale.x
	_previous_rotation = global_rotation

func copy_pose(other: CrabRig) -> void:
	for i in pieces.size(): pieces[i].transform = other.pieces[i].transform
