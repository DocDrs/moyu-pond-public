class_name KoiMesh
extends Node2D

## Persistent GPU mesh. Only 12 spine points and phase change each frame.
const FISH_SHADER = preload("res://view/koi_gpu.gdshader")
const LANES := [-1.0, -0.72, -0.38, 0.0, 0.38, 0.72, 1.0]
const BODY_WIDTH_SCALE := 0.84
var body_node: MeshInstance2D
var shadow_node: MeshInstance2D
var body_material: ShaderMaterial
var shadow_material: ShaderMaterial
var skin: ImageTexture
var geometry: ArrayMesh
var vertex_count := 0
var triangle_count := 0
var _vertices := PackedVector3Array()
var _uvs := PackedVector2Array()
var _colors := PackedColorArray()
var _metadata := PackedFloat32Array() # CUSTOM0: part, lateral normal, attachment, coverage.
var _indices := PackedInt32Array()
var _last_length := -1.0


func rebuild(v: KoiView, prepared_skin: ImageTexture = null) -> void:
	if body_node == null:
		shadow_node = MeshInstance2D.new()
		shadow_node.name = "Shadow"
		add_child(shadow_node)
		body_node = MeshInstance2D.new()
		body_node.name = "Body"
		add_child(body_node)
		body_material = ShaderMaterial.new()
		body_material.shader = FISH_SHADER
		shadow_material = ShaderMaterial.new()
		shadow_material.shader = FISH_SHADER
		shadow_material.set_shader_parameter("shadow_pass", 1.0)
		body_node.material = body_material
		shadow_node.material = shadow_material
		body_node.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		shadow_node.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_vertices.clear()
	_uvs.clear()
	_colors.clear()
	_metadata.clear()
	_indices.clear()
	var fl := KoiShape.pectoral_fin_len(1.0, v.shape)
	var fin := KoiShape.clean_closed(KoiShape.pectoral_fin_points(fl))
	var pectoral_bw := float(v.shape.get("pectoral_bw",0.26))
	var attachment := v._width_lerp(pectoral_bw) * 0.78 * BODY_WIDTH_SCALE
	_add_fin(fin, 1, fl, attachment)
	_add_fin(fin, 2, fl, attachment)
	var tl := KoiShape.tail_fin_len(1.0, v.shape)
	_add_fin(KoiShape.clean_closed(KoiShape.tail_fin_points(tl, v._width_lerp(1.0) * BODY_WIDTH_SCALE,8,float(v.shape.get("tail_roundness",0.0)))), 3, tl)
	if bool(v.shape.get("twins", false)):
		_add_fin(KoiShape.clean_closed(KoiShape.tail_fin_points(tl * 0.8, v._width_lerp(1.0) * 0.55 * BODY_WIDTH_SCALE)), 4, tl * 0.8)
	_add_barbels(int(v.shape.get("barbels",0)))
	_add_body(v)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _vertices
	arrays[Mesh.ARRAY_TEX_UV] = _uvs
	arrays[Mesh.ARRAY_COLOR] = _colors
	arrays[Mesh.ARRAY_CUSTOM0] = _metadata
	arrays[Mesh.ARRAY_INDEX] = _indices
	geometry = ArrayMesh.new()
	geometry.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	geometry.custom_aabb = AABB(Vector3(-2048, -2048, -1), Vector3(4096, 4096, 2))
	skin = prepared_skin if prepared_skin != null else KoiSkin.make(v)
	body_node.mesh = geometry
	shadow_node.mesh = geometry
	body_node.texture = skin
	shadow_node.texture = skin
	vertex_count = _vertices.size()
	triangle_count = _indices.size() / 3
	for mat in [body_material, shadow_material]:
		var motion: Dictionary = v.render_profile.get("motion",{})
		mat.set_shader_parameter("pectoral_u",pectoral_bw*0.78)
		mat.set_shader_parameter("tail_spread",float(v.shape.get("tail_spread",1.0)))
		mat.set_shader_parameter("tail_swing",float(motion.get("tail_swing",0.22)))
		mat.set_shader_parameter("fin_sweep",float(motion.get("fin_sweep",0.12)))
		mat.set_shader_parameter("fin_softness",float(motion.get("fin_softness",0.12)))
		mat.set_shader_parameter("barbel_sway",float(motion.get("barbel_sway",0.0)))
		mat.set_shader_parameter("body_height", float(v.shape.get("bodyH", 1.0)))
		mat.set_shader_parameter("depth", v.depth)
		mat.set_shader_parameter("metallic", v.sheen)
	_last_length = -1.0
	update_pose(v)


func _add_fin(points: PackedVector2Array, kind: int, fin_length: float, attachment: float = 0.0) -> void:
	var triangles := Geometry2D.triangulate_polygon(points)
	assert(not triangles.is_empty(), "Invalid fin template")
	var start := _vertices.size()
	for p in points:
		_vertices.append(Vector3(p.x, p.y, 0.0))
		_uvs.append(Vector2(0.753 + clampf(p.x / (fin_length * 1.04), 0.0, 1.0) * 0.245,
			clampf(0.5 + p.y / (fin_length * 1.2), 0.01, 0.99)))
		_colors.append(Color.WHITE)
		_metadata.append_array(PackedFloat32Array([float(kind), 0.0, attachment, 1.0]))
	# Interior vertices let the membrane curve across its surface rather than
	# shearing a few large triangles. Boundary/fringe vertices stay shared.
	for at in range(0,triangles.size(),3):
		_add_fin_triangle(start+triangles[at],start+triangles[at+1],start+triangles[at+2],2)
	# A translucent fringe avoids hard raster edges on Compatibility, whose
	# 2D renderer does not implement MSAA. Keep the core fin topology unchanged.
	var signed_area := 0.0
	for i in points.size():
		signed_area += points[i].cross(points[(i + 1) % points.size()])
	var fringe_start := _vertices.size()
	for i in points.size():
		var prev := (points[i] - points[(i - 1 + points.size()) % points.size()]).normalized()
		var next := (points[(i + 1) % points.size()] - points[i]).normalized()
		var outward := Vector2(prev.y + next.y, -prev.x - next.x).normalized() * signf(signed_area)
		var p := points[i] + outward * 0.022
		_vertices.append(Vector3(p.x, p.y, 0.0))
		_uvs.append(_uvs[start + i])
		_colors.append(Color.WHITE)
		_metadata.append_array(PackedFloat32Array([float(kind), 0.0, attachment, 0.0]))
	for i in points.size():
		var next := (i + 1) % points.size()
		_indices.append_array(PackedInt32Array([start + i, start + next, fringe_start + i,
			start + next, fringe_start + next, fringe_start + i]))


func _add_fin_triangle(a: int, b: int, c: int, levels: int) -> void:
	if levels == 0:
		_indices.append_array(PackedInt32Array([a,b,c]))
		return
	var center := _vertices.size()
	_vertices.append((_vertices[a]+_vertices[b]+_vertices[c])/3.0)
	_uvs.append((_uvs[a]+_uvs[b]+_uvs[c])/3.0)
	_colors.append((_colors[a]+_colors[b]+_colors[c])/3.0)
	for channel in 4:
		_metadata.append((_metadata[a*4+channel]+_metadata[b*4+channel]+_metadata[c*4+channel])/3.0)
	_add_fin_triangle(a,b,center,levels-1)
	_add_fin_triangle(b,c,center,levels-1)
	_add_fin_triangle(c,a,center,levels-1)


func _add_barbels(pairs: int) -> void:
	# Thin ribbons deform with the head spine and share lighting and shadows.
	for pair in clampi(pairs,0,4):
		for side in [-1.0,1.0]:
			var root := Vector2(0.045+pair*0.018,side*(0.48+pair*0.07))
			var tip := Vector2(-0.14+pair*0.07,side*(1.20+pair*0.18))
			var curve := KoiShape.quad_points(root,Vector2(root.x+0.025,side*1.1),tip,10)
			var start := _vertices.size()
			for i in curve.size():
				var width := lerpf(0.035,0.012,float(i)/(curve.size()-1))
				for edge in [-1.8,-1.0,1.0,1.8]:
					_vertices.append(Vector3(curve[i].x,curve[i].y+edge*width,0))
					_uvs.append(Vector2(0.76,0.5))
					_colors.append(Color.WHITE)
					_metadata.append_array(PackedFloat32Array([5.0, 0.0, float(i)/(curve.size()-1), 0.0 if absf(edge)>1.0 else 0.95]))
			for i in curve.size()-1:
				for lane in 3:
					var at := start+i*4+lane
					_indices.append_array(PackedInt32Array([at,at+1,at+4,at+1,at+5,at+4]))


func _add_body(v: KoiView) -> void:
	# Rounded cap followed by short longitudinal strips (no cross-body fans).
	var nose_w := v._width_lerp(KoiShape.FRONT)
	var nose_x := KoiShape.FRONT - nose_w * 0.168 * float(v.shape.get("bodyH", 1.0)) * 0.95 * BODY_WIDTH_SCALE
	var tip := _vertices.size()
	_add_body_vertex(nose_x, 0.0, 0.0)
	var positions := PackedFloat32Array()
	var widths := PackedFloat32Array()
	for j in range(1, 7):
		var angle := PI * 0.5 * float(j) / 6.0
		positions.append(KoiShape.FRONT - cos(angle) * nose_w * 0.168 * float(v.shape.get("bodyH", 1.0)) * 0.95 * BODY_WIDTH_SCALE)
		widths.append(sin(angle) * nose_w)
	for j in range(1, 33):
		var bw := KoiShape.FRONT + (1.0 - KoiShape.FRONT) * float(j) / 32.0
		positions.append(bw)
		widths.append(v._width_lerp(bw))
	var start := _vertices.size()
	for r in positions.size():
		for lane in LANES:
			_add_body_vertex(positions[r], widths[r] * lane, lane)
		if r == 0:
			for l in range(LANES.size() - 1):
				_indices.append_array(PackedInt32Array([tip, start + l + 1, start + l]))
		else:
			for l in range(LANES.size() - 1):
				var a := start + (r - 1) * LANES.size() + l
				var b := a + LANES.size()
				_indices.append_array(PackedInt32Array([a, a + 1, b, a + 1, b + 1, b]))


func _add_body_vertex(bw: float, side: float, normal_side: float) -> void:
	# Narrow the body without shrinking fins or changing the skin's UV coverage.
	_vertices.append(Vector3(bw * 0.78, side * BODY_WIDTH_SCALE, 0.0))
	_uvs.append(Vector2(clampf((bw + 0.035) / 1.035 * 0.75, 0.001, 0.749), 0.5 + side * 0.49))
	_colors.append(Color.WHITE)
	_metadata.append_array(PackedFloat32Array([0.0, normal_side, 0.0, 1.0]))


func update_pose(v: KoiView) -> void:
	position = v.pos
	var points := v._wave_points()
	for i in points.size():
		points[i] -= v.pos
	var length := v.body_length()
	var fin_rate := float(v.render_profile.get("motion", {}).get("fin_rate", 1.7))
	var phases := animation_phases(v.swim_cycle * v.wave_freq, fin_rate)
	for mat in [body_material, shadow_material]:
		mat.set_shader_parameter("spine", points)
		mat.set_shader_parameter("swim_phases", phases)
		mat.set_shader_parameter("locomotion",clampf(v.speed/maxf(v.base_speed,0.01),0.0,2.5))
		if not is_equal_approx(length, _last_length):
			mat.set_shader_parameter("fish_length", length)
			mat.set_shader_parameter("shadow_offset", Vector2(0.035, 0.07) * length * (1.5 - v.depth))
	_last_length = length


static func animation_phases(phase: float, fin_rate: float) -> Vector3:
	# Reduce in CPU double precision BEFORE converting to GPU float uniforms.
	# Each oscillator wraps independently: wrapping the base first would snap
	# non-integer pectoral/barbel frequencies at every body cycle boundary.
	return Vector3(fposmod(phase, TAU), fposmod(phase * fin_rate, TAU), fposmod(phase * 0.55, TAU))
