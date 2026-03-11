extends Control

@export var registers: Registers:
	set(val):
		registers = val
		if is_node_ready():
			_update_view()
@onready var reg_grid = $Panel/VBoxContainer/ScrollContainer/RegGrid
@onready var format_btn = $Panel/VBoxContainer/Header/FormatButton
@onready var flags_label = $Panel/VBoxContainer/FlagsLabel

var display_mode = 0 # 0=Dec, 1=Hex, 2=Bin, 3=String

var reg_labels = {}

var reg_names = [
	"RAX", "RBX", "RCX", "RDX",
	"RSI", "RDI", "RBP", "RSP",
	"R8", "R9", "R10", "R11",
	"R12", "R13", "R14", "R15",
	"RIP"
]

func _ready() -> void:
	format_btn.item_selected.connect(_on_format_changed)
	
	for r in reg_names:
		var name_lbl = Label.new()
		name_lbl.text = r + ":"
		name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		
		var val_lbl = Label.new()
		val_lbl.text = "0"
		val_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		
		reg_grid.add_child(name_lbl)
		reg_grid.add_child(val_lbl)
		reg_labels[r] = val_lbl

func _process(_delta: float) -> void:
	_update_view()

func _update_view() -> void:
	if not registers:
		return
		
	# Update all registers
	for r in reg_names:
		var lbl = reg_labels[r]
		if not lbl: continue
		match display_mode:
			0: lbl.text = str(registers.read_register(r)) # Decimal
			1: lbl.text = registers.get_hex(r)            # Hex
			2: lbl.text = registers.get_bin(r)            # Bin
			3: 
				# String representation (interpret 8 bytes as ASCII)
				var val = registers.read_register(r)
				var s = ""
				for i in range(8):
					var char_code = (val >> (i * 8)) & 0xFF
					if char_code >= 32 and char_code <= 126:
						s += String.chr(char_code)
					else:
						s += "."
				lbl.text = s
				
	# Update flags
	flags_label.text = "EFLAGS: ZF=%d SF=%d OF=%d CF=%d" % [
		int(registers.zf), int(registers.sf), int(registers.of), int(registers.cf)
	]

func _on_format_changed(index: int) -> void:
	display_mode = index
