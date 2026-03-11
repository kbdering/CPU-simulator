extends Control

var cache: Cache
var img: Image
var tex: ImageTexture

var _cols: int = 32
var _rows: int = 16

# Zoom & Pan state
var _zoom: float = 1.0
var _pan: Vector2 = Vector2.ZERO
var _dragging: bool = false
var _drag_start: Vector2 = Vector2.ZERO
var _pan_start: Vector2 = Vector2.ZERO

const ZOOM_MIN = 1.0
const ZOOM_MAX = 32.0
const ZOOM_STEP = 1.25

func _ready():
	custom_minimum_size = Vector2(256, 128)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	
	if cache:
		var total_lines = cache.num_sets * cache.associativity
		if total_lines > 0:
			_cols = max(1, int(sqrt(total_lines) * 1.5))
			_rows = (total_lines + _cols - 1) / _cols
			
			img = Image.create_empty(_cols, _rows, false, Image.FORMAT_RGBA8)
			tex = ImageTexture.create_from_image(img)

func update_view(current_cycle: int = 0):
	if not cache or not img: return
	
	var i = 0
	for s in range(cache.num_sets):
		for line in cache.lines[s]:
			var c = Color(0.12, 0.12, 0.12, 1.0) # Slightly darker base
			
			if line.state != Cache.MesiState.INVALID:
				var hue = 0.0
				var sat = 1.0
				var val = 1.0
				
				# Increase brightness based on "hotness" (how recently used)
				var recency = float(current_cycle - line.last_used)
				# 1200 cycles decay for 100% -> 0% heat (slower fade)
				var heat = clamp(1.0 - (recency / 1200.0), 0.0, 1.0)
				
				# Base colors: Cyan for Core 0, Red for Core 1, Green for L3
				var core_hue = 0.55 if line.owner_core_id == 0 else 0.05
				if line.owner_core_id == -1: core_hue = 0.3
				
				match line.state:
					Cache.MesiState.SHARED: 
						# Purple for shared lines
						hue = 0.8  
						sat = 0.6
						val = 0.5 + (0.5 * heat)
					Cache.MesiState.EXCLUSIVE: 
						hue = core_hue
						sat = 0.8
						val = 0.6 + (0.4 * heat)
					Cache.MesiState.MODIFIED: 
						hue = core_hue
						sat = 1.0
						val = 0.8 + (0.2 * heat)
						
				c = Color.from_hsv(hue, sat, val)
				
				# Add a subtle "glow" around the pixel color if it's very hot
				if heat > 0.8:
					c = c.lerp(Color.WHITE, (heat - 0.8) * 4.0)
				
			var x = i % _cols
			var y = i / _cols
			if x < _cols and y < _rows:
				img.set_pixel(x, y, c)
			i += 1
			
	tex.update(img)
	queue_redraw()

func _draw():
	if not tex: return
	
	# Calculate base fit-to-control scale
	var base_scale = _get_base_scale()
	var total_scale = base_scale * _zoom
	
	var draw_w = _cols * total_scale
	var draw_h = _rows * total_scale
	
	# Center offset
	var cx = (size.x - _cols * base_scale) / 2.0
	var cy = (size.y - _rows * base_scale) / 2.0
	
	var draw_rect = Rect2(
		cx + _pan.x,
		cy + _pan.y,
		draw_w,
		draw_h
	)
	
	# Draw background
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.1, 0.1, 0.1))
	
	# Draw the cache texture with nearest-neighbor filtering (pixel art style)
	draw_texture_rect(tex, draw_rect, false)
	
	# Draw zoom indicator
	if _zoom > 1.05:
		var zoom_text = "×%.1f" % _zoom
		draw_string(ThemeDB.fallback_font, Vector2(6, 16), zoom_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.9, 0.9, 0.2, 0.8))
	
	# Draw grid lines when zoomed in enough to see individual pixels
	if total_scale >= 8.0:
		var start_x = cx + _pan.x
		var start_y = cy + _pan.y
		var grid_color = Color(0.4, 0.4, 0.4, 0.3)
		
		# Vertical lines
		for gx in range(_cols + 1):
			var lx = start_x + gx * total_scale
			if lx >= 0 and lx <= size.x:
				draw_line(Vector2(lx, max(0, start_y)), Vector2(lx, min(size.y, start_y + draw_h)), grid_color)
		
		# Horizontal lines
		for gy in range(_rows + 1):
			var ly = start_y + gy * total_scale
			if ly >= 0 and ly <= size.y:
				draw_line(Vector2(max(0, start_x), ly), Vector2(min(size.x, start_x + draw_w), ly), grid_color)

func _gui_input(event: InputEvent):
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			_zoom_at(event.position, ZOOM_STEP)
			accept_event()
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			_zoom_at(event.position, 1.0 / ZOOM_STEP)
			accept_event()
		elif event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_dragging = true
				_drag_start = event.position
				_pan_start = _pan
			else:
				_dragging = false
		elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			_zoom = 1.0
			_pan = Vector2.ZERO
			queue_redraw()
			accept_event()
	
	elif event is InputEventMouseMotion and _dragging:
		_pan = _pan_start + (event.position - _drag_start)
		queue_redraw()
	
	# MacBook trackpad: pinch-to-zoom
	elif event is InputEventMagnifyGesture:
		_zoom_at(event.position, event.factor)
		accept_event()
	
	# MacBook trackpad: two-finger scroll for panning when zoomed
	elif event is InputEventPanGesture:
		if _zoom > 1.05:
			_pan -= event.delta * 2.0
			queue_redraw()
			accept_event()

func _zoom_at(mouse_pos: Vector2, factor: float):
	var old_zoom = _zoom
	_zoom = clamp(_zoom * factor, ZOOM_MIN, ZOOM_MAX)
	var actual_factor = _zoom / old_zoom
	
	# Zoom toward mouse position
	var base_scale = _get_base_scale()
	var cx = (size.x - _cols * base_scale) / 2.0
	var cy = (size.y - _rows * base_scale) / 2.0
	
	# Point in image space under the mouse stays fixed
	var rel = mouse_pos - Vector2(cx, cy) - _pan
	_pan -= rel * (actual_factor - 1.0)
	
	queue_redraw()

func _get_base_scale() -> float:
	if _cols == 0 or _rows == 0: return 1.0
	return min(size.x / float(_cols), size.y / float(_rows))

# Map screen position to image pixel coordinates considering zoom/pan
func _screen_to_pixel(screen_pos: Vector2) -> Vector2i:
	var base_scale = _get_base_scale()
	var total_scale = base_scale * _zoom
	var cx = (size.x - _cols * base_scale) / 2.0
	var cy = (size.y - _rows * base_scale) / 2.0
	
	var img_x = int((screen_pos.x - cx - _pan.x) / total_scale)
	var img_y = int((screen_pos.y - cy - _pan.y) / total_scale)
	return Vector2i(img_x, img_y)

func _get_tooltip(at_position: Vector2) -> String:
	if not cache: return ""
	
	var px_pos = _screen_to_pixel(at_position)
	var px = px_pos.x
	var py = px_pos.y
	
	if px < 0 or py < 0 or px >= _cols or py >= _rows:
		return ""
		
	var idx = py * _cols + px
	var num_sets = cache.num_sets
	var assoc = cache.associativity
	var total_lines = num_sets * assoc
	
	if idx >= total_lines: return ""
	
	var set_idx = idx / assoc
	var line_idx = idx % assoc
	
	if set_idx >= num_sets or line_idx >= cache.lines[set_idx].size():
		return ""
		
	var line = cache.lines[set_idx][line_idx]
	var state_str = "INVALID"
	
	match line.state:
		Cache.MesiState.SHARED: state_str = "SHARED"
		Cache.MesiState.EXCLUSIVE: state_str = "EXCLUSIVE"
		Cache.MesiState.MODIFIED: state_str = "MODIFIED"
		
	var tooltip = "Set: %d, Way: %d\n" % [set_idx, line_idx]
	tooltip += "State: %s\n" % state_str
	
	if line.state != Cache.MesiState.INVALID:
		var resolved_addr = (line.tag * cache.num_sets + set_idx) * cache.line_size
		tooltip += "Address: 0x%X (line %d bytes)\n" % [resolved_addr, cache.line_size]
		tooltip += "Tag: 0x%X\n" % line.tag
		tooltip += "Owner Core: %d\n" % line.owner_core_id
		
		var preview = "0x"
		for i in range(min(8, line.data.size())):
			preview += "%02X" % line.data[i]
		tooltip += "Data (Hex): " + preview
		if line.data.size() > 8:
			tooltip += "..."
		
		# Decode the full cache line as ASCII string
		var ascii_str = ""
		for i in range(line.data.size()):
			var c = line.data[i]
			# Printable ASCII range
			if c >= 32 and c <= 126:
				ascii_str += String.chr(c)
			else:
				ascii_str += "."
		tooltip += "\nASCII: " + ascii_str
		
	return tooltip
