class_name OOOPipeline
extends Node

## Out-of-Order Execution Pipeline (Tomasulo's Algorithm)

@export var core_id: int = 0
@export var registers: Registers
@export var decoder: Decoder
@export var memory_bus: MemoryBus
@export var branch_predictor: BranchPredictor

# Tomasulo Components
var rob: ReorderBuffer
var rs: ReservationStations
var rat: RegisterAliasTable

var instruction_memory: Dictionary = {} 
var symbol_table: Dictionary = {}   
var addr_to_symbol: Dictionary = {} 
var call_stack: Array = []

# Fetch Queue
var instruction_queue: Array = []
var max_fetch_width: int = 2
var max_issue_width: int = 2
var max_queue_size: int = 8

# Execution Status (for UI tracking)
var executing_units: Array = []

var is_stalled: bool = false
var stall_cycles_remaining: int = 0
var stall_reason: String = ""
var has_halted: bool = false

# Metrics
var instructions_retired: int = 0
var total_cycles: int = 0
var stalled_cycles: int = 0

# Speculation tracking
var last_flushed_instructions: Array = []
var branch_in_flight: bool = false
var retirement_history: Array = []
const MAX_HISTORY = 100

signal pipeline_updated(stage_states: Dictionary)

func _ready() -> void:
	rob = ReorderBuffer.new()
	add_child(rob)
	rs = ReservationStations.new()
	add_child(rs)
	rat = RegisterAliasTable.new()
	add_child(rat)
	
func reset() -> void:
	_flush_machine()
	instructions_retired = 0
	total_cycles = 0
	stalled_cycles = 0
	stall_cycles_remaining = 0
	is_stalled = false
	stall_reason = ""

func tick(current_cycle: int) -> void:
	total_cycles += 1
	if stall_cycles_remaining > 0:
		stall_cycles_remaining -= 1
		stalled_cycles += 1
		if stall_cycles_remaining == 0:
			stall_reason = ""
		_emit_state()
		return
		
	if has_halted: return
		
	# Tomasulo progresses backwards to ensure data flows correctly in a single cycle simulation
	_stage_commit(current_cycle)
	if has_halted: return # Stop immediately if commit triggered a halt
	
	_stage_writeback(current_cycle)
	_stage_execute(current_cycle)
	_stage_issue(current_cycle)
	_stage_fetch(current_cycle)
	
	_calculate_utilization()
	
	_emit_state()
	
	var cur_rbx = registers.read_register("rbx")
	if cur_rbx < 0:
		_dump_architectural_failure("NEGATIVE RBX", cur_rbx)
	
	last_flushed_instructions.clear()

func _calculate_utilization() -> void:
	var is_working = false
	
	if executing_units.size() > 0:
		is_working = true
	elif not instruction_queue.is_empty():
		is_working = true
	elif not rob.is_empty():
		is_working = true
		
	if not is_working:
		if rob.is_empty() and instruction_queue.is_empty() and executing_units.is_empty():
			pass
		else:
			stalled_cycles += 1

func load_program(start_address: int, instructions: Array[String]) -> void:
	instruction_memory.clear()
	symbol_table.clear()
	addr_to_symbol.clear()
	call_stack.clear()
	
	instruction_queue.clear()
	rob.reset()
	rs.reset()
	rat.reset()
	executing_units.clear()
	has_halted = false
	
	var clean_instructions: Array[String] = []
	var current_addr = start_address
	
	for inst in instructions:
		var trimmed = inst.strip_edges()
		if trimmed == "" or trimmed.begins_with(";"): continue
		
		var comment_pos = trimmed.find(";")
		if comment_pos != -1:
			trimmed = trimmed.substr(0, comment_pos).strip_edges()
		if trimmed == "": continue
		
		var colon_pos = trimmed.find(":")
		if colon_pos != -1:
			var label = trimmed.substr(0, colon_pos).strip_edges().to_upper()
			symbol_table[label] = current_addr
			addr_to_symbol[current_addr] = label
			
			var instruction_part = trimmed.substr(colon_pos + 1).strip_edges()
			if instruction_part != "":
				clean_instructions.append(instruction_part)
				current_addr += 8
		else:
			clean_instructions.append(trimmed)
			current_addr += 8
	
	current_addr = start_address
	for i in range(clean_instructions.size()):
		var inst = clean_instructions[i]
		var resolved = _resolve_labels(inst)
		instruction_memory[current_addr] = resolved
		current_addr += 8
	
	registers.rip = start_address
	last_flushed_instructions.clear()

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

func stall(cycles: int, reason: String = "") -> void:
	stall_cycles_remaining = cycles
	stall_reason = reason

# --- Tomasulo Stages ---

func _stage_commit(cycle: int) -> void:
	branch_in_flight = false
	for entry in rob.entries:
		if entry["valid"] and entry["uop"].opcode in [Decoder.Opcode.JE, Decoder.Opcode.JNE, Decoder.Opcode.JG, Decoder.Opcode.JL, Decoder.Opcode.JGE, Decoder.Opcode.JLE, Decoder.Opcode.JA, Decoder.Opcode.JB, Decoder.Opcode.JAE, Decoder.Opcode.JBE, Decoder.Opcode.JMP, Decoder.Opcode.CALL, Decoder.Opcode.RET]:
			branch_in_flight = true
			break

	var committed = 0
	var max_commit_width = 2
	
	while committed < max_commit_width:
		var check_rbx = registers.read_register("rbx")
		if check_rbx < 0:
			_dump_architectural_failure("NEGATIVE RBX", check_rbx)
			return
			
		if not rob.can_commit():
			break
			
		var commit_idx = rob.head
		var entry = rob.entries[commit_idx]
		var uop = entry["uop"]
		
		if entry["is_store"] and not uop.is_locked and not entry["commit_started"]:
			var lat = memory_bus.request_write_sized(core_id, entry["store_addr"], entry["store_val"], uop.data_size, cycle)
			entry["commit_started"] = true
			if lat > 1:
				stall(lat - 1, "Cache Miss: Store Penalty")
				return
		
		if entry["dest_reg"] != "":
			registers.write_register(entry["dest_reg"], entry["value"])
			rat.clear_alias(Registers.get_canonical_name(entry["dest_reg"]), commit_idx)
			
		if entry["secondary_dest_reg"] != "":
			registers.write_register(entry["secondary_dest_reg"], entry["secondary_value"])
			rat.clear_alias(Registers.get_canonical_name(entry["secondary_dest_reg"]), commit_idx)
			
		if entry.get("has_flags", false):
			registers.zf = entry["zf"]
			registers.sf = entry["sf"]
			registers.of = entry["of"]
			registers.cf = entry.get("cf", registers.cf)
			
		# ---- LOCK prefix: atomic read-modify-write at commit ----
		if uop.is_locked and not entry.get("lock_committed", false):
			entry["lock_committed"] = true
			var lock_addr = uop.dest_op.int_val if uop.dest_op.type == Decoder.OperandType.MEMORY_ADDRESS else \
							registers.read_register(uop.dest_op.value)
			var d_size = uop.data_size
			
			if uop.opcode == Decoder.Opcode.CMPXCHG:
				var lock_lat = memory_bus.request_lock(core_id, lock_addr)
				var read_res = memory_bus.request_read_sized(core_id, lock_addr, d_size, cycle)
				var mem_val = read_res["data"]
				var rax_val = registers.read_register("RAX")
				var total_lat = lock_lat + read_res["latency"]
				
				var cmp_result = 0
				if mem_val == rax_val:
					# Success: Write entry["src_operand"] to memory
					var w_lat = memory_bus.request_write_sized(core_id, lock_addr, entry.get("src_operand", 0), d_size, cycle)
					total_lat += w_lat
					var f = registers.get_flags_update("CMP", 0, rax_val, mem_val) # zf=1
					registers.zf = f["zf"]; registers.sf = f["sf"]
				else:
					# Failure: Load mem_val into RAX
					registers.write_register("rax", mem_val)
					var f = registers.get_flags_update("CMP", rax_val - mem_val, rax_val, mem_val) # zf=0
					registers.zf = f["zf"]; registers.sf = f["sf"]
					cmp_result = -1
					
				var f = { "zf": cmp_result == 0, "sf": false }
				var flush_needed = false
				
				if entry.get("has_flags", false):
					if entry.get("zf", false) != f["zf"] or entry.get("sf", false) != f["sf"]:
						flush_needed = true
					# Also update architectural registers
					registers.zf = f["zf"]
					registers.sf = f["sf"]
				else:
					flush_needed = true
					registers.zf = f["zf"]
					registers.sf = f["sf"]
				
				if entry.get("has_flags", false):
					registers.zf = f["zf"]
					registers.sf = f["sf"]
					if entry.get("zf", false) != f["zf"] or entry.get("sf", false) != f["sf"]:
						flush_needed = true
				else:
					flush_needed = true
					
				if flush_needed:
					_flush_machine(true)
					registers.rip = entry["rip"] + 8
				
				if total_lat > 1:
					stall(total_lat - 1, "Bus Lock: CMPXCHG Penalty")
					return
					
				memory_bus.release_lock(core_id)
				
			else:
				var lock_lat = memory_bus.request_lock(core_id, lock_addr)
				var read_res = memory_bus.request_read_sized(core_id, lock_addr, d_size, cycle)
				var mem_val = read_res["data"]
				var total_lat = lock_lat + read_res["latency"]
				
				var result = 0
				var update_flags = false
				match uop.opcode:
					Decoder.Opcode.ADD:
						result = mem_val + entry.get("src_operand", 0)
						print("LOCK ADD: mem_val=%d, src_operand=%d, result=%d" % [mem_val, entry.get("src_operand", 0), result])
						update_flags = true
					Decoder.Opcode.SUB:
						result = mem_val - entry.get("src_operand", 0)
						update_flags = true
					Decoder.Opcode.AND:
						result = mem_val & entry.get("src_operand", 0)
						update_flags = true
					Decoder.Opcode.OR:
						result = mem_val | entry.get("src_operand", 0)
						update_flags = true
					Decoder.Opcode.XOR:
						result = mem_val ^ entry.get("src_operand", 0)
						update_flags = true
					Decoder.Opcode.INC:
						result = mem_val + 1
						print("LOCK INC: mem_val=%d, result=%d" % [mem_val, result])
						update_flags = true
					Decoder.Opcode.DEC:
						result = mem_val - 1
						update_flags = true
						
				var w_lat = memory_bus.request_write_sized(core_id, lock_addr, result, d_size, cycle)
				total_lat += w_lat
				
				if update_flags:
					var op_name = Decoder.Opcode.find_key(uop.opcode)
					var f = registers.get_flags_update(op_name, result, entry["value"], mem_val)
					if entry.get("has_flags", false):
						registers.zf = f["zf"]
						registers.sf = f["sf"]
						if entry.get("zf", false) != f["zf"] or entry.get("sf", false) != f["sf"]:
							_flush_machine(true)
							registers.rip = entry["rip"] + 8
							
				if total_lat > 1:
					stall(total_lat - 1, "Bus Lock: RMW Penalty")
					return
					
				memory_bus.release_lock(core_id)
		# ---------------------------------------------------------

		
		if uop.opcode in [Decoder.Opcode.JE, Decoder.Opcode.JNE, Decoder.Opcode.JG, Decoder.Opcode.JL, Decoder.Opcode.JGE, Decoder.Opcode.JLE, Decoder.Opcode.JA, Decoder.Opcode.JB, Decoder.Opcode.JAE, Decoder.Opcode.JBE, Decoder.Opcode.JMP, Decoder.Opcode.CALL, Decoder.Opcode.RET]:
			if entry.has("actual_branch_result"):
				var actual_taken = entry["actual_branch_result"]
				var actual_target = entry["actual_branch_target"]
				var pred = entry["branch_prediction"]
				
				var predicted_taken = false
				var predicted_target = 0
				if pred:
					predicted_taken = pred["taken"]
					predicted_target = pred["target"]
				
				var mismatch = (actual_taken != predicted_taken) or (actual_taken and actual_target != predicted_target)
				
				if mismatch:
					var recovery_rip = actual_target if actual_taken else (entry["rip"] + 8)
					
					rob.commit()
					instructions_retired += 1
					
					_flush_machine()
					
					registers.rip = recovery_rip
					return 
		
		if uop.opcode == Decoder.Opcode.HALT:
			has_halted = true
			_flush_machine(false)
		
		var op_name_key = Decoder.Opcode.find_key(uop.opcode)
		var op_name = op_name_key if op_name_key != null else "UNK"
		var h = {
			"cycle": total_cycles,
			"inst": entry["inst"],
			"rip": entry["rip"],
			"val": entry["value"],
			"sec_val": entry["secondary_value"],
			"zf": entry["zf"], "sf": entry["sf"], "of": entry["of"], "cf": entry["cf"],
			"has_flags": entry["has_flags"],
			"actual_taken": entry.get("actual_branch_result", false),
			"is_branch": uop.opcode in [Decoder.Opcode.JE, Decoder.Opcode.JNE, Decoder.Opcode.JG, Decoder.Opcode.JL, Decoder.Opcode.JGE, Decoder.Opcode.JLE, Decoder.Opcode.JA, Decoder.Opcode.JB, Decoder.Opcode.JAE, Decoder.Opcode.JBE]
		}
		retirement_history.append(h)
		if retirement_history.size() > MAX_HISTORY: retirement_history.remove_at(0)

		rob.commit()
		instructions_retired += 1
		committed += 1

func _stage_writeback(cycle: int) -> void:
	if has_halted: return
	var still_executing = []
	for exe in executing_units:
		if exe["cycles_remaining"] > 0:
			exe["cycles_remaining"] -= 1
			still_executing.append(exe)
		else:
			var rs_node = exe["rs_node"]
			var rob_idx = rs_node["Dest"]
			var value = exe["result"]
			var secondary_val = exe.get("secondary_result", 0)
			var entry = rob.entries[rob_idx]
			
			var is_store = false
			var store_addr = 0
			var store_val = 0
			
			if rs_node["type"] == ReservationStations.RSType.BRANCH:
				rob.update_branch_result(rob_idx, exe["branch_taken"], exe["branch_target"])
			elif rs_node["type"] == ReservationStations.RSType.STORE:
				is_store = true
				store_addr = exe["store_addr"]
				store_val = rs_node["Vj"]
				if rs_node["uop"].opcode == Decoder.Opcode.CALL:
					rob.update_branch_result(rob_idx, exe["branch_taken"], exe["branch_target"])
					store_val = rs_node["rip"] + 8
			elif rs_node["type"] == ReservationStations.RSType.LOAD:
				if rs_node["uop"].opcode == Decoder.Opcode.RET:
					rob.update_branch_result(rob_idx, exe["branch_taken"], exe["branch_target"])
			
			entry["value"] = value
			entry["secondary_value"] = secondary_val
			entry["src_operand"] = exe["src_operand"]
			entry["is_store"] = is_store
			entry["store_addr"] = store_addr
			entry["store_val"] = store_val
			entry["ready"] = true
			
			rs.broadcast_cdb(rob_idx, value, entry["version"], false)
			if entry["secondary_dest_reg"] != "" or entry["has_flags"]:
				rs.broadcast_cdb(rob_idx, secondary_val, entry["version"], true)
				
			rs.free_station(rs_node["name"])
			
	executing_units = still_executing

func _stage_execute(cycle: int) -> void:
	if has_halted: return
	var ready_instructions = rs.get_ready_instructions()
	
	for r in ready_instructions:
		var is_executing = false
		for e in executing_units:
			if e["rs_node"] == r:
				is_executing = true
				break
		if is_executing: continue
		
		var uop = r["uop"]
		var latency = Decoder.get_execution_latency(uop.opcode)
		var result = 0
		var branch_taken = false
		var branch_target = 0
		var secondary_result = 0
		var mem_addr = 0
		var update_flags = false
		
		if r["type"] == ReservationStations.RSType.ALU:
			update_flags = false
			
			match uop.opcode:
				Decoder.Opcode.ADD: 
					result = r["Vj"] + r["Vk"]
					update_flags = true
				Decoder.Opcode.SUB, Decoder.Opcode.CMP: 
					result = r["Vj"] - r["Vk"]
					update_flags = true
				Decoder.Opcode.AND, Decoder.Opcode.TEST:
					result = r["Vj"] & r["Vk"]
					update_flags = true
				Decoder.Opcode.OR:
					result = r["Vj"] | r["Vk"]
					update_flags = true
				Decoder.Opcode.XOR:
					result = r["Vj"] ^ r["Vk"]
					update_flags = true
				Decoder.Opcode.MOV, Decoder.Opcode.MOVZX, Decoder.Opcode.MOVSX: result = r["Vj"]
				Decoder.Opcode.INC: 
					result = r["Vj"] + 1
					update_flags = true
				Decoder.Opcode.DEC: 
					result = r["Vj"] - 1
					update_flags = true
				Decoder.Opcode.IMUL: 
					result = r["Vj"] * r["Vk"]
				Decoder.Opcode.IDIV: 
					result = r["Vk"] / r["Vj"] if r["Vj"] != 0 else 0
				Decoder.Opcode.CMOVE, Decoder.Opcode.CMOVNE, Decoder.Opcode.CMOVG, Decoder.Opcode.CMOVL:
					var cond = false
					var f_flags = r.get("Vl", 0) 
					var f_zf = (f_flags & 1) != 0
					var f_sf = (f_flags & 2) != 0
					var f_of = (f_flags & 4) != 0
					match uop.opcode:
						Decoder.Opcode.CMOVE: cond = f_zf
						Decoder.Opcode.CMOVNE: cond = not f_zf
						Decoder.Opcode.CMOVG: cond = not f_zf and (f_sf == f_of)
						Decoder.Opcode.CMOVL: cond = f_sf != f_of
					if cond:
						result = r["Vj"]
					else:
						result = r["Vk"]
				Decoder.Opcode.SAR:
					result = r["Vj"] >> r["Vk"]
					update_flags = true
				Decoder.Opcode.SAL, Decoder.Opcode.SHL:
					result = r["Vj"] << r["Vk"]
					update_flags = true
				Decoder.Opcode.SHR:
					result = (r["Vj"] & -1) >> r["Vk"]
					update_flags = true
				Decoder.Opcode.HALT, Decoder.Opcode.NOP:
					result = 0
					update_flags = false
				Decoder.Opcode.BT, Decoder.Opcode.BTS, Decoder.Opcode.BTR:
					var bit_pos = r["Vj"] % 64
					var val = r["Vk"]
					var cf = ((val >> bit_pos) & 1) == 1
					result = val
					if uop.opcode == Decoder.Opcode.BTS: result |= (1 << bit_pos)
					elif uop.opcode == Decoder.Opcode.BTR: result &= ~(1 << bit_pos)
					
					var rob_idx = r["Dest"]
					rob.entries[rob_idx]["has_flags"] = true
					rob.entries[rob_idx]["cf"] = cf
					secondary_result = (1 if rob.entries[rob_idx]["zf"] else 0) | (8 if cf else 0)
				
			if update_flags:
				var rob_idx = r["Dest"]
				rob.entries[rob_idx]["has_flags"] = true
				
				var op_name = ""
				for key in Decoder.Opcode.keys():
					if Decoder.Opcode[key] == uop.opcode:
						op_name = key
						break
						
				if op_name != "":
					var f = registers.get_flags_update(op_name, result, r["Vj"], r["Vk"])
					rob.entries[rob_idx]["zf"] = f["zf"]
					rob.entries[rob_idx]["sf"] = f["sf"]
					rob.entries[rob_idx]["of"] = f["of"]
					rob.entries[rob_idx]["cf"] = f["cf"]
					
					var packed = 0
					if f["zf"]: packed |= 1
					if f["sf"]: packed |= 2
					if f["of"]: packed |= 4
					if f["cf"]: packed |= 8
					secondary_result = packed
				
		elif r["type"] == ReservationStations.RSType.BRANCH:
			var packed_flags = r["Vk"]
			var f_zf = (packed_flags & 1) != 0
			var f_sf = (packed_flags & 2) != 0
			var f_of = (packed_flags & 4) != 0
			var f_cf = (packed_flags & 8) != 0
			
			match uop.opcode:
				Decoder.Opcode.JMP: branch_taken = true
				Decoder.Opcode.JE: branch_taken = f_zf
				Decoder.Opcode.JNE: branch_taken = not f_zf
				Decoder.Opcode.JG: branch_taken = not f_zf and (f_sf == f_of)
				Decoder.Opcode.JL: branch_taken = (f_sf != f_of)
				Decoder.Opcode.JGE: branch_taken = (f_sf == f_of)
				Decoder.Opcode.JLE: branch_taken = f_zf or (f_sf != f_of)
				Decoder.Opcode.JA: branch_taken = not f_cf and not f_zf
				Decoder.Opcode.JB: branch_taken = f_cf
				Decoder.Opcode.JAE: branch_taken = not f_cf
				Decoder.Opcode.JBE: branch_taken = f_cf or f_zf
				
			branch_target = r["Vj"]
			latency = 1
			
		elif r["type"] == ReservationStations.RSType.LOAD or r["type"] == ReservationStations.RSType.STORE:
			latency += 1 # AGU Calculation Latency
			if uop.opcode in [Decoder.Opcode.PUSH, Decoder.Opcode.POP, Decoder.Opcode.CALL, Decoder.Opcode.RET]:
				pass
			else:
				var base = r["Vk"]
				var index = r["Vl"]
				var mem_op = uop.dest_op if r["type"] == ReservationStations.RSType.STORE else (uop.src_op1 if uop.src_op1 and uop.src_op1.type == Decoder.OperandType.MEMORY_REGISTER_INDIRECT else uop.src_op2)
				var scale = mem_op.scale if mem_op else 1
				mem_addr = base + (index * scale) + r.get("A", 0) 
				
			if r["type"] == ReservationStations.RSType.STORE:
				match uop.opcode:
					Decoder.Opcode.PUSH:
						result = r["Vk"] - 8 
						mem_addr = result
					Decoder.Opcode.CALL:
						result = r["Vk"] - 8 
						mem_addr = result
						branch_taken = true
						branch_target = r["Vj"]
					_:
						pass
				
				# TELL ROB THE AGU IS FINISHED SO LOADS CAN BYPASS
				rob.update_store_addr(r["Dest"], mem_addr)
						
			elif r["type"] == ReservationStations.RSType.LOAD:
				if uop.opcode in [Decoder.Opcode.POP, Decoder.Opcode.RET]:
					mem_addr = r["Vk"] 
					
				var conflict = rob.check_store_conflict(r["Dest"], mem_addr)
				var loaded_data = 0
				if conflict["status"] == "FORWARD":
					loaded_data = conflict["value"]
					latency += 1 # Forwarding latency
				elif conflict["status"] == "STALL":
					continue
				else:
					var res = memory_bus.request_read_sized(core_id, mem_addr, uop.data_size, cycle)
					latency += res["latency"] # Add cache latency to AGU latency
					loaded_data = res["data"]
				
				if uop.opcode == Decoder.Opcode.POP:
					result = loaded_data          
					secondary_result = r["Vk"] + 8
				elif uop.opcode == Decoder.Opcode.RET:
					result = r["Vk"] + 8          
					branch_taken = true
					branch_target = loaded_data  
				else:
					match uop.opcode:
						Decoder.Opcode.MOVZX:
							result = loaded_data 
						Decoder.Opcode.MOVSX:
							var shift = (8 - uop.data_size) * 8
							result = (loaded_data << shift) >> shift
						Decoder.Opcode.ADD:
							result = r["Vj"] + loaded_data
							update_flags = true
						Decoder.Opcode.SUB, Decoder.Opcode.CMP:
							result = r["Vj"] - loaded_data
							update_flags = true
						Decoder.Opcode.INC:
							result = loaded_data + 1
							update_flags = true
						Decoder.Opcode.DEC:
							result = loaded_data - 1
							update_flags = true
						_:
							result = loaded_data
					
					if update_flags:
						var rob_idx = r["Dest"]
						rob.entries[rob_idx]["has_flags"] = true
						var op_name_key = Decoder.Opcode.find_key(uop.opcode)
						var op_name = op_name_key if op_name_key != null else "UNK"
						var f = registers.get_flags_update(op_name, result, r["Vj"], loaded_data)
						rob.entries[rob_idx].merge(f, true)
						
						var packed = 0
						if f["zf"]: packed |= 1
						if f["sf"]: packed |= 2
						if f["of"]: packed |= 4
						if f["cf"]: packed |= 8
						secondary_result = packed
			
		if uop.opcode in [Decoder.Opcode.JMP, Decoder.Opcode.JE, Decoder.Opcode.JNE, Decoder.Opcode.JG, Decoder.Opcode.JL, Decoder.Opcode.JGE, Decoder.Opcode.JLE, Decoder.Opcode.JA, Decoder.Opcode.JB, Decoder.Opcode.JAE, Decoder.Opcode.JBE, Decoder.Opcode.CALL, Decoder.Opcode.RET]:
			var entry = rob.entries[r["Dest"]]
			var pred_taken_at_issue = false
			if entry["branch_prediction"]:
				pred_taken_at_issue = entry["branch_prediction"]["taken"]
			branch_predictor.update(r["rip"], branch_taken, branch_target, pred_taken_at_issue)
			
		if uop.is_locked:
			latency += 15 # Atomic bus lock overhead
			
		var src_op = r["Vj"]
			
		executing_units.append({
			"rs_node": r,
			"cycles_remaining": latency,
			"total_latency": latency,
			"result": result,
			"secondary_result": secondary_result,
			"branch_taken": branch_taken,
			"branch_target": branch_target,
			"src_operand": src_op,
			"is_store": (r["type"] == ReservationStations.RSType.STORE),
			"store_addr": mem_addr,
			"store_val": r["Vj"] if uop.opcode != Decoder.Opcode.CALL else (r["rip"] + 8)
		})

func _stage_issue(cycle: int) -> void:
	if has_halted: return
	var issued = 0
	
	while issued < max_issue_width and not instruction_queue.is_empty():
		var slot = instruction_queue[0]
		
		if slot.has("decode_cycles_remaining") and slot["decode_cycles_remaining"] > 0:
			slot["decode_cycles_remaining"] -= 1
			break # Wait until decode is finished
			
		var uop = slot["uop"]
		var rip = slot["rip"]
		
		if rob.is_full(): break 
		
		var rs_type = ReservationStations.RSType.ALU
		if uop.opcode in [Decoder.Opcode.JMP, Decoder.Opcode.JE, Decoder.Opcode.JNE, Decoder.Opcode.JG, Decoder.Opcode.JL, Decoder.Opcode.JGE, Decoder.Opcode.JLE, Decoder.Opcode.JA, Decoder.Opcode.JB, Decoder.Opcode.JAE, Decoder.Opcode.JBE]:
			rs_type = ReservationStations.RSType.BRANCH
		elif uop.opcode in [Decoder.Opcode.PUSH, Decoder.Opcode.CALL]:
			rs_type = ReservationStations.RSType.STORE
		elif uop.opcode in [Decoder.Opcode.POP, Decoder.Opcode.RET]:
			rs_type = ReservationStations.RSType.LOAD
		elif uop.dest_op and uop.dest_op.type in [Decoder.OperandType.MEMORY_ADDRESS, Decoder.OperandType.MEMORY_REGISTER_INDIRECT]:
			rs_type = ReservationStations.RSType.STORE
		elif (uop.src_op1 and uop.src_op1.type in [Decoder.OperandType.MEMORY_REGISTER_INDIRECT, Decoder.OperandType.MEMORY_ADDRESS]) or (uop.src_op2 and uop.src_op2.type in [Decoder.OperandType.MEMORY_REGISTER_INDIRECT, Decoder.OperandType.MEMORY_ADDRESS]):
			rs_type = ReservationStations.RSType.LOAD
			
		var free_rs = rs.get_free_station(rs_type)
		if free_rs.is_empty(): break 
		
		var rob_idx = rob.allocate(slot["inst"], rip, uop, slot["predicted_taken"])
		var rob_version = rob.entries[rob_idx]["version"]
		
		var vj = 0
		var vk = 0 
		var qj = -1
		var qk = -1
		var qj_sec = false
		var qk_sec = false
		var qj_ver = -1
		var qk_ver = -1
		var mem_A = 0
		var vl = 0
		var ql = -1
		var ql_sec = false
		var ql_ver = -1
		
		if uop.is_locked:
			print("LOCK ISSUE: dest=%s, src1=%s, src2=%s" % [
				uop.dest_op.value if uop.dest_op else "null",
				uop.src_op1.value if uop.src_op1 else "null",
				uop.src_op2.value if uop.src_op2 else "null"
			])
		
		var mem_op = null
		if rs_type == ReservationStations.RSType.LOAD:
			if uop.src_op1 and uop.src_op1.type in [Decoder.OperandType.MEMORY_REGISTER_INDIRECT, Decoder.OperandType.MEMORY_ADDRESS]:
				mem_op = uop.src_op1
			elif uop.src_op2 and uop.src_op2.type in [Decoder.OperandType.MEMORY_REGISTER_INDIRECT, Decoder.OperandType.MEMORY_ADDRESS]:
				mem_op = uop.src_op2
		elif rs_type == ReservationStations.RSType.STORE:
			mem_op = uop.dest_op
			
		if uop.src_op1 and uop.src_op1.type != Decoder.OperandType.MEMORY_REGISTER_INDIRECT:
			if uop.src_op1.type == Decoder.OperandType.IMMEDIATE:
				vj = uop.src_op1.int_val
			elif uop.src_op1.type == Decoder.OperandType.REGISTER:
				var alias = rat.get_alias(Registers.get_canonical_name(uop.src_op1.value))
				var is_valid = (alias["idx"] != -1 and rob.entries[alias["idx"]]["version"] == alias["version"] and rob.entries[alias["idx"]]["valid"])
				if uop.is_locked:
					print("LOCK ISSUE: src1=%s, alias=%s, valid=%s" % [uop.src_op1.value, alias, is_valid])
					
				if is_valid:
					if rob.entries[alias["idx"]]["ready"]:
						vj = rob.entries[alias["idx"]][ "secondary_value" if alias["sec"] else "value"]
						if uop.is_locked: print("LOCK ISSUE: read vj=%d from ready ROB entry" % vj)
					else:
						qj = alias["idx"]; qj_sec = alias["sec"]; qj_ver = alias["version"]
						if uop.is_locked: print("LOCK ISSUE: waiting on qj=%d" % qj)
				else:
					vj = registers.read_register(uop.src_op1.value)
					if uop.is_locked: print("LOCK ISSUE: read vj=%d from arch register" % vj)
		elif uop.dest_op and uop.dest_op.type == Decoder.OperandType.REGISTER and uop.opcode not in [Decoder.Opcode.MOV, Decoder.Opcode.MOVZX, Decoder.Opcode.MOVSX]:
			var alias = rat.get_alias(Registers.get_canonical_name(uop.dest_op.value))
			if alias["idx"] != -1 and rob.entries[alias["idx"]]["version"] == alias["version"] and rob.entries[alias["idx"]]["valid"]:
				if rob.entries[alias["idx"]]["ready"]:
					vj = rob.entries[alias["idx"]][ "secondary_value" if alias["sec"] else "value"]
				else:
					qj = alias["idx"]; qj_sec = alias["sec"]; qj_ver = alias["version"]
			else:
				vj = registers.read_register(uop.dest_op.value)
					
		if uop.src_op2:
			var target_is_vj = (uop.src_op1 and uop.src_op1.type in [Decoder.OperandType.MEMORY_ADDRESS, Decoder.OperandType.MEMORY_REGISTER_INDIRECT])
			if uop.src_op2.type == Decoder.OperandType.IMMEDIATE:
				if target_is_vj: vj = uop.src_op2.int_val
				else: vk = uop.src_op2.int_val
			elif uop.src_op2.type == Decoder.OperandType.REGISTER:
				var alias = rat.get_alias(Registers.get_canonical_name(uop.src_op2.value))
				if alias["idx"] != -1 and rob.entries[alias["idx"]]["version"] == alias["version"] and rob.entries[alias["idx"]]["valid"]:
					if rob.entries[alias["idx"]]["ready"]:
						if target_is_vj: vj = rob.entries[alias["idx"]][ "secondary_value" if alias["sec"] else "value"]
						else: vk = rob.entries[alias["idx"]][ "secondary_value" if alias["sec"] else "value"]
					else:
						if target_is_vj: qj = alias["idx"]; qj_sec = alias["sec"]; qj_ver = alias["version"]
						else: qk = alias["idx"]; qk_sec = alias["sec"]; qk_ver = alias["version"]
				else:
					if target_is_vj: vj = registers.read_register(uop.src_op2.value)
					else: vk = registers.read_register(uop.src_op2.value)
					
		if mem_op:
			mem_A = mem_op.int_val if mem_op.type == Decoder.OperandType.MEMORY_ADDRESS else mem_op.reg_offset
			if mem_op.type == Decoder.OperandType.MEMORY_REGISTER_INDIRECT and mem_op.value != "":
				var alias = rat.get_alias(Registers.get_canonical_name(mem_op.value))
				if alias["idx"] != -1 and rob.entries[alias["idx"]]["version"] == alias["version"] and rob.entries[alias["idx"]]["valid"]:
					if rob.entries[alias["idx"]]["ready"]:
						vk = rob.entries[alias["idx"]][ "secondary_value" if alias["sec"] else "value"]
					else:
						qk = alias["idx"]; qk_sec = alias["sec"]; qk_ver = alias["version"]
				else:
					vk = registers.read_register(mem_op.value)
			
			if mem_op.index_reg != "":
				var alias = rat.get_alias(Registers.get_canonical_name(mem_op.index_reg))
				if alias["idx"] != -1 and rob.entries[alias["idx"]]["version"] == alias["version"] and rob.entries[alias["idx"]]["valid"]:
					if rob.entries[alias["idx"]]["ready"]:
						vl = rob.entries[alias["idx"]][ "secondary_value" if alias["sec"] else "value"]
					else:
						ql = alias["idx"]; ql_sec = alias["sec"]; ql_ver = alias["version"]
				else:
					vl = registers.read_register(mem_op.index_reg)

		var op_name_key = Decoder.Opcode.find_key(uop.opcode)
		var op_name = op_name_key if op_name_key != null else "UNK"
		
		var success = false
		
		if uop.opcode in [Decoder.Opcode.JE, Decoder.Opcode.JNE, Decoder.Opcode.JG, Decoder.Opcode.JL, Decoder.Opcode.JGE, Decoder.Opcode.JLE, Decoder.Opcode.JA, Decoder.Opcode.JB, Decoder.Opcode.JAE, Decoder.Opcode.JBE]:
			vj = 0
			qj = -1
			qj_sec = false
			qj_ver = -1
			if uop.src_op1 and uop.src_op1.type == Decoder.OperandType.REGISTER: 
				var alias = rat.get_alias(Registers.get_canonical_name(uop.src_op1.value))
				if alias["idx"] != -1 and rob.entries[alias["idx"]]["version"] == alias["version"] and rob.entries[alias["idx"]]["valid"]:
					if rob.entries[alias["idx"]]["ready"]:
						vj = rob.entries[alias["idx"]][ "secondary_value" if alias["sec"] else "value"]
					else:
						qj = alias["idx"]; qj_sec = alias["sec"]; qj_ver = alias["version"]
				else:
					vj = registers.read_register(uop.src_op1.value)
			elif uop.src_op1 and uop.src_op1.type == Decoder.OperandType.IMMEDIATE: 
				vj = uop.src_op1.int_val
			
			vk = 0
			qk = -1
			qk_sec = true 
			qk_ver = -1
			var f_alias = rat.get_alias("flags")
			if f_alias["idx"] != -1 and rob.entries[f_alias["idx"]]["version"] == f_alias["version"] and rob.entries[f_alias["idx"]]["valid"]:
				if rob.entries[f_alias["idx"]]["ready"]:
					vk = rob.entries[f_alias["idx"]]["secondary_value" if f_alias["sec"] else "value"]
				else:
					qk = f_alias["idx"]
					qk_sec = f_alias["sec"]
					qk_ver = f_alias["version"]
			else:
				vk = (1 if registers.zf else 0) | (2 if registers.sf else 0) | (4 if registers.of else 0) | (8 if registers.cf else 0)
			
			success = rs.issue(ReservationStations.RSType.BRANCH, op_name, uop, vj, vk, 0, qj, qk, -1, rob_idx, 0, rip, qj_sec, qk_sec, false, qj_ver, qk_ver, -1)
		else:
			var produces_flags = uop.opcode in [Decoder.Opcode.ADD, Decoder.Opcode.SUB, Decoder.Opcode.CMP, Decoder.Opcode.INC, Decoder.Opcode.DEC, Decoder.Opcode.AND, Decoder.Opcode.OR, Decoder.Opcode.XOR, Decoder.Opcode.TEST, Decoder.Opcode.BT, Decoder.Opcode.BTS, Decoder.Opcode.BTR, Decoder.Opcode.SAR, Decoder.Opcode.SAL, Decoder.Opcode.SHL, Decoder.Opcode.SHR, Decoder.Opcode.CMPXCHG]
			if rs_type == ReservationStations.RSType.BRANCH and uop.opcode != Decoder.Opcode.JMP:
				var f_alias = rat.get_alias("flags")
				if f_alias["idx"] != -1 and rob.entries[f_alias["idx"]]["version"] == f_alias["version"] and rob.entries[f_alias["idx"]]["valid"]:
					if rob.entries[f_alias["idx"]]["ready"]:
						vk = rob.entries[f_alias["idx"]]["secondary_value" if f_alias["sec"] else "value"]
					else:
						qk = f_alias["idx"]
						qk_sec = f_alias["sec"]
						qk_ver = f_alias["version"]
				else:
					var packed = 0
					if registers.zf: packed |= 1
					if registers.sf: packed |= 2
					if registers.of: packed |= 4
					if registers.cf: packed |= 8
					vk = packed 

			if uop.opcode in [Decoder.Opcode.CMOVE, Decoder.Opcode.CMOVNE, Decoder.Opcode.CMOVG, Decoder.Opcode.CMOVL]:
				var f_alias = rat.get_alias("flags")
				if f_alias["idx"] != -1 and rob.entries[f_alias["idx"]]["version"] == f_alias["version"] and rob.entries[f_alias["idx"]]["valid"]:
					if rob.entries[f_alias["idx"]]["ready"]:
						vl = rob.entries[f_alias["idx"]]["secondary_value" if f_alias["sec"] else "value"]
					else:
						ql = f_alias["idx"]
						ql_sec = f_alias["sec"]
						ql_ver = f_alias["version"]
				else:
					var packed = 0
					if registers.zf: packed |= 1
					if registers.sf: packed |= 2
					if registers.of: packed |= 4
					if registers.cf: packed |= 8
					vl = packed


			var is_sec_rsp = false
			if uop.opcode in [Decoder.Opcode.PUSH, Decoder.Opcode.POP, Decoder.Opcode.CALL, Decoder.Opcode.RET]:
				if rob.entries[rob_idx]["dest_reg"] == "":
					rob.entries[rob_idx]["dest_reg"] = "rsp"
				else:
					rob.entries[rob_idx]["secondary_dest_reg"] = "rsp"
					is_sec_rsp = true
				
				var rsp_alias = rat.get_alias("rsp")
				if rsp_alias["idx"] != -1 and rob.entries[rsp_alias["idx"]]["version"] == rsp_alias["version"] and rob.entries[rsp_alias["idx"]]["valid"]:
					if rob.entries[rsp_alias["idx"]]["ready"]:
						vk = rob.entries[rsp_alias["idx"]][ "secondary_value" if rsp_alias["sec"] else "value"]
					else:
						qk = rsp_alias["idx"]
						qk_sec = rsp_alias["sec"]
						qk_ver = rsp_alias["version"]
				else:
					vk = registers.rsp

			success = rs.issue(rs_type, op_name, uop, vj, vk, vl, qj, qk, ql, rob_idx, mem_A, rip, qj_sec, qk_sec, ql_sec, qj_ver, qk_ver, ql_ver)
			
		if success:
			if uop.dest_op and uop.dest_op.type == Decoder.OperandType.REGISTER:
				rat.rename(Registers.get_canonical_name(uop.dest_op.value), rob_idx, false, rob_version)
			
			if uop.opcode in [Decoder.Opcode.PUSH, Decoder.Opcode.POP, Decoder.Opcode.CALL, Decoder.Opcode.RET]:
				var is_sec = rob.entries[rob_idx]["secondary_dest_reg"] == "rsp"
				rat.rename("rsp", rob_idx, is_sec, rob_version)
				
			var produces_flags = uop.opcode in [Decoder.Opcode.ADD, Decoder.Opcode.SUB, Decoder.Opcode.CMP, Decoder.Opcode.INC, Decoder.Opcode.DEC, Decoder.Opcode.AND, Decoder.Opcode.OR, Decoder.Opcode.XOR, Decoder.Opcode.TEST, Decoder.Opcode.BT, Decoder.Opcode.BTS, Decoder.Opcode.BTR, Decoder.Opcode.SAR, Decoder.Opcode.SAL, Decoder.Opcode.SHL, Decoder.Opcode.SHR]
			if produces_flags:
				rob.entries[rob_idx]["secondary_dest_reg"] = "flags"
				rat.rename("flags", rob_idx, true, rob_version)

			instruction_queue.pop_front()
			issued += 1
		else:
			var rs_size = rob.entries.size()
			rob.tail = (rob.tail - 1 + rs_size) % rs_size
			rob.entries[rob_idx]["valid"] = false
			break

func _stage_fetch(cycle: int) -> void:
	if has_halted: return
	
	var fetched = 0
	var rip = registers.rip
	
	while instruction_queue.size() < max_queue_size and fetched < max_fetch_width:
		if instruction_memory.has(rip):
			var inst = instruction_memory[rip]
			var prediction = branch_predictor.predict(rip)
			var next_rip = rip + 8
			
			var decoded_uop = decoder.decode(inst)
			
			var is_branch_type = decoded_uop.opcode in [Decoder.Opcode.JMP, Decoder.Opcode.JE, Decoder.Opcode.JNE, Decoder.Opcode.JG, Decoder.Opcode.JL, Decoder.Opcode.JGE, Decoder.Opcode.JLE, Decoder.Opcode.JA, Decoder.Opcode.JB, Decoder.Opcode.JAE, Decoder.Opcode.JBE, Decoder.Opcode.CALL, Decoder.Opcode.RET]
			
			if prediction["taken"] and is_branch_type:
				next_rip = prediction["target"]
				
			registers.rip = next_rip
			instruction_queue.append({
				"inst": inst,
				"rip": rip,
				"uop": decoded_uop,
				"predicted_taken": prediction.duplicate(), 
				"speculative": branch_in_flight,
				"decode_cycles_remaining": decoder.call("get_decode_latency", decoded_uop)
			})
			fetched += 1
			
			if decoded_uop.opcode == Decoder.Opcode.HALT:
				break
				
			if prediction["taken"] or decoded_uop.opcode in [Decoder.Opcode.JMP, Decoder.Opcode.JE, Decoder.Opcode.JNE, Decoder.Opcode.JG, Decoder.Opcode.JL, Decoder.Opcode.JGE, Decoder.Opcode.JLE, Decoder.Opcode.JA, Decoder.Opcode.JB, Decoder.Opcode.JAE, Decoder.Opcode.JBE, Decoder.Opcode.CALL, Decoder.Opcode.RET]:
				branch_in_flight = true
				break
			rip = next_rip
		else:
			break

func _flush_machine(reset_halt: bool = true) -> void:
	last_flushed_instructions.clear()
	for i in instruction_queue:
		last_flushed_instructions.append(i["inst"] + " (DISCARDED)")
	for i in range(rob.entries.size()):
		if rob.entries[i]["valid"]:
			last_flushed_instructions.append(rob.entries[i]["inst"] + " (DISCARDED)")

	instruction_queue.clear()
	rob.reset()
	rs.reset()
	rat.reset()
	executing_units.clear()
	if reset_halt:
		has_halted = false
	branch_in_flight = false

func _emit_state() -> void:
	var display_reason = stall_reason
	if display_reason == "":
		for exe in executing_units:
			if exe.has("total_latency") and exe["total_latency"] > 1:
				var uop = exe["rs_node"]["uop"]
				if exe["rs_node"]["type"] == ReservationStations.RSType.LOAD:
					if uop.opcode in [Decoder.Opcode.POP, Decoder.Opcode.RET]:
						display_reason = "Cache Miss: Stack Read Penalty (%d cycles)" % exe["total_latency"]
					else:
						display_reason = "Cache Miss: Memory Load Penalty (%d cycles)" % exe["total_latency"]
					break
				elif exe["rs_node"]["type"] == ReservationStations.RSType.ALU or exe["rs_node"]["type"] == ReservationStations.RSType.STORE:
					display_reason = "Execution Latency: %s (%d cycles)" % [uop.original_text, exe["total_latency"]]
					break
				
	var state = {
		"FETCH_QUEUE": [],
		"ROB": rob.get_state(),
		"RS": rs.get_state(),
		"RAT": rat.get_state(),
		"STALL_REASON": display_reason,
		"DISCARDED": last_flushed_instructions
	}
	
	for i in instruction_queue:
		var text = i["inst"]
		if i.get("speculative", false): text += " ?"
		state["FETCH_QUEUE"].append(text)
		
	pipeline_updated.emit(state)

func _dump_architectural_failure(reason: String, val: int) -> void:
	if has_halted: return 
	has_halted = true
	
	print("\n================================================================================")
	print("!!! ARCHITECTURAL FAILURE: %s ON CORE %d" % [reason, core_id])
	print("Cycle: %d | Val: %d" % [total_cycles, val])
	print("================================================================================")
	
	print("--- MEMORY MAP AUDIT ---")
	var addrs = instruction_memory.keys()
	addrs.sort()
	for a in addrs:
		print("  %X: %s" % [a, instruction_memory[a]])
		
	print("--- RECENT RETIREMENT HISTORY (Last %d) ---" % retirement_history.size())
	for h in retirement_history:
		var f_str = "F(Z:%d S:%d O:%d C:%d)" % [1 if h.zf else 0, 1 if h.sf else 0, 1 if h.of else 0, 1 if h.cf else 0]
		var b_str = " [TAKEN]" if (h.is_branch and h.actual_taken) else (" [NOT TAKEN]" if h.is_branch else "")
		print("  [%d] %s (RIP:%X) | Val:%d SecVal:%d | %s%s%s" % [
			h.cycle, h.inst, h.rip, h.val, h.sec_val, f_str, " [F]" if h.has_flags else "", b_str
		])
	print("--- CURRENT MACHINE STATE ---")
	print("RAT: %s" % str(rat.get_state()))
	print("ROB: %s" % str(rob.get_state()))
	print("RS: %s" % str(rs.get_state()))
	var exe_states = []
	for exe in executing_units:
		exe_states.append("%s | Cycles:%d | Result:%s" % [exe["rs_node"]["name"], exe["cycles_remaining"], str(exe["result"])])
	print("EXE: %s" % str(exe_states))
	print("================================================================================\n")
