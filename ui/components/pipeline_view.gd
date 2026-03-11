extends Control

@export var pipeline: Pipeline:
	set(val):
		if pipeline and pipeline.pipeline_updated.is_connected(_on_pipeline_updated):
			pipeline.pipeline_updated.disconnect(_on_pipeline_updated)
		pipeline = val
		if pipeline:
			if not pipeline.pipeline_updated.is_connected(_on_pipeline_updated):
				pipeline.pipeline_updated.connect(_on_pipeline_updated)
			if is_node_ready():
				_on_pipeline_updated({}) # Trigger clear/initial state

@onready var stages_container = $Panel/VBoxContainer/StagesContainer
@onready var stall_label = $Panel/VBoxContainer/StallLabel

# Stage panel references
@onready var stage_panels: Array[PanelContainer] = []

# Persistent cards — array of arrays, 2 cards per stage
var stage_cards: Array = [[null, null], [null, null], [null, null], [null, null], [null, null]]

const STAGE_NAMES = ["FETCH", "DECODE", "EXEC", "MEM", "WB"]

# Colors for instruction cards
const CARD_COLOR_ACTIVE      = Color(0.15, 0.5, 0.25, 0.95)
const CARD_COLOR_STALL       = Color(0.7, 0.15, 0.15, 0.95)
const CARD_COLOR_EMPTY       = Color(0.2, 0.2, 0.2, 0.3)
const CARD_COLOR_SPECULATIVE = Color(0.15, 0.35, 0.6, 0.8) # Blue-ish for speculation
const CARD_COLOR_DISCARDED   = Color(0.8, 0.1, 0.1, 1.0) # Bright red for discarding

const CARD_BORDER_ACTIVE      = Color(0.4, 0.8, 0.5, 0.8)
const CARD_BORDER_STALL       = Color(0.8, 0.3, 0.3, 0.8)
const CARD_BORDER_EMPTY       = Color(0.3, 0.3, 0.3, 0.4)
const CARD_BORDER_SPECULATIVE = Color(0.4, 0.6, 0.9, 0.8)
const CARD_BORDER_DISCARDED   = Color(1.0, 0.4, 0.4, 1.0)

var _initialized: bool = false

func _ready() -> void:
	if _initialized: return
	_initialized = true
	
	stage_panels.append($Panel/VBoxContainer/StagesContainer/FetchStage)
	stage_panels.append($Panel/VBoxContainer/StagesContainer/DecodeStage)
	stage_panels.append($Panel/VBoxContainer/StagesContainer/ExecuteStage)
	stage_panels.append($Panel/VBoxContainer/StagesContainer/MemoryStage)
	stage_panels.append($Panel/VBoxContainer/StagesContainer/WritebackStage)
	
	# Create 2 persistent cards per stage
	for i in range(5):
		var panel = stage_panels[i]
		
		# Slot 0
		stage_cards[i][0] = _create_persistent_card(i, 0)
		# Slot 1
		stage_cards[i][1] = _create_persistent_card(i, 1)
	
	if pipeline and not pipeline.pipeline_updated.is_connected(_on_pipeline_updated):
		pipeline.pipeline_updated.connect(_on_pipeline_updated)

func _create_persistent_card(stage_idx: int, slot_idx: int) -> PanelContainer:
	var card = PanelContainer.new()
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.name = "InstructionCard"
	
	var style = StyleBoxFlat.new()
	style.bg_color = CARD_COLOR_EMPTY
	style.border_color = CARD_BORDER_EMPTY
	style.set_border_width_all(2)
	style.set_corner_radius_all(6)
	style.content_margin_left = 6
	style.content_margin_right = 6
	style.content_margin_top = 4
	style.content_margin_bottom = 4
	card.add_theme_stylebox_override("panel", style)
	
	var lbl = Label.new()
	lbl.name = "InstLabel"
	lbl.text = "—"
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.set("theme_override_font_sizes/font_size", 11)
	lbl.set("theme_override_colors/font_color", Color(0.5, 0.5, 0.5))
	card.add_child(lbl)
	
	# Add into stage VBox below the Title
	var vbox = stage_panels[stage_idx].get_node("VBox")
	vbox.add_child(card)
	
	return card

func _on_pipeline_updated(state: Dictionary) -> void:
	var stage_keys = ["FETCH", "DECODE", "EXECUTE", "MEMORY", "WRITEBACK"]
	
	var is_stalled = pipeline and pipeline.stall_cycles_remaining > 0
	
	# Stall label
	if state.get("STALL_REASON", "") != "":
		stall_label.text = "⚠ STALLED: " + state.get("STALL_REASON")
	else:
		stall_label.text = ""
	
	# Update persistent cards
	for i in range(5):
		var stage_data = state.get(stage_keys[i], [])
		if not typeof(stage_data) == TYPE_ARRAY:
			stage_data = []
			
		for slot in range(2):
			var card = stage_cards[i][slot]
			if not is_instance_valid(card): continue
			
			var lbl = card.get_node("InstLabel") as Label
			var style = card.get_theme_stylebox("panel") as StyleBoxFlat
			
			var inst_text = ""
			var is_speculative = false
			var is_discarded = false
			
			if slot < stage_data.size():
				var data = stage_data[slot]
				if typeof(data) == TYPE_DICTIONARY:
					inst_text = data.get("text", "")
					is_speculative = data.get("speculative", false)
					is_discarded = data.get("discarded", false)
				else:
					inst_text = str(data)
			
			if inst_text != "" and inst_text != "—":
				lbl.text = inst_text
				lbl.set("theme_override_colors/font_color", Color(0.95, 0.95, 0.95))
				
				if is_discarded:
					style.bg_color = CARD_COLOR_DISCARDED
					style.border_color = CARD_BORDER_DISCARDED
					lbl.text += " (FLUSHED)"
				elif is_stalled:
					style.bg_color = CARD_COLOR_STALL
					style.border_color = CARD_BORDER_STALL
				elif is_speculative:
					style.bg_color = CARD_COLOR_SPECULATIVE
					style.border_color = CARD_BORDER_SPECULATIVE
					lbl.text += " ?"
				else:
					style.bg_color = CARD_COLOR_ACTIVE
					style.border_color = CARD_BORDER_ACTIVE
			else:
				lbl.text = "—"
				lbl.set("theme_override_colors/font_color", Color(0.5, 0.5, 0.5))
				style.bg_color = CARD_COLOR_EMPTY
				style.border_color = CARD_BORDER_EMPTY
	
	# Update stage panel background colors
	for i in range(5):
		var stage_data = state.get(stage_keys[i], [])
		var has_content = stage_data is Array and stage_data.size() > 0
		_update_stage_bg(stage_panels[i], has_content, is_stalled)

func _update_stage_bg(panel: PanelContainer, has_content: bool, is_stalled: bool) -> void:
	var bg = panel.get_theme_stylebox("panel")
	if not bg or not bg is StyleBoxFlat:
		bg = StyleBoxFlat.new()
		panel.add_theme_stylebox_override("panel", bg)
	
	if is_stalled:
		bg.bg_color = Color(0.5, 0.12, 0.12, 0.4)
	elif not has_content:
		bg.bg_color = Color(0.2, 0.2, 0.2, 0.4)
	else:
		bg.bg_color = Color(0.1, 0.3, 0.15, 0.4)
