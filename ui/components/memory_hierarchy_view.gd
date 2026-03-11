extends Control

@export var memory_bus: MemoryBus

@onready var l1_tab = $Panel/VBox/ScrollOut/ContentVBox/L1D
@onready var l2_tab = $Panel/VBox/ScrollOut/ContentVBox/L2
@onready var l3_tab = $Panel/VBox/ScrollOut/ContentVBox/L3_Shared

var _update_timer: float = 0.0
const UPDATE_INTERVAL: float = 0.1 # Faster updates since we just update pixels
var current_cycle: int = 0

const CachePixelViewScript = preload("res://ui/components/cache_pixel_view.gd")

var l1_views := {}
var l2_views := {}
var l3_views := {}

func _ready() -> void:
	pass

func _process(delta: float) -> void:
	_update_timer += delta
	if _update_timer >= UPDATE_INTERVAL:
		_update_timer = 0.0
		_update_view()

func _update_view() -> void:
	if not memory_bus: return
	
	var sorted_cores = memory_bus.core_caches.keys()
	sorted_cores.sort()
	
	for core_id in sorted_cores:
		var core_caches = memory_bus.core_caches.get(core_id)
		if core_caches:
			_ensure_cache_views(core_id, core_caches["L1D"], l1_tab, l1_views)
			_ensure_cache_views(core_id, core_caches["L2"], l2_tab, l2_views)
			
	if memory_bus.l3_cache:
		_ensure_cache_views(-1, memory_bus.l3_cache, l3_tab, l3_views)
			
	for view in l1_views.values(): view.update_view(current_cycle)
	for view in l2_views.values(): view.update_view(current_cycle)
	for view in l3_views.values(): view.update_view(current_cycle)

func _ensure_cache_views(core_id: int, cache: Cache, parent: Control, dict: Dictionary):
	if not dict.has(core_id):
		# Create wrapper
		var vbox = VBoxContainer.new()
		vbox.size_flags_horizontal = SIZE_EXPAND_FILL
		vbox.alignment = BoxContainer.ALIGNMENT_CENTER
		
		var lbl = Label.new()
		if core_id >= 0:
			lbl.text = "Core %d\n(%d Lines)" % [core_id, cache.num_sets * cache.associativity]
		else:
			lbl.text = "Shared\n(%d Lines)" % [cache.num_sets * cache.associativity]
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.set("theme_override_colors/font_color", Color(0.8, 0.8, 0.2))
		vbox.add_child(lbl)
		
		var pixel_view = Control.new()
		pixel_view.set_script(CachePixelViewScript)
		pixel_view.cache = cache
		pixel_view.custom_minimum_size = Vector2(256, 128)
		pixel_view.size_flags_horizontal = SIZE_EXPAND_FILL
		pixel_view.size_flags_vertical = SIZE_EXPAND_FILL
		vbox.add_child(pixel_view)
		
		# Find or create HBox inside the section container
		var hbox = parent.get_node_or_null("HBox")
		if not hbox:
			# preserve existing labels, just add the new container
			hbox = HBoxContainer.new()
			hbox.name = "HBox"
			hbox.size_flags_horizontal = SIZE_EXPAND_FILL
			hbox.alignment = BoxContainer.ALIGNMENT_CENTER
			hbox.add_theme_constant_override("separation", 20)
			parent.add_child(hbox)
			
		hbox.add_child(vbox)
		dict[core_id] = pixel_view
		pixel_view._ready() # manually trigger init

func _add_label(parent: Node, text: String, bold: bool = false) -> void:
	var l = Label.new()
	l.text = text
	if bold:
		l.set("theme_override_colors/font_color", Color(0.8, 0.8, 0.2))
	parent.add_child(l)
