class_name RegisterAliasTable
extends Node

## Register Alias Table (RAT)
## Maps Architected Registers (like RAX) to Reorder Buffer (ROB) entries
## This dynamically "renames" registers to eliminate False Dependencies (WAW and WAR hazards).

var table: Dictionary = {}

func _ready() -> void:
	reset()
	
func reset() -> void:
	table.clear()
	# Pre-populate all standard registers to themselves (un-aliased)
	var regs = ["RAX", "RBX", "RCX", "RDX", "RSI", "RDI", "RBP", "RSP", "R8", "R9", "R10", "R11", "R12", "R13", "R14", "R15", "FLAGS"]
	for reg in regs:
		table[reg] = {"idx": -1, "sec": false, "version": -1}

func rename(reg_name: String, rob_idx: int, is_secondary: bool = false, version: int = -1) -> void:
	if table.has(reg_name.to_upper()):
		table[reg_name.to_upper()] = {"idx": rob_idx, "sec": is_secondary, "version": version}

func get_alias(reg_name: String) -> Dictionary:
	var name = reg_name.to_upper()
	if table.has(name):
		return table[name]
	return {"idx": -1, "sec": false, "version": -1}

func clear_alias(reg_name: String, rob_idx: int) -> void:
	# Only clear the alias if it still points to THIS rob index.
	# (We don't strictly need to check 'sec' here as a register can only have one active alias)
	var name = reg_name.to_upper()
	if table.has(name) and table[name]["idx"] == rob_idx:
		table[name] = {"idx": -1, "sec": false, "version": -1}

func get_state() -> Array:
	var state = []
	for reg in table.keys():
		var alias = table[reg]
		if alias["idx"] != -1:
			var sec_str = " (sec)" if alias["sec"] else ""
			state.append("%s -> ROB%d%s" % [reg, alias["idx"], sec_str])
	return state
