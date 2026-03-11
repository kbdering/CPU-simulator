extends SceneTree

const OOOPipeline = preload("res://backend/cpu/ooo_pipeline.gd")
const ReorderBuffer = preload("res://backend/cpu/ooo_rob.gd")
const ReservationStations = preload("res://backend/cpu/ooo_rs.gd")
const RegisterAliasTable = preload("res://backend/cpu/ooo_rat.gd")
const Registers = preload("res://backend/cpu/registers.gd")
const Decoder = preload("res://backend/isa/decoder.gd")
const BranchPredictor = preload("res://backend/cpu/branch_predictor.gd")
const MainMemory = preload("res://backend/memory/ram_numa.gd")

func _init():
	print("\n>>> REPRODUCING UI HANG: Ping-Pong (Hazard Mitigated)")
	
	var memory_bus = MemoryBus.new()
	var ram = MainMemory.new()
	memory_bus.ram = ram
	
	# Setup 2-level cache hierarchy like in the real app
	for i in range(2):
		var l1d = Cache.new()
		l1d.cache_size_bytes = 1024
		l1d._init_cache()
		
		var l1i = Cache.new()
		l1i.cache_size_bytes = 1024
		l1i._init_cache()
		
		var l2 = Cache.new()
		l2.cache_size_bytes = 4096
		l2._init_cache()
		
		memory_bus.register_core(i, l1d, l1i, l2)
	
	var pipelines = []
	for i in range(2):
		var pipe = OOOPipeline.new()
		pipe.core_id = i
		pipe.memory_bus = memory_bus
		
		# Manual component initialization to avoid _ready issues in headless
		pipe.rob = ReorderBuffer.new()
		pipe.rob.reset()
		pipe.rs = ReservationStations.new()
		pipe.rs.reset()
		pipe.rat = RegisterAliasTable.new()
		pipe.rat.reset()
		pipe.registers = Registers.new()
		pipe.decoder = Decoder.new()
		pipe.branch_predictor = BranchPredictor.new()
		
		# Add as children so they can be accessed or initialized if needed
		# Though in headless/script mode we might just call reset() etc.
		pipe.reset()
		pipelines.append(pipe)
	
	# "Ping-Pong (Hazard Mitigated)" from Help section
	var program0: Array[String] = [
		"MOV RAX, 0x2000",
		"MOV RBX, 100",
		"loop:",
		"CMP RBX, 0",
		"NOP",
		"JE done",
		"MOVZX RCX, BYTE [RAX]",
		"NOP",
		"ADD RCX, 1",
		"MOV BYTE [RAX], CL",
		"DEC RBX",
		"JMP loop",
		"done:",
		"HALT"
	]
	
	var program1: Array[String] = [
		"MOV RAX, 0x2001",
		"MOV RBX, 100",
		"loop:",
		"CMP RBX, 0",
		"NOP",
		"JE done",
		"MOVZX RCX, BYTE [RAX]",
		"NOP",
		"ADD RCX, 1",
		"MOV BYTE [RAX], CL",
		"DEC RBX",
		"JMP loop",
		"done:",
		"HALT"
	]
	
	pipelines[0].load_program(0x1000, program0)
	pipelines[1].load_program(0x1000, program1)
	
	for p in pipelines:
		p.registers.rip = 0x1000
	
	var cycle = 0
	var max_cycles = 50000
	var last_retired = [0, 0]
	var stall_counters = [0, 0]
	
	print("Starting simulation loop...")
	
	while cycle < max_cycles:
		var all_halted = true
		for i in range(2):
			var p = pipelines[i]
			if not p.has_halted:
				p.tick(cycle)
				all_halted = false
				
				# Hang detection
				if p.instructions_retired == last_retired[i]:
					stall_counters[i] += 1
				else:
					last_retired[i] = p.instructions_retired
					stall_counters[i] = 0
				
				if stall_counters[i] > 1000:
					print("\n!!! CORE %d HANG DETECTED at cycle %d" % [i, cycle])
					p._dump_architectural_failure("DEBUG HANG", p.instructions_retired)
					quit(1)
					return
					
		if all_halted:
			print("\nSimulation finished successfully at cycle %d" % cycle)
			break
			
		cycle += 1
		
	if cycle >= max_cycles:
		print("\n!!! SIMULATION TIMEOUT at cycle %d" % cycle)
		quit(1)
	else:
		print("Final State C0: RBX=%d, RIP=%X" % [pipelines[0].registers.rbx, pipelines[0].registers.rip])
		print("Final State C1: RBX=%d, RIP=%X" % [pipelines[1].registers.rbx, pipelines[1].registers.rip])
		quit(0)
