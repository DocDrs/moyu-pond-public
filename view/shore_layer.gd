## Independent foreground occlusion; alpha is shared with feeding and avoidance.
class_name ShoreLayer
extends Node2D
var water_rect := Rect2(0,0,100,100)
var frame_rect := Rect2(0,0,100,100)
var _texture: Texture2D
var _bank_texture: Texture2D
var reed_margin: ReedMargin
var bamboo_margin: BambooMargin
func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	reload_environment()
func reload_environment() -> void:
	_texture = PondLandscape.shore(frame_rect.size,water_rect)
	_bank_texture=load(str(PondLandscape.selected_preset().bed_assets.base))
	if reed_margin==null:
		reed_margin=ReedMargin.new()
		reed_margin.name="ReedMargin"
		reed_margin.main=get_parent() as Control
		add_child(reed_margin)
	reed_margin.position=water_rect.position
	reed_margin.rebuild(water_rect.size)
	if bamboo_margin==null:
		bamboo_margin=BambooMargin.new()
		bamboo_margin.name="BambooMargin"
		add_child(bamboo_margin)
	bamboo_margin.position=water_rect.position
	bamboo_margin.rebuild(water_rect.size)
	queue_redraw()
func _draw() -> void:
	if _texture != null:
		if material is ShaderMaterial:
			material.set_shader_parameter("bank_texture",_bank_texture)
		if PondLandscape.uses_shore_pieces():
			# Bare substrate carries the perimeter; decorated patches remain sparse.
			for side in PondLandscape.bank_sides():
				var points := PondLandscape.bank_polygon(side,water_rect.size,6.0)
				var colors := PackedColorArray()
				for i in points.size():
					points[i]+=water_rect.position
					# Dry substrate must read as earth, not a translucent shadow over water.
					colors.append(Color(.70,.66,.51,1.0))
				draw_polygon(points,colors)
			for piece in PondLandscape.shore_pieces(water_rect.size):
				var texture: Texture2D=piece.get("texture",_texture)
				var source := Rect2(piece.uv.position*texture.get_size(),piece.uv.size*texture.get_size())
				var target: Rect2=piece.world
				target.position+=water_rect.position
				draw_set_transform(target.get_center(),0.0,piece.flip)
				# Alpha .99 carries the dry-bank clip flag to the shared shore shader.
				var tint := Color(1,1,1,.99) if piece.get("bank_clipped",false) else Color.WHITE
				draw_texture_rect_region(texture,Rect2(-target.size*0.5,target.size),source,tint)
			draw_set_transform(Vector2.ZERO)
			return
		var cropped := _texture.get_size() * PondLandscape.uv_scale(water_rect.size,_texture.get_size())
		var source := Rect2((_texture.get_size()-cropped)*0.5,cropped)
		draw_texture_rect_region(_texture,water_rect,source)
