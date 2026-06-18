class_name ChallengeValidator
extends Node

## Background validation module for Challenge Mode.
## Runs a headless CPU to execute the user piece of ASM and checks states.

class ValidationResult:
	var passed: bool = false
	var error_message: String = ""
	var cycles: int = 0
	var instructions_executed: int = 0
	var instructions_used: int = 0

func validate(challenge: Challenge, user_asm: String, use_ooo: bool = false) -> ValidationResult:
	var res = ValidationResult.new()
	var lines = user_asm.split("\n", false)
	var code_lines: Array[String] = []
	
	for line in lines:
		var txt = line
		var comment_idx = txt.find(";")
		if comment_idx != -1: txt = txt.substr(0, comment_idx)
		txt = txt.strip_edges()
		
		# Skip labels and empty lines for instruction count
		if txt != "" and not txt.ends_with(":"):
			res.instructions_used += 1
		if txt != "":
			code_lines.append(txt)
			
	if code_lines.size() == 0 or code_lines[-1].to_upper() != "HALT":
		code_lines.append("HALT")
			
	# Check for restricted instructions
	var upper_asm = user_asm.to_upper()
	for inst in challenge.restricted_instructions:
		var regex = RegEx.new()
		regex.compile("\\b" + inst.to_upper() + "\\b")
		if regex.search(upper_asm):
			res.error_message = "Restricted instruction used: " + inst
			return res
			
	# Run Main Test
	var main_res = _run_test_case(challenge, challenge.initial_memory, challenge.initial_registers, challenge.target_memory, challenge.target_registers, code_lines, use_ooo)
	if not main_res.passed:
		res.error_message = main_res.error_message
		return res
		
	res.cycles = main_res.cycles
	res.instructions_executed = main_res.instructions_executed
	
	# Run Hidden Tests
	for i in range(challenge.hidden_tests.size()):
		var hidden = challenge.hidden_tests[i]
		var h_res = _run_test_case(challenge, hidden.initial_memory, hidden.initial_registers, hidden.target_memory, hidden.target_registers, code_lines, use_ooo)
		if not h_res.passed:
			res.error_message = "Hidden Test " + str(i+1) + " Failed!\nReason: " + h_res.error_message
			return res
			
	res.passed = true
	return res

func _run_test_case(challenge: Challenge, init_mem: Dictionary, init_regs: Dictionary, targ_mem: Dictionary, targ_regs: Dictionary, code_lines: Array[String], use_ooo: bool) -> ValidationResult:
	var res = ValidationResult.new()
	
	var ram = MainMemory.new()
	add_child(ram)
	
	var l3 = Cache.new()
	l3.hit_latency = 40
	l3.cache_size_bytes = 1048576
	add_child(l3)
	
	var memory_bus = MemoryBus.new()
	memory_bus.ram = ram
	memory_bus.l3_cache = l3
	add_child(memory_bus)
	
	var core = Core.new()
	core.memory_bus = memory_bus
	core.use_ooo = use_ooo
	add_child(core)
	
	var l1d = Cache.new()
	l1d.hit_latency = 4
	add_child(l1d)
	var l1i = Cache.new()
	l1i.hit_latency = 4
	add_child(l1i)
	var l2 = Cache.new()
	l2.hit_latency = 14
	add_child(l2)
	
	memory_bus.register_core(core.core_id, l1d, l1i, l2)
	
	var pipeline = core.get_active_pipeline()
	
	for addr in init_mem.keys():
		var val = init_mem[addr]
		memory_bus.request_write_sized(core.core_id, addr, val, 8, 0)
		
	for reg in init_regs.keys():
		core.registers.write_register(reg, init_regs[reg])

	pipeline.load_program(0x1000, code_lines)
	core.registers.rip = 0x1000
	
	var cycle = 0
	var halted = false
	while cycle < challenge.max_cycles:
		core.tick(cycle)
		
		if core.use_ooo:
			halted = core.ooo_pipeline.has_halted
		else:
			halted = core.pipeline.halted
			
		if halted: break
		cycle += 1
		
	if not halted:
		res.error_message = "Exceeded max cycles (%d). Possibly infinite loop." % challenge.max_cycles
		_cleanup([ram, l3, memory_bus, core, l1d, l1i, l2])
		return res

	res.cycles = pipeline.total_cycles if "total_cycles" in pipeline else cycle
	res.instructions_executed = pipe_ret_insts(pipeline)

	for reg in targ_regs.keys():
		var actual = core.registers.read_register(reg)
		var expected = targ_regs[reg]
		if actual != expected:
			res.error_message = "Register %s expected %d but got %d" % [reg, expected, actual]
			_cleanup([ram, l3, memory_bus, core, l1d, l1i, l2])
			return res

	for addr in targ_mem.keys():
		var read_res = memory_bus.request_read_sized(core.core_id, addr, 8, cycle)
		var actual = read_res["data"]
		var expected = targ_mem[addr]
		if actual != expected:
			res.error_message = "Memory at 0x%X expected %d but got %d" % [addr, expected, actual]
			_cleanup([ram, l3, memory_bus, core, l1d, l1i, l2])
			return res
			
	res.passed = true
	_cleanup([ram, l3, memory_bus, core, l1d, l1i, l2])
	return res

func pipe_ret_insts(pipe: Node) -> int:
	if "instructions_retired" in pipe:
		return pipe.instructions_retired
	return 0

func _cleanup(nodes: Array) -> void:
	for n in nodes:
		if n.get_parent() != null:
			n.get_parent().remove_child(n)
		n.queue_free()
