class_name MusselRig
extends Node2D

var pieces: Array[CanvasItem] = []
var valves: Array[Sprite2D] = []
var siphons: Array[Line2D] = []
var openings: Array[Line2D] = []
var hinge: Line2D
var _clock := 0.0
var shell_gap := 0.0

func build(tex: CanvasTexture, mat: ShaderMaterial, detail: ShaderMaterial, color: Color) -> void:
	for side in [-1,1]:
		var p := Sprite2D.new()
		p.texture = tex
		p.scale = Vector2(48,side*48)/256.0
		p.self_modulate = color
		p.material = mat
		p.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		add_child(p)
		pieces.append(p)
		valves.append(p)
	# A short dorsal ligament behind the paired umbos, not an exposed mouth.
	hinge = Line2D.new()
	hinge.points = PackedVector2Array([Vector2(-5.8,0),Vector2(3.0,0),Vector2(8.0,0)])
	hinge.width = 0.24
	hinge.default_color = Color("484132")
	hinge.antialiased = true
	hinge.material = detail
	add_child(hinge)
	pieces.append(hinge)
	for i in 2:
		var rim := Line2D.new()
		rim.width = 0.38
		rim.antialiased = true
		rim.default_color = color.lerp(Color("ab9b78"),0.4)
		rim.material = detail
		add_child(rim)
		pieces.append(rim)
		siphons.append(rim)
		var opening := Line2D.new()
		opening.width = 0.75
		opening.default_color = Color("29281e")
		opening.begin_cap_mode = Line2D.LINE_CAP_ROUND
		opening.end_cap_mode = Line2D.LINE_CAP_ROUND
		opening.material = detail
		add_child(opening)
		pieces.append(opening)
		openings.append(opening)

func advance(v: KoiView, dt: float) -> void:
	_clock += dt
	for i in valves.size():
		# Dorsal edges remain joined. Ventral gape is underneath and cannot
		# appear as a black mouth across the top of an overhead shell.
		var side := -1.0 if i==0 else 1.0
		valves[i].position = Vector2.ZERO
		valves[i].rotation = 0.0
		valves[i].scale.y = side*48.0*(1.0+v.mussel_open*0.012)/256.0
	shell_gap = valves[0].position.distance_to(valves[1].position)
	for i in siphons.size():
		var centre := Vector2(18.7+v.mussel_open*0.7,(-0.55 if i==0 else 0.55)*v.mussel_open)
		var radius := (0.50+sin(_clock*0.65+i)*0.025)*v.mussel_open
		var rim := PackedVector2Array()
		for j in 17:
			var a := j*TAU/16.0
			rim.append(centre+Vector2(cos(a)*radius,sin(a)*radius*0.65))
		siphons[i].points = rim
		siphons[i].modulate.a = smoothstep(0.05,0.40,v.mussel_open)
		openings[i].points = PackedVector2Array([centre,centre+Vector2(0.01,0)])
		openings[i].modulate.a = siphons[i].modulate.a

func tint(color: Color) -> void:
	for valve in valves: valve.self_modulate = color
	for rim in siphons: rim.default_color = color.lerp(Color("ab9b78"),0.4)

func copy_pose(other: MusselRig) -> void:
	for i in pieces.size():
		pieces[i].transform = other.pieces[i].transform
		pieces[i].modulate = other.pieces[i].modulate
		if pieces[i] is Line2D: (pieces[i] as Line2D).points = (other.pieces[i] as Line2D).points
