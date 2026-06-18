class_name Pipeline
extends Node

## Simulates a 2-wide Superscalar Pipeline

@export var core_id: int = 0
@export var registers: Registers
@export var decoder: Decoder
@export var memory_bus: MemoryBus
@export var branch_predictor: BranchPredictor

var instruction_memory: Dictionary = {} 
var symbol_table: Dictionary = {}   
var addr_to_symbol: Dictionary = {} 
var call_stack: Array = []

var if_id_reg: Array = []
var id_ex_reg: Array = []
var ex_mem_reg: Array = []
var mem_wb_reg: Array = []

var is_stalled: bool = false
var stall_cycles_remaining: int = 0
var stall_reason: String = ""
var execute_cycles_remaining: int = 0

# Metrics
var instructions_retired: int = 0
var total_cycles: int = 0
var stalled_cycles: int = 0

# Flushed instructions cache (for 1-cycle visualization)
var last_flushed_stage_data: Dictionary = {} 
var branch_pending: bool = false
var flushed: bool = false
var halted: bool = false

signal pipeline_updated(stage_states: Dictionary)

func _ready() -> void:
	pass

func tick(current_cycle: int) -> void:
	total_cycles += 1
	flushed = false
	
	if stall_cycles_remaining > 0:
		stall_cycles_remaining -= 1
		stalled_cycles += 1
		if stall_cycles_remaining == 0:
			stall_reason = ""
		_emit_state()
		return
		
	# Process in reverse
	_stage_writeback(current_cycle)
	
	_stage_memory(current_cycle)
	# CRITICAL FIX: If memory stalled the pipeline, FREEZE all earlier stages instantly!
	if stall_cycles_remaining > 0:
		_emit_state()
		last_flushed_stage_data.clear()
		return
		
	if execute_cycles_remaining > 0:
		stall_reason = "ALU Execution (%d cycles remaining)" % execute_cycles_remaining
		execute_cycles_remaining -= 1
		stalled_cycles += 1
		_emit_state()
		last_flushed_stage_data.clear()
		return
		
	stall_reason = ""
	_stage_execute(current_cycle)
	if stall_cycles_remaining > 0:
		_emit_state()
		last_flushed_stage_data.clear()
		return
		
	_stage_decode(current_cycle)
	if stall_cycles_remaining > 0:
		_emit_state()
		last_flushed_stage_data.clear()
		return
		
	_stage_fetch(current_cycle)
	
	_emit_state()
	last_flushed_stage_data.clear()

func load_program(start_address: int, instructions: Array[String]) -> void:
	instruction_memory.clear()
	symbol_table.clear()
	addr_to_symbol.clear()
	call_stack.clear()
	halted = false
	instructions_retired = 0
	total_cycles = 0
	stalled_cycles = 0
	
	last_flushed_stage_data.clear()
	if_id_reg.clear()
	id_ex_reg.clear()
	ex_mem_reg.clear()
	mem_wb_reg.clear()
	var current_addr = start_address
	var clean_instructions: Array[String] = []
	
	for inst in instructions:
		var trimmed = inst.strip_edges()
		if trimmed == "" or trimmed.begins_with(";"): continue
		
		if trimmed.ends_with(":"):
			var label = trimmed.substr(0, trimmed.length() - 1).to_upper()
			symbol_table[label] = current_addr
			addr_to_symbol[current_addr] = label
		else:
			var comment_pos = trimmed.find(";")
			if comment_pos != -1:
				trimmed = trimmed.substr(0, comment_pos).strip_edges()
			clean_instructions.append(trimmed)
			current_addr += 8
	
	current_addr = start_address
	for inst in clean_instructions:
		var resolved = _resolve_labels(inst)
		instruction_memory[current_addr] = resolved
		current_addr += 8
	registers.rip = start_address

func _resolve_labels(inst: String) -> String:
	var parts = inst.split(" ")
	for i in range(parts.size()):
		var original_word = parts[i]
		var cleaned = original_word.replace(",", "").to_upper()
		
		if symbol_table.has(cleaned):
			var addr_str = "0x%X" % symbol_table[cleaned]
			if original_word.ends_with(","):
				parts[i] = addr_str + ","
			else:
				parts[i] = addr_str
	return " ".join(parts)

func flush() -> void:
	last_flushed_stage_data = {
		"FETCH": if_id_reg.duplicate(true),
		"DECODE": id_ex_reg.duplicate(true)
	}
	for x in last_flushed_stage_data["FETCH"]: x["discarded"] = true
	for x in last_flushed_stage_data["DECODE"]: x["discarded"] = true
	
	if_id_reg.clear()
	id_ex_reg.clear()
	branch_pending = false
	flushed = true

func stall(cycles: int, reason: String = "") -> void:
	stall_cycles_remaining = cycles
	stall_reason = reason

func _stage_writeback(cycle: int) -> void:
	var slots = mem_wb_reg.duplicate()
	mem_wb_reg.clear()
	
	for slot in slots:
		var uop = slot["uop"] as Decoder.MicroOperation
		var result = slot.get("result", 0)
		
		if uop.dest_op and uop.dest_op.type == Decoder.OperandType.REGISTER:
			registers.write_register(uop.dest_op.value, result)
			
		if slot.get("new_rsp") != null:
			registers.rsp = slot["new_rsp"]
			
		if slot.get("flags") != null:
			var f = slot["flags"]
			registers.zf = f["zf"]
			registers.sf = f["sf"]
			registers.of = f["of"]
			registers.cf = f.get("cf", registers.cf)
		
		if slot.get("secondary_result") != null and uop.src_op2 and uop.src_op2.type == Decoder.OperandType.REGISTER:
			registers.write_register(uop.src_op2.value, slot["secondary_result"])
			
		if uop.opcode == Decoder.Opcode.HALT:
			halted = true
			flush()
			ex_mem_reg.clear()
			mem_wb_reg.clear()
			
		instructions_retired += 1

func _stage_memory(cycle: int) -> void:
	var slots = ex_mem_reg.duplicate()
	var processed_count = 0
	var max_stall = 0
	var max_stall_msg = ""
	
	for slot in slots:
		if stall_cycles_remaining > 0: break
		
		var uop = slot["uop"] as Decoder.MicroOperation
		var mem_addr = slot.get("mem_addr", -1)
		var value_to_write = slot.get("mem_write_val", 0)
		
		# Grab the result! If we previously fetched it, it will be here.
		var result = slot.get("result", 0) 
		
		var stall_amount = 0
		var msg = ""
		
		# CRITICAL FIX: Only interact with the memory_bus ONCE per instruction
		if mem_addr != -1 and not slot.get("memory_completed", false):
			slot["memory_completed"] = true # Mark it done so we NEVER fetch this twice
			var d_size = uop.data_size
			
			# ---- LOCK prefix: atomic read-modify-write ----
			if uop.is_locked and mem_addr != -1:
				var lock_op: Callable
				match uop.opcode:
					Decoder.Opcode.ADD:
						var add_val = slot.get("val2", 0)
						lock_op = func(old: int) -> int: return old + add_val
					Decoder.Opcode.SUB:
						var sub_val = slot.get("val2", 0)
						lock_op = func(old: int) -> int: return old - sub_val
					Decoder.Opcode.INC:
						lock_op = func(old: int) -> int: return old + 1
					Decoder.Opcode.DEC:
						lock_op = func(old: int) -> int: return old - 1
					Decoder.Opcode.AND:
						var and_val = slot.get("val2", 0)
						lock_op = func(old: int) -> int: return old & and_val
					Decoder.Opcode.OR:
						var or_val = slot.get("val2", 0)
						lock_op = func(old: int) -> int: return old | or_val
					Decoder.Opcode.XOR:
						var xor_val = slot.get("val2", 0)
						lock_op = func(old: int) -> int: return old ^ xor_val
					Decoder.Opcode.NEG:
						lock_op = func(old: int) -> int: return -old
					Decoder.Opcode.NOT:
						lock_op = func(old: int) -> int: return ~old
					Decoder.Opcode.BTS:
						var bts_val = slot.get("val2", 0)
						lock_op = func(old: int) -> int: return old | (1 << (bts_val % 64))
					Decoder.Opcode.BTR:
						var btr_val = slot.get("val2", 0)
						lock_op = func(old: int) -> int: return old & ~(1 << (btr_val % 64))
					Decoder.Opcode.XCHG:
						var xchg_val = slot.get("val1", 0)
						lock_op = func(_old: int) -> int: return xchg_val
					Decoder.Opcode.CMPXCHG:
						# CMPXCHG needs special handling - read first, then decide
						var lock_lat = memory_bus.request_lock(core_id, mem_addr)
						var cmpxchg_res = memory_bus.request_read_sized(core_id, mem_addr, d_size, cycle)
						var mem_val = cmpxchg_res["data"]
						var rax_val = slot.get("val1", 0) # RAX value
						var src_val = slot.get("val2", 0) # Source register value
						var total_lat = lock_lat + cmpxchg_res["latency"]
						
						if mem_val == rax_val:
							# Equal: ZF=1, dest <- src
							var w_lat = memory_bus.request_write_sized(core_id, mem_addr, src_val, d_size, cycle)
							total_lat += w_lat
							result = rax_val # RAX unchanged
						else:
							# Not equal: ZF=0, RAX <- dest (memory value)
							result = mem_val # RAX gets the memory value
						
						memory_bus.release_lock(core_id)
						slot["result"] = result
						
						# Set flags for CMPXCHG (comparison result)
						var cmp_result = rax_val - mem_val
						var flags_update = registers.get_flags_update("CMP", cmp_result, rax_val, mem_val)
						slot["flags"] = flags_update
						
						if total_lat > 1:
							stall_amount = total_lat - 1
							msg = "Bus Lock: CMPXCHG Penalty (%d cycles)" % total_lat
						# Skip the normal memory path below
						lock_op = Callable() # Empty callable signals we already handled it
					_:
						lock_op = func(old: int) -> int: return old
				
				# Perform the locked RMW (unless CMPXCHG already handled it)
				if lock_op.is_valid():
					var rmw_res = memory_bus.locked_read_modify_write(core_id, mem_addr, d_size, cycle, lock_op)
					result = rmw_res["new_value"]
					
					# For XCHG, the result going to dest register is the OLD memory value
					if uop.opcode == Decoder.Opcode.XCHG:
						result = rmw_res["old_value"]
						slot["secondary_result"] = rmw_res["old_value"]
					
					slot["result"] = result
					
					if rmw_res["latency"] > 1:
						stall_amount = rmw_res["latency"] - 1
						msg = "Bus Lock: Atomic RMW Penalty (%d cycles)" % rmw_res["latency"]
				
			# ---- End LOCK prefix handling ----
			
			elif uop.opcode in [Decoder.Opcode.PUSH, Decoder.Opcode.CALL]:
				var lat = memory_bus.request_write_sized(core_id, mem_addr, value_to_write, 8, cycle)
				if lat > 1:
					stall_amount = lat - 1
					msg = "Cache Miss: Stack Write Penalty (%d cycles)" % lat
					
			elif uop.opcode in [Decoder.Opcode.POP, Decoder.Opcode.RET]:
				var res = memory_bus.request_read_sized(core_id, mem_addr, 8, cycle)
				result = res["data"]
				slot["result"] = result # SAVE THE DATA FOR WHEN WE WAKE UP
				if uop.opcode == Decoder.Opcode.RET:
					slot["branch_target"] = result
				if res["latency"] > 1:
					stall_amount = res["latency"] - 1
					msg = "Cache Miss: Stack Read Penalty (%d cycles)" % res["latency"]
					
			elif uop.dest_op and uop.dest_op.type in [Decoder.OperandType.MEMORY_ADDRESS, Decoder.OperandType.MEMORY_REGISTER_INDIRECT]:
				var lat = memory_bus.request_write_sized(core_id, mem_addr, result, d_size, cycle)
				if lat > 1:
					stall_amount = lat - 1
					msg = "Cache Miss: Memory Store Penalty (%d cycles)" % lat
					
			elif (uop.src_op1 and uop.src_op1.type in [Decoder.OperandType.MEMORY_ADDRESS, Decoder.OperandType.MEMORY_REGISTER_INDIRECT]) or \
				 (uop.src_op2 and uop.src_op2.type in [Decoder.OperandType.MEMORY_ADDRESS, Decoder.OperandType.MEMORY_REGISTER_INDIRECT]):
				var res = memory_bus.request_read_sized(core_id, mem_addr, d_size, cycle)
				var read_data = res["data"]
				match uop.opcode:
					Decoder.Opcode.ADD: result = slot["val1"] + read_data
					Decoder.Opcode.SUB, Decoder.Opcode.CMP: result = slot["val1"] - read_data
					_: result = read_data
				
				slot["result"] = result # SAVE THE DATA FOR WHEN WE WAKE UP
				
				if res["latency"] > 1:
					stall_amount = res["latency"] - 1
					msg = "Cache Miss: Memory Load Penalty (%d cycles)" % res["latency"]
		
		if stall_amount > 0:
			max_stall = stall_amount
			max_stall_msg = msg
			break # Stop here. Next cycle, memory_completed is true, so it will skip the bus and just grab the saved data!
		
		mem_wb_reg.append({
			"uop": uop,
			"result": result,
			"new_rsp": slot.get("new_rsp"),
			"flags": slot.get("flags"),
			"secondary_result": slot.get("secondary_result")
		})
		
		if uop.opcode in [Decoder.Opcode.ADD, Decoder.Opcode.SUB, Decoder.Opcode.CMP]:
			var op_name = Decoder.Opcode.find_key(uop.opcode)
			var flags_update = registers.get_flags_update(op_name, result, slot["val1"], slot.get("val2", 0))
			mem_wb_reg[-1]["flags"] = flags_update
		
		processed_count += 1
		
		if uop.opcode == Decoder.Opcode.RET:
			var target = slot.get("branch_target", 0)
			registers.rip = target
			if call_stack.size() > 0: call_stack.pop_back()
			branch_pending = false 
			flush()
			ex_mem_reg.clear() 
			break 
			
	for i in range(processed_count):
		if not ex_mem_reg.is_empty():
			ex_mem_reg.pop_front()

	if max_stall > 0:
		stall(max_stall, max_stall_msg)

func _stage_execute(cycle: int) -> void:
	branch_pending = false
	for slot in if_id_reg + id_ex_reg + ex_mem_reg + mem_wb_reg:
		var u = slot.get("uop")
		if u and u.opcode in [Decoder.Opcode.JE, Decoder.Opcode.JNE, Decoder.Opcode.JG, Decoder.Opcode.JL, Decoder.Opcode.JGE, Decoder.Opcode.JLE, Decoder.Opcode.JA, Decoder.Opcode.JB, Decoder.Opcode.JAE, Decoder.Opcode.JBE, Decoder.Opcode.JMP, Decoder.Opcode.CALL, Decoder.Opcode.RET]:
			branch_pending = true
			break

	var slots = id_ex_reg.duplicate()
	id_ex_reg.clear()
	
	for slot in slots:
		var uop = slot["uop"] as Decoder.MicroOperation
		var rip_val = slot["rip"]
		
		if flushed and uop.opcode != Decoder.Opcode.HALT:
			break
		var predicted_taken = slot.get("predicted_taken", false)
		
		# ---- Multi-cycle Execution Handling ----
		if not slot.get("execute_started", false):
			var lat = Decoder.get_execution_latency(uop.opcode)
			if uop.is_locked:
				lat += 15 # Atomic bus lock overhead
			if lat > 1:
				execute_cycles_remaining = lat - 1
				slot["execute_started"] = true
				
				# Push this instruction and ALL remaining instructions in this bundle back into id_ex_reg
				var idx = slots.find(slot)
				for j in range(idx, slots.size()):
					id_ex_reg.push_back(slots[j])
				
				# Stall this pipeline stage
				break
		# ----------------------------------------
		
		var result = 0
		var mem_addr = -1
		var mem_write_val = 0
		var secondary_result = null
		
		var mem_op = null
		if uop.dest_op and uop.dest_op.type in [Decoder.OperandType.MEMORY_ADDRESS, Decoder.OperandType.MEMORY_REGISTER_INDIRECT]:
			mem_op = uop.dest_op
		elif uop.src_op1 and uop.src_op1.type in [Decoder.OperandType.MEMORY_ADDRESS, Decoder.OperandType.MEMORY_REGISTER_INDIRECT]:
			mem_op = uop.src_op1
		elif uop.src_op2 and uop.src_op2.type in [Decoder.OperandType.MEMORY_ADDRESS, Decoder.OperandType.MEMORY_REGISTER_INDIRECT]:
			mem_op = uop.src_op2
			
		if mem_op:
			if mem_op.type == Decoder.OperandType.MEMORY_ADDRESS:
				mem_addr = mem_op.int_val
			else:
				var base_val = _get_forwarded_register(mem_op.value) if mem_op.value != "" else 0
				var index_val = _get_forwarded_register(mem_op.index_reg) if mem_op.index_reg != "" else 0
				mem_addr = base_val + (index_val * mem_op.scale) + mem_op.reg_offset

		var val1 = _get_operand_value(uop.src_op1)
		var val2 = _get_operand_value(uop.src_op2)
		
		var new_rsp = _get_forwarded_register("RSP")
		var flags = _get_forwarded_flags()
		
		match uop.opcode:
			Decoder.Opcode.MOV, Decoder.Opcode.MOVZX, Decoder.Opcode.MOVSX:
				result = val1
			Decoder.Opcode.CMOVE, Decoder.Opcode.CMOVNE, Decoder.Opcode.CMOVG, Decoder.Opcode.CMOVL:
				var cond = false
				match uop.opcode:
					Decoder.Opcode.CMOVE: cond = flags.zf
					Decoder.Opcode.CMOVNE: cond = not flags.zf
					Decoder.Opcode.CMOVG: cond = not flags.zf and (flags.sf == flags.of)
					Decoder.Opcode.CMOVL: cond = flags.sf != flags.of
				if cond:
					result = val1
				else:
					result = val2
			Decoder.Opcode.ADD: result = val2 + val1
			Decoder.Opcode.AND: result = val1 & val2
			Decoder.Opcode.OR: result = val1 | val2
			Decoder.Opcode.XOR: result = val1 ^ val2
			Decoder.Opcode.SHL, Decoder.Opcode.SAL: result = val1 << val2
			Decoder.Opcode.SHR, Decoder.Opcode.SAR: result = val1 >> val2
			Decoder.Opcode.SUB, Decoder.Opcode.CMP: result = val1 - val2
			Decoder.Opcode.PUSH:
				new_rsp -= 8
				mem_addr = new_rsp
				mem_write_val = val1
			Decoder.Opcode.POP, Decoder.Opcode.RET:
				mem_addr = _get_forwarded_register("RSP")
				new_rsp += 8
			Decoder.Opcode.CALL:
				new_rsp -= 8
				mem_addr = new_rsp
				mem_write_val = rip_val + 8
				var func_name = addr_to_symbol.get(val1, "sub_%X" % val1)
				call_stack.push_back({"name": func_name, "entry_addr": val1, "return_addr": rip_val + 8})
				registers.rip = val1
				branch_pending = false 
				flush()
				flushed = true
			Decoder.Opcode.JMP:
				registers.rip = val1
				branch_pending = false 
				flush()
				flushed = true
			Decoder.Opcode.JE, Decoder.Opcode.JNE, Decoder.Opcode.JG, Decoder.Opcode.JL, Decoder.Opcode.JGE, Decoder.Opcode.JLE, Decoder.Opcode.JA, Decoder.Opcode.JB, Decoder.Opcode.JAE, Decoder.Opcode.JBE:
				var actual = false
				match uop.opcode:
					Decoder.Opcode.JE: actual = flags.zf
					Decoder.Opcode.JNE: actual = not flags.zf
					Decoder.Opcode.JG: actual = not flags.zf and (flags.sf == flags.of)
					Decoder.Opcode.JL: actual = (flags.sf != flags.of)
					Decoder.Opcode.JGE: actual = (flags.sf == flags.of)
					Decoder.Opcode.JLE: actual = flags.zf or (flags.sf != flags.of)
					Decoder.Opcode.JA: actual = not flags.cf and not flags.zf
					Decoder.Opcode.JB: actual = flags.cf
					Decoder.Opcode.JAE: actual = not flags.cf
					Decoder.Opcode.JBE: actual = flags.cf or flags.zf
				branch_predictor.update(rip_val, actual, val1, predicted_taken)
				branch_pending = false 
				if actual != predicted_taken: 
					registers.rip = val1 if actual else rip_val + 8
					flush()
					flushed = true
			Decoder.Opcode.INC: result = val1 + 1
			Decoder.Opcode.DEC: result = val1 - 1
			Decoder.Opcode.NEG: result = -val1
			Decoder.Opcode.NOT: result = ~val1
			Decoder.Opcode.TEST: result = val1 & val2
			Decoder.Opcode.XCHG:
				result = val2
				secondary_result = val1
			Decoder.Opcode.HALT:
				result = rip_val
			Decoder.Opcode.IMUL: result = val2 * val1
			Decoder.Opcode.IDIV: result = val2 / val1 if val1 != 0 else 0
			Decoder.Opcode.SAR: result = val2 >> val1
			Decoder.Opcode.SAL: result = val2 << val1
			Decoder.Opcode.BT, Decoder.Opcode.BTS, Decoder.Opcode.BTR:
				var bit_pos = val1 % 64
				if flags == null: flags = _get_forwarded_flags().duplicate()
				flags["cf"] = ((val2 >> bit_pos) & 1) == 1
				result = val2
				if uop.opcode == Decoder.Opcode.BTS: result |= (1 << bit_pos)
				elif uop.opcode == Decoder.Opcode.BTR: result &= ~(1 << bit_pos)
			Decoder.Opcode.CMPXCHG:
				# In execute, just pass through the values.
				# Actual CMPXCHG logic happens in memory stage for atomicity.
				# val1 = RAX (forwarded), val2 = source register value
				result = val1 # Default: RAX value (overridden in memory stage)
				
		if uop.dest_op and uop.dest_op.type in [Decoder.OperandType.MEMORY_ADDRESS, Decoder.OperandType.MEMORY_REGISTER_INDIRECT]:
			mem_write_val = result
			
		var needs_flags = uop.opcode in [
			Decoder.Opcode.ADD, Decoder.Opcode.SUB, Decoder.Opcode.CMP, 
			Decoder.Opcode.MUL, Decoder.Opcode.IMUL, Decoder.Opcode.DIV, Decoder.Opcode.IDIV,
			Decoder.Opcode.AND, Decoder.Opcode.OR, Decoder.Opcode.XOR, 
			Decoder.Opcode.SHL, Decoder.Opcode.SHR, Decoder.Opcode.SAR, Decoder.Opcode.SAL,
			Decoder.Opcode.INC, Decoder.Opcode.DEC, Decoder.Opcode.NEG, Decoder.Opcode.NOT, 
			Decoder.Opcode.TEST, Decoder.Opcode.CMPXCHG
		]
		if needs_flags:
			var op_name = Decoder.Opcode.find_key(uop.opcode)
			flags = registers.get_flags_update(op_name, result, val1, val2)
		
		ex_mem_reg.append({
				"uop": uop,
				"result": result,
				"mem_addr": mem_addr,
				"mem_write_val": mem_write_val,
				"new_rsp": new_rsp if uop.opcode in [Decoder.Opcode.PUSH, Decoder.Opcode.POP, Decoder.Opcode.CALL, Decoder.Opcode.RET] else null,
				"flags": flags,
				"secondary_result": secondary_result,
				"rip_val": rip_val,
				"val1": val1,
				"val2": val2
			})
		
		if flushed:
			break 

func _stage_decode(cycle: int) -> void:
	if not id_ex_reg.is_empty(): 
		return 
		
	if if_id_reg.is_empty(): return
	
	var uops = []
	for slot in if_id_reg:
		uops.append({
			"uop": decoder.decode(slot["inst"]),
			"rip": slot["rip"],
			"predicted_taken": slot["predicted_taken"]
		})
		
	var to_issue = []
	var load_use_regs = []
	
	for ds in id_ex_reg + ex_mem_reg:
		var u = ds.get("uop")
		if u:
			if _is_memory_load(u):
				if u.dest_op and u.dest_op.type == Decoder.OperandType.REGISTER:
					load_use_regs.append(u.dest_op.value)
				if u.opcode == Decoder.Opcode.POP:
					load_use_regs.append(u.dest_op.value if u.dest_op else "RAX")

	for slot in uops:
		var uop = slot["uop"]
		var depends = false
		
		for src in [uop.src_op1, uop.src_op2]:
			if src and src.type == Decoder.OperandType.REGISTER:
				var canon_src = Registers.get_canonical_name(src.value)
				if canon_src in load_use_regs:
					depends = true
					break
		
		if not depends:
			for op in [uop.dest_op, uop.src_op1, uop.src_op2]:
				if op and op.type == Decoder.OperandType.MEMORY_REGISTER_INDIRECT:
					if op.value != "":
						if Registers.get_canonical_name(op.value) in load_use_regs:
							depends = true; break
					if op.index_reg != "":
						if Registers.get_canonical_name(op.index_reg) in load_use_regs:
							depends = true; break
		
		if depends: break
		
		var raw_regs = []
		for issued in to_issue:
			var iu = issued["uop"]
			if iu.dest_op and iu.dest_op.type == Decoder.OperandType.REGISTER:
				raw_regs.append(Registers.get_canonical_name(iu.dest_op.value))
			if iu.opcode == Decoder.Opcode.POP:
				raw_regs.append("rax") 
			if _is_stack_op(iu):
				raw_regs.append("rsp")
			if _writes_flags(iu.opcode):
				raw_regs.append("flags")

		for src in [uop.src_op1, uop.src_op2]:
			if src and src.type == Decoder.OperandType.REGISTER:
				if Registers.get_canonical_name(src.value) in raw_regs:
					depends = true; break
		
		if not depends and _needs_flags(uop.opcode):
			if "flags" in raw_regs:
				depends = true

		if not depends:
			for op in [uop.dest_op, uop.src_op1, uop.src_op2]:
				if op and op.type == Decoder.OperandType.MEMORY_REGISTER_INDIRECT:
					if op.value != "" and Registers.get_canonical_name(op.value) in raw_regs:
						depends = true; break
					if op.index_reg != "" and Registers.get_canonical_name(op.index_reg) in raw_regs:
						depends = true; break
		
		if not depends and _is_stack_op(uop):
			for issued in to_issue:
				if _is_stack_op(issued["uop"]):
					depends = true; break

		if not depends and _is_memory_load(uop):
			for ds in id_ex_reg + ex_mem_reg:
				if _is_memory_store(ds.get("uop")):
					depends = true; break
			if not depends:
				for issued in to_issue:
					if _is_memory_store(issued["uop"]):
						depends = true; break
					
		if depends:
			break 
			
		to_issue.append(slot)
		
		if _is_memory_load(uop):
			if uop.dest_op and uop.dest_op.type == Decoder.OperandType.REGISTER:
				load_use_regs.append(uop.dest_op.value)
			
	if to_issue.size() == 0 and uops.size() > 0:
		stall(1, "Data Hazard (RAW)")
		return
		
	for issued in to_issue:
		id_ex_reg.append(issued)
		
	var remaining = []
	for slot in if_id_reg:
		var was_issued = false
		for issued in to_issue:
			if slot["rip"] == issued["rip"]:
				was_issued = true
				break
		if not was_issued:
			remaining.append(slot)
	if_id_reg = remaining

func _stage_fetch(cycle: int) -> void:
	if branch_pending: return
	if if_id_reg.size() >= 2:
		return 
		
	var rip = registers.rip
	var fetched = 0
	
	if halted: return
	
	while if_id_reg.size() < 2 and fetched < 2:
		if instruction_memory.has(rip):
			var inst = instruction_memory[rip]
			var prediction = branch_predictor.predict(rip)
			var next_rip = rip + 8
			if prediction["taken"]:
				next_rip = prediction["target"]
				
			registers.rip = next_rip
			var decoded_uop = decoder.decode(inst)
			if_id_reg.append({
				"inst": inst,
				"rip": rip,
				"predicted_taken": prediction["taken"],
				"speculative": branch_pending
			})
			fetched += 1
			
			if prediction["taken"] or decoded_uop.opcode in [
				Decoder.Opcode.JE, Decoder.Opcode.JNE, Decoder.Opcode.JG, Decoder.Opcode.JL, 
				Decoder.Opcode.JGE, Decoder.Opcode.JLE, Decoder.Opcode.JA, Decoder.Opcode.JB, 
				Decoder.Opcode.JAE, Decoder.Opcode.JBE,
				Decoder.Opcode.JMP, Decoder.Opcode.CALL, Decoder.Opcode.RET
			]:
				branch_pending = true
				break
			rip = next_rip
		else:
			break

func _get_operand_value(op: Decoder.MicroOperand) -> int:
	if op == null: return 0
	match op.type:
		Decoder.OperandType.IMMEDIATE: return op.int_val
		Decoder.OperandType.REGISTER: return _get_forwarded_register(op.value)
		Decoder.OperandType.MEMORY_REGISTER_INDIRECT: return _get_forwarded_register(op.value)
	return 0

func _emit_state() -> void:
	var state = {
		"FETCH": _format_fetch_reg(if_id_reg + last_flushed_stage_data.get("FETCH", [])),
		"DECODE": _format_uop_reg(id_ex_reg + last_flushed_stage_data.get("DECODE", [])),
		"EXECUTE": _format_uop_reg(ex_mem_reg),
		"MEMORY": _format_uop_reg(ex_mem_reg), 
		"WRITEBACK": _format_uop_reg(mem_wb_reg),
		"STALL_REASON": stall_reason
	}
	pipeline_updated.emit(state)

func _format_reg(arr: Array, key: String) -> Array:
	var res = []
	for x in arr:
		res.append(_display_text(x.get(key, "")))
	return res

func _format_uop_reg(arr: Array) -> Array:
	var res = []
	for x in arr:
		if x.has("uop"):
			var entry = {
				"text": _display_text(x["uop"].original_text),
				"speculative": x.get("speculative", false),
				"discarded": x.get("discarded", false)
			}
			res.append(entry)
	return res

func _format_fetch_reg(arr: Array) -> Array:
	var res = []
	for x in arr:
		var entry = {
			"text": _display_text(x.get("inst", "")),
			"speculative": x.get("speculative", false),
			"discarded": x.get("discarded", false)
		}
		res.append(entry)
	return res

func _display_text(text: String) -> String:
	if text == "": return ""
	for addr in addr_to_symbol:
		var hex_str = "0x%X" % addr
		if text.contains(hex_str):
			text = text.replace(hex_str, addr_to_symbol[addr])
	return text

func reset() -> void:
	halted = false
	is_stalled = false
	stall_cycles_remaining = 0
	stall_reason = ""
	instructions_retired = 0
	total_cycles = 0
	stalled_cycles = 0
	
	if_id_reg.clear()
	id_ex_reg.clear()
	ex_mem_reg.clear()
	mem_wb_reg.clear()
	call_stack.clear()
	last_flushed_stage_data.clear()

func _get_forwarded_flags() -> Dictionary:
	for i in range(ex_mem_reg.size() - 1, -1, -1):
		var slot = ex_mem_reg[i]
		if slot.get("flags") != null:
			return slot["flags"]
			
	for i in range(mem_wb_reg.size() - 1, -1, -1):
		var slot = mem_wb_reg[i]
		if slot.get("flags") != null:
			return slot["flags"]
	
	return {
		"zf": registers.zf,
		"sf": registers.sf,
		"of": registers.of,
		"cf": registers.cf
	}

func _get_forwarded_register(reg_name: String) -> int:
	for i in range(ex_mem_reg.size() - 1, -1, -1):
		var slot = ex_mem_reg[i]
		var uop = slot.get("uop")
		if uop:
			var canon_dest = Registers.get_canonical_name(uop.dest_op.value if uop.dest_op and uop.dest_op.type == Decoder.OperandType.REGISTER else "")
			var canon_target = Registers.get_canonical_name(reg_name)
			
			if canon_target == "rsp" and slot.get("new_rsp") != null:
				return slot["new_rsp"]
			if canon_dest != "" and canon_dest == canon_target:
				return slot.get("result", 0)
			
			if uop.src_op2 and uop.src_op2.type == Decoder.OperandType.REGISTER:
				var canon_src2 = Registers.get_canonical_name(uop.src_op2.value)
				if canon_src2 == canon_target and slot.get("secondary_result") != null:
					return slot["secondary_result"]

	for i in range(mem_wb_reg.size() - 1, -1, -1):
		var slot = mem_wb_reg[i]
		var uop = slot.get("uop")
		if uop:
			var canon_dest = Registers.get_canonical_name(uop.dest_op.value if uop.dest_op and uop.dest_op.type == Decoder.OperandType.REGISTER else "")
			var canon_target = Registers.get_canonical_name(reg_name)
			
			if canon_target == "rsp" and slot.get("new_rsp") != null:
				return slot["new_rsp"]
			if canon_dest != "" and canon_dest == canon_target:
				return slot.get("result", 0)
			
			if uop.src_op2 and uop.src_op2.type == Decoder.OperandType.REGISTER:
				var canon_src2 = Registers.get_canonical_name(uop.src_op2.value)
				if canon_src2 == canon_target and slot.get("secondary_result") != null:
					return slot["secondary_result"]
				
	return registers.read_register(reg_name)

func _writes_flags(opcode: int) -> bool:
	return opcode in [
		Decoder.Opcode.ADD, Decoder.Opcode.SUB, Decoder.Opcode.CMP, 
		Decoder.Opcode.MUL, Decoder.Opcode.IMUL, Decoder.Opcode.DIV, Decoder.Opcode.IDIV,
		Decoder.Opcode.AND, Decoder.Opcode.OR, Decoder.Opcode.XOR, 
		Decoder.Opcode.SHL, Decoder.Opcode.SHR, Decoder.Opcode.SAR, Decoder.Opcode.SAL,
		Decoder.Opcode.INC, Decoder.Opcode.DEC, Decoder.Opcode.NEG, Decoder.Opcode.NOT, 
		Decoder.Opcode.TEST, Decoder.Opcode.BT, Decoder.Opcode.BTS, Decoder.Opcode.BTR,
		Decoder.Opcode.CMPXCHG
	]

func _needs_flags(opcode: int) -> bool:
	return opcode in [
		Decoder.Opcode.JE, Decoder.Opcode.JNE, Decoder.Opcode.JG, Decoder.Opcode.JL, 
		Decoder.Opcode.JGE, Decoder.Opcode.JLE, Decoder.Opcode.JA, Decoder.Opcode.JB, 
		Decoder.Opcode.JAE, Decoder.Opcode.JBE,
		Decoder.Opcode.CMOVE, Decoder.Opcode.CMOVNE, Decoder.Opcode.CMOVG, Decoder.Opcode.CMOVL
	]

func _is_memory_load(uop: Decoder.MicroOperation) -> bool:
	if not uop: return false
	return uop.opcode in [Decoder.Opcode.POP, Decoder.Opcode.RET] or \
		   (uop.src_op1 and uop.src_op1.type in [Decoder.OperandType.MEMORY_ADDRESS, Decoder.OperandType.MEMORY_REGISTER_INDIRECT]) or \
		   (uop.src_op2 and uop.src_op2.type in [Decoder.OperandType.MEMORY_ADDRESS, Decoder.OperandType.MEMORY_REGISTER_INDIRECT])

func _is_memory_store(uop: Decoder.MicroOperation) -> bool:
	if not uop: return false
	return uop.opcode in [Decoder.Opcode.PUSH, Decoder.Opcode.CALL] or \
		   (uop.dest_op and uop.dest_op.type in [Decoder.OperandType.MEMORY_ADDRESS, Decoder.OperandType.MEMORY_REGISTER_INDIRECT])

func _is_stack_op(uop: Decoder.MicroOperation) -> bool:
	if not uop: return false
	return uop.opcode in [Decoder.Opcode.PUSH, Decoder.Opcode.POP, Decoder.Opcode.CALL, Decoder.Opcode.RET]
