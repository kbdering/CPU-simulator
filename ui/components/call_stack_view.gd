extends Control

@export var pipeline: Pipeline:
	set(val):
		pipeline = val
		if is_node_ready():
			_update_view()

@export var registers: Registers:
	set(val):
		registers = val
		if is_node_ready():
			_update_view()

var memory_bus: MemoryBus

@onready var func_lbl = $Panel/VBox/FunctionLabel
@onready var inst_lbl = $Panel/VBox/InstructionLabel
@onready var stack_grid = $Panel/VBox/ScrollContainer/Grid

var _update_timer: float = 0.0
const UPDATE_INTERVAL: float = 0.1

func _ready() -> void:
	pass

func _process(delta: float) -> void:
	_update_timer += delta
	if _update_timer >= UPDATE_INTERVAL:
		_update_timer = 0.0
		_update_view()

func _update_view() -> void:
	if not pipeline or not registers: return
	
	var rip = registers.rip
	var inst = pipeline.instruction_memory.get(rip, "UNKNOWN / HALTED")
	
	# Show function name if RIP is at a known symbol
	var func_context = pipeline.addr_to_symbol.get(rip, "")
	var rip_text = "0x%X: %s" % [rip, inst]
	if func_context != "":
		rip_text = "[%s] %s" % [func_context, rip_text]
	inst_lbl.text = "Current Instruction:\n" + rip_text
	
	# Build call chain from pipeline.call_stack
	if pipeline.call_stack.size() > 0:
		var chain = "Call Stack (%d deep):\n" % pipeline.call_stack.size()
		# Show deepest first (most recent call at top)
		for i in range(pipeline.call_stack.size() - 1, -1, -1):
			var frame = pipeline.call_stack[i]
			var indent = "  " if i < pipeline.call_stack.size() - 1 else "→ "
			chain += "%s%s() @ 0x%X (ret → 0x%X)\n" % [indent, frame["name"], frame["entry_addr"], frame["return_addr"]]
		func_lbl.text = chain.strip_edges()
	else:
		func_lbl.text = "Call Stack: (top level)"
	
	if not memory_bus:
		memory_bus = pipeline.memory_bus
		
	if not memory_bus or not memory_bus.ram: return
	
	for child in stack_grid.get_children():
		child.queue_free()
		
	_add_label("Address", true)
	_add_label("Value (Hex)", true)
	
	var rsp = registers.rsp
	var rbp = registers.rbp
	var ram = memory_bus.ram
	
	# Show an 8-word window around RSP
	for i in range(-2, 6):
		var addr = rsp + (i * 8)
		if addr < 0: continue
		
		# Read directly from RAM for GUI
		var val = 0
		for b in range(8):
			val |= (ram.read_byte(addr + b) << (b * 8))
			
		var marker = ""
		var highlight = false
		if addr == rsp:
			marker = "<- RSP"
			highlight = true
		if addr == rbp:
			marker += "<- RBP"
			highlight = true
			
		_add_label("0x%X %s" % [addr, marker], highlight)
		_add_label("0x%016X" % val, highlight)

func _add_label(text: String, bold: bool = false) -> void:
	var l = Label.new()
	l.text = text
	if bold:
		l.set("theme_override_colors/font_color", Color(0.8, 0.8, 0.2))
	stack_grid.add_child(l)
