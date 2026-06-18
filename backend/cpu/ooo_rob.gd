class_name ReorderBuffer
extends Node

## Reorder Buffer (ROB) for Out-of-Order Execution
## Ensures instructions commit in-order to maintain precise architecture state.

var entries: Array[Dictionary] = []
var head: int = 0
var tail: int = 0
var capacity: int = 16

func _ready() -> void:
	reset()

func reset() -> void:
	entries.clear()
	for i in range(capacity):
		entries.append({
			"valid": false,
			"inst": "",
			"rip": 0,
			"uop": null,
			"dest_reg": "", # Or memory address indicator
			"value": 0,
			"ready": false,
			"is_store": false,
			"addr_ready": false, # Tracks if the AGU has finished calculating the address
			"store_addr": 0,
			"store_val": 0,
			"branch_prediction": null,
			"actual_branch_result": false,
			"actual_branch_target": 0,
			"secondary_dest_reg": "", # For instructions that modify two registers (e.g. POP)
			"secondary_value": 0,
			"has_flags": false,
			"zf": false,
			"sf": false,
			"of": false,
			"is_mem_store": false, # Is this instruction a memory store (PUSH, CALL, MOV [mem], etc)
			"cf": false,
			"commit_started": false,
			"version": 0
		})
	head = 0
	tail = 0

func is_full() -> bool:
	# Simplified and bulletproof: if the tail slot is valid, we've wrapped around completely.
	return entries[tail]["valid"]

func is_empty() -> bool:
	return not entries[head]["valid"]

func allocate(inst: String, rip: int, uop, pred: Dictionary) -> int:
	if is_full():
		return -1
		
	var entry_idx = tail
	var entry = entries[tail]
	entry["valid"] = true
	entry["inst"] = inst
	entry["rip"] = rip
	entry["uop"] = uop
	
	if uop.dest_op and uop.dest_op.type == Decoder.OperandType.REGISTER:
		entry["dest_reg"] = uop.dest_op.value
	else:
		entry["dest_reg"] = ""
		
	entry["secondary_dest_reg"] = ""
		
	entry["value"] = 0
	entry["ready"] = false
	entry["is_store"] = false
	entry["addr_ready"] = false # Reset AGU state
	entry["store_addr"] = 0
	entry["store_val"] = 0
	entry["branch_prediction"] = pred
	entry["secondary_value"] = 0
	
	# Determine if this is a memory store
	var is_mem_store = false
	if uop.opcode in [Decoder.Opcode.PUSH, Decoder.Opcode.CALL]:
		is_mem_store = true
	elif uop.dest_op and uop.dest_op.type in [Decoder.OperandType.MEMORY_ADDRESS, Decoder.OperandType.MEMORY_REGISTER_INDIRECT]:
		is_mem_store = true
	entry["is_mem_store"] = is_mem_store
	
	# Clear speculation-related state
	entry["has_flags"] = false
	entry["zf"] = false
	entry["sf"] = false
	entry["of"] = false
	entry["cf"] = false
	entry["commit_started"] = false
	entry["lock_committed"] = false
	entry["actual_branch_result"] = false
	entry["actual_branch_target"] = 0
	
	entry["version"] += 1 # Cycle the version on reallocation
	
	tail = (tail + 1) % capacity
	
	return entry_idx

# Called by the pipeline when the Address Generation Unit finishes, allowing loads to bypass
func update_store_addr(entry_idx: int, addr: int) -> void:
	if entry_idx >= 0 and entry_idx < capacity:
		entries[entry_idx]["store_addr"] = addr
		entries[entry_idx]["addr_ready"] = true

func update_result(entry_idx: int, value: int, secondary_value: int = 0, is_store: bool = false, store_addr: int = 0, store_val: int = 0) -> void:
	if entry_idx >= 0 and entry_idx < capacity:
		entries[entry_idx]["value"] = value
		entries[entry_idx]["secondary_value"] = secondary_value
		entries[entry_idx]["is_store"] = is_store
		entries[entry_idx]["store_addr"] = store_addr
		entries[entry_idx]["addr_ready"] = true # Ensure it's marked true upon full completion
		entries[entry_idx]["store_val"] = store_val
		entries[entry_idx]["ready"] = true

func update_secondary_result(entry_idx: int, value: int) -> void:
	if entry_idx >= 0 and entry_idx < capacity:
		entries[entry_idx]["secondary_value"] = value

func mark_ready(rob_idx: int) -> void:
	if rob_idx >= 0 and rob_idx < capacity:
		entries[rob_idx]["ready"] = true

func update_branch_result(rob_idx: int, actual_taken: bool, target: int) -> void:
	if rob_idx < 0 or rob_idx >= capacity: return
	var entry = entries[rob_idx]
	
	entry["actual_branch_result"] = actual_taken
	entry["actual_branch_target"] = target
	entry["ready"] = true

func can_commit() -> bool:
	if is_empty(): return false
	return entries[head]["ready"]

func commit() -> Dictionary:
	if not can_commit(): return {}
	
	var entry = entries[head].duplicate()
	entries[head]["valid"] = false
	head = (head + 1) % capacity
	return entry

# Returns:
# {"status": "NONE"}
# {"status": "FORWARD", "value": int}
# {"status": "STALL"}
func check_store_conflict(load_idx: int, addr: int) -> Dictionary:
	if is_empty(): return {"status": "NONE"}
	
	# Scan ROB backwards from load_idx - 1 to head
	var i = (load_idx - 1 + capacity) % capacity
	var count = 0
	var head_idx = head
	
	# If load is at head, there are no prior instructions to check
	if load_idx == head_idx: return {"status": "NONE"}
	
	while count < capacity:
		var entry = entries[i]
		if not entry["valid"]: break
		
		if entry["is_mem_store"]:
			if entry.get("addr_ready", false):
				if entry["store_addr"] == addr:
					# Target match found!
					if entry["ready"]:
						if entry["uop"].is_locked:
							#print("CONFLICT: STALLING on locked store at idx %d" % i)
							return {"status": "STALL"} # Actual value is only computed at commit
						#print("CONFLICT: FORWARDING %d from store at idx %d" % [entry["store_val"], i])
						return {"status": "FORWARD", "value": entry["store_val"]}
					else:
						# Data isn't ready yet, must wait for this specific store.
						return {"status": "STALL"} 
				# If the address is known and DOES NOT match, safely ignore this store and keep scanning backwards!
			else:
				# Address is UNKNOWN. We cannot risk a hidden collision. MUST stall.
				return {"status": "STALL"}
		
		if i == head_idx: break
		i = (i - 1 + capacity) % capacity
		count += 1
		
	return {"status": "NONE"}

func get_state() -> Array:
	var state = []
	for i in range(capacity):
		var e = entries[i]
		if e["valid"]:
			var ptr = ""
			if i == head and i == tail: ptr = " [H][T]"
			elif i == head: ptr = " [H]"
			elif i == tail: ptr = " [T]"
			
			var dest = e["dest_reg"]
			if dest == "":
				if e["is_mem_store"]:
					dest = "MEM:0x%X" % e["store_addr"] if e["addr_ready"] else "MEM:???"
				elif e["uop"].opcode in [Decoder.Opcode.JMP, Decoder.Opcode.JE, Decoder.Opcode.JNE, Decoder.Opcode.JG, Decoder.Opcode.JL, Decoder.Opcode.JGE, Decoder.Opcode.JLE, Decoder.Opcode.CALL, Decoder.Opcode.RET]:
					dest = "BR:0x%X" % e["actual_branch_target"] if e["ready"] else "BR:???"
				else:
					dest = "N/A"
					
			var val = "READY" if e["ready"] else "WAIT"
			var sec_dest = ""
			if e["secondary_dest_reg"] != "":
				sec_dest = ", " + e["secondary_dest_reg"]
				
			state.append("ROB%d: %s | Dest: %s%s | %s%s" % [i, e["inst"], dest, sec_dest, val, ptr])
	return state
