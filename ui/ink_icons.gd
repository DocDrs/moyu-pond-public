## Shared, small brush-line symbols. Button text remains available to keyboard/UI tools.
class_name InkIcons
extends RefCounted
static var _cache: Dictionary = {}

static func texture(kind: String, color: Color = Color.WHITE) -> Texture2D:
	var key := kind + color.to_html()
	if _cache.has(key): return _cache[key]
	var paths := {
		"fish": '<path d="M5 12C10 3 18 6 21 12C17 18 10 21 5 12L2 8V16Z"/><circle cx="17" cy="11" r=".6"/>',
		"food": '<path d="M5 8L9 4L13 8L9 12ZM12 15L16 11L20 15L16 19ZM3 16L6 13L9 16L6 19Z"/>',
		"bag": '<path d="M7 7L6 3H18L16 7C22 13 22 20 16 21H8C2 20 2 13 7 7ZM7 7H16M8 13H16M12 10V17"/>',
		"shop": '<path d="M3 9L5 3H19L21 9M3 9C3 13 7 13 8 9C8 13 12 13 12 9C12 13 16 13 16 9C17 13 21 13 21 9M5 13V21H19V13M10 21V15H14V21"/>',
		"book": '<path d="M5 3H20V21H5C2 21 2 17 5 17H20M7 3V17M10 7H16M10 11H16"/>',
		"pond": '<path d="M3 8C4 2 20 3 21 9C24 17 17 21 10 20C3 21 0 15 3 8ZM6 12Q9 9 12 12T19 12M7 16Q10 13 14 16"/>',
		"roe": '<circle cx="8" cy="15" r="5"/><circle cx="16" cy="8" r="4"/><path d="M6 13L8 12M14 6L16 5"/>',
		"deco": '<path d="M3 17C3 8 12 8 12 17C21 8 22 17 16 20H7ZM12 17V7M12 10C4 9 5 2 12 6C19 0 21 8 12 10Z"/>',
		"settings": '<path d="M4 5H20M4 12H20M4 19H20"/><circle cx="9" cy="5" r="2"/><circle cx="16" cy="12" r="2"/><circle cx="8" cy="19" r="2"/>',
		"back": '<path d="M11 5L4 12L11 19M4 12H21"/>',
		"rod": '<path d="M4 21L14 3L20 13Q22 19 17 19M14 3L18 11"/>',
		"wallpaper": '<path d="M3 3H21V17H3ZM8 21H16M12 17V21M5 13L10 8L14 11L17 7L20 11"/>',
		"sell": '<path d="M3 8V3H8L21 16L16 21ZM6 6H6.1M11 13L15 9M14 16L18 12"/>',
		"move": '<path d="M3 7H20L16 3M20 7L16 11M21 17H4L8 13M4 17L8 21"/>',
		"close": '<path d="M5 5L19 19M19 5L5 19"/>',
		"more": '<circle cx="5" cy="12" r="1"/><circle cx="12" cy="12" r="1"/><circle cx="19" cy="12" r="1"/>',
		"water": '<path d="M12 2C9 7 4 12 5 16C6 23 19 23 20 16C20 12 15 7 12 2ZM8 15Q8 19 12 19"/>',
		"coin": '<circle cx="12" cy="12" r="9"/><path d="M9 9H15V15H9Z"/>',
	}
	var markup := '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24"><g fill="none" stroke="#%s" stroke-width="1.65" stroke-linecap="round" stroke-linejoin="round">%s</g></svg>' % [color.to_html(false), paths.get(kind, paths.fish)]
	var img := Image.new()
	if img.load_svg_from_string(markup, 2.0) != OK: return null
	_cache[key] = ImageTexture.create_from_image(img)
	return _cache[key]

static func apply(button: Button, kind: String) -> void:
	button.icon = texture(kind)
	button.expand_icon = true
	button.add_theme_constant_override("icon_max_width", 21)
	button.add_theme_constant_override("h_separation", 8)
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var font := button.get_theme_font("font")
	var width := 0.0
	for line in button.text.split("\n"):
		width = maxf(width, font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, button.get_theme_font_size("font_size")).x)
	button.custom_minimum_size.x = maxf(button.custom_minimum_size.x, width + 50)

static func for_action(text: String) -> String:
	if "返回" in text or "留下" in text: return "back"
	if "商店" in text or "买入" in text: return "shop"
	if "仓库" in text: return "bag"
	if "出售" in text: return "sell"
	if "转移" in text or "放入" in text or "摆入" in text: return "move"
	if "繁殖" in text: return "roe"
	if "钓鱼" in text: return "rod"
	if "设置" in text: return "settings"
	if "壁纸" in text: return "wallpaper"
	if "图鉴" in text or "入册" in text: return "book"
	if "鱼" in text: return "fish"
	return "pond"
