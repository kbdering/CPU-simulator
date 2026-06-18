extends SceneTree

# --- TEST HARNESS LOGIC (Inline to avoid headless path issues) ---

var ram: MainMemory
var memory_bus: MemoryBus
var l3: Cache
var cores: Array[Core] = []
var core: Core # Alias for cores[0]
var pipeline: Node # Alias for cores[0].active_pipeline

var test_passed: int = 0
var test_failed: int = 0

func setup_test(use_ooo: bool = false, num_cores: int = 2) -> void:
    for c in cores:
        c.queue_free()
    cores.clear()
    
    if memory_bus:
        memory_bus.queue_free()
    if ram:
        ram.queue_free()
        
    ram = MainMemory.new()
    root.add_child(ram)
    
    l3 = Cache.new()
    l3.hit_latency = 10
    root.add_child(l3)
    
    memory_bus = MemoryBus.new()
    memory_bus.ram = ram
    memory_bus.l3_cache = l3
    root.add_child(memory_bus)
    
    for i in range(num_cores):
        var c = Core.new()
        c.core_id = i
        c.memory_bus = memory_bus
        c.use_ooo = use_ooo
        root.add_child(c)
        cores.append(c)
        
        var l1d = Cache.new()
        l1d.hit_latency = 1
        root.add_child(l1d)
        var l1i = Cache.new()
        l1i.hit_latency = 1
        root.add_child(l1i)
        var l2 = Cache.new()
        l2.hit_latency = 5
        root.add_child(l2)
        
        memory_bus.register_core(i, l1d, l1i, l2)

    core = cores[0]
    pipeline = core.get_active_pipeline()

func reset_harness() -> void:
    for c in cores:
        c.reset()
        var caches = memory_bus.core_caches[c.core_id]
        caches["L1D"].reset()
        caches["L1I"].reset()
        caches["L2"].reset()
    ram.reset()
    memory_bus.l3_cache.reset()

func run_asm(asm_lines: Array, max_cycles: int = 1500) -> void:
    var typed_asm: Array[String] = []
    for line in asm_lines:
        typed_asm.append(str(line))
    pipeline.load_program(0x1000, typed_asm)
    core.registers.rip = 0x1000
    
    var cycle = 0
    while cycle < max_cycles:
        core.tick(cycle)
        var halted = core.ooo_pipeline.has_halted if core.use_ooo else core.pipeline.halted
        if halted: break
        cycle += 1

func assert_reg(reg_name: String, expected: int, test_name: String = "") -> void:
    var actual = core.registers.read_register(reg_name)
    if actual == expected:
        test_passed += 1
    else:
        test_failed += 1
        print("  FAIL [%s]: %s expected %d, got %d" % [test_name, reg_name, expected, actual])

func assert_mem(addr: int, expected: int, test_name: String = "") -> void:
    var actual = memory_bus.request_read_sized(core.core_id, addr, 8, 0)["data"]
    if actual == expected:
        test_passed += 1
    else:
        test_failed += 1
        print("  FAIL [%s]: [0x%X] expected %d, got %d" % [test_name, addr, expected, actual])

func assert_true(condition: bool, test_name: String = "") -> void:
    if condition:
        test_passed += 1
    else:
        test_failed += 1
        print("  FAIL [%s]: Condition failed" % test_name)

# --- TEST RUNNER LOGIC ---

func _init() -> void:
    call_deferred("_start_testing")

func _start_testing() -> void:
    print("\n--- STARTING CPU SIMULATOR TEST SUITE ---")
    
    setup_test(true, 2)
    
    for ooo in [false, true]:
        var mode_name = "OUT-OF-ORDER" if ooo else "IN-ORDER"
        print("\n>>> Testing Mode: %s" % mode_name)
        setup_test(ooo)
        
        for c in cores:
            if not c.is_node_ready():
                _force_ready(c)
        
        _run_instruction_suite()
        _run_integration_suite()
    
    _run_coherence_suite()
    
    print("\n--- ALL TESTS COMPLETE ---")
    print("Total Passed: %d" % test_passed)
    print("Total Failed: %d" % test_failed)
    
    if test_failed > 0:
        print("\nRESULT: FAILED")
    else:
        print("\nRESULT: PASSED")
        
    quit()

func _force_ready(node: Node) -> void:
    if not node.is_node_ready():
        node._ready()
        for child in node.get_children():
            _force_ready(child)

func _run_instruction_suite() -> void:
    reset_harness(); run_asm(["MOV RAX, 100", "ADD RAX, 50", "HALT"]); assert_reg("RAX", 150, "ADD Immediate")
    reset_harness(); run_asm(["MOV RAX, 50", "MOV RBX, 20", "SUB RAX, RBX", "HALT"]); assert_reg("RAX", 30, "SUB Register")
    reset_harness(); run_asm(["MOV RCX, 10", "INC RCX", "HALT"]); assert_reg("RCX", 11, "INC")
    reset_harness(); run_asm(["MOV RCX, 10", "DEC RCX", "HALT"]); assert_reg("RCX", 9, "DEC")
    reset_harness(); run_asm(["MOV RAX, 7", "IMUL RAX, 6", "HALT"]); assert_reg("RAX", 42, "IMUL")
    reset_harness(); run_asm(["MOV [0x2000], 0xDEAD", "MOV RBX, [0x2000]", "HALT"]); assert_reg("RBX", 0xDEAD, "Load/Store")
    reset_harness(); run_asm(["MOV RAX, 5", "CMP RAX, 5", "JE ok", "MOV RBX, 0", "JMP end", "ok:", "MOV RBX, 1", "end:", "HALT"]); assert_reg("RBX", 1, "JE Taken")
    reset_harness(); run_asm(["MOV RAX, 5", "CMP RAX, 6", "JE ok", "MOV RBX, 0", "JMP end", "ok:", "MOV RBX, 1", "end:", "HALT"]); assert_reg("RBX", 0, "JE Not Taken")
    
    # LOCK instruction inline tests
    reset_harness(); run_asm(["MOV [0x2000], 100", "MOV RBX, 50", "LOCK ADD [0x2000], RBX", "MOV RAX, [0x2000]", "HALT"]); assert_reg("RAX", 150, "LOCK ADD")
    reset_harness(); run_asm(["MOV [0x2000], 100", "MOV RBX, 30", "LOCK SUB [0x2000], RBX", "MOV RAX, [0x2000]", "HALT"]); assert_reg("RAX", 70, "LOCK SUB")
    reset_harness(); run_asm(["MOV [0x2000], 41", "LOCK INC QWORD [0x2000]", "MOV RAX, [0x2000]", "HALT"]); assert_reg("RAX", 42, "LOCK INC")
    reset_harness(); run_asm(["MOV [0x2000], 10", "LOCK DEC QWORD [0x2000]", "MOV RAX, [0x2000]", "HALT"]); assert_reg("RAX", 9, "LOCK DEC")

func _run_integration_suite() -> void:
    reset_harness()
    run_asm([
        "MOV [0x2000], 10", "MOV [0x2008], 20", "MOV [0x2010], 30",
        "MOV RBX, 0x2000", "MOV RCX, 0", "MOV RDX, 0",
        "loop:", "CMP RCX, 3", "JE done",
        "ADD RDX, [RBX + RCX * 8]",
        "INC RCX", "JMP loop",
        "done:", "MOV RAX, RDX", "HALT"
    ])
    assert_reg("RAX", 60, "Integration: Array Sum")
    
    reset_harness()
    run_asm([
        "MOV RSP, 0x3000", "MOV RDI, 5", "CALL fact", "HALT",
        "fact:", "CMP RDI, 1", "JLE r1", "PUSH RDI", "DEC RDI", "CALL fact", "POP RDI", "IMUL RAX, RDI", "RET",
        "r1:", "MOV RAX, 1", "RET"
    ], 2000)
    assert_reg("RAX", 120, "Integration: Recursive Factorial(5)")
    
    reset_harness()
    run_asm([
        "MOV RSP, 0x3000", "MOV RDI, 6", "CALL fib", "HALT",
        "fib:", "CMP RDI, 1", "JLE fb", "PUSH RDI", "DEC RDI", "CALL fib", "MOV RBX, RAX", "POP RDI",
        "SUB RDI, 2", "PUSH RBX", "CALL fib", "POP RBX", "ADD RAX, RBX", "RET",
        "fb:", "MOV RAX, RDI", "RET"
    ], 4000)
    assert_reg("RAX", 8, "Integration: Recursive Fibonacci(6)")

func _run_coherence_suite() -> void:
    print("\n>>> Testing Mode: COHERENCE (MESI)")
    setup_test(false) # MESI is logic-independent of pipeline type
    
    # Test 1: Simple Sharing
    memory_bus.request_read_sized(0, 0x2000, 8, 0)
    var s0 = memory_bus.core_caches[0]["L1D"].get_state(0x2000)
    assert_true(s0 == Cache.MesiState.EXCLUSIVE, "C0: EXCLUSIVE after first read")
    
    memory_bus.request_read_sized(1, 0x2000, 8, 0)
    s0 = memory_bus.core_caches[0]["L1D"].get_state(0x2000)
    var s1 = memory_bus.core_caches[1]["L1D"].get_state(0x2000)
    assert_true(s0 == Cache.MesiState.SHARED, "C0: Downgrade to SHARED")
    assert_true(s1 == Cache.MesiState.SHARED, "C1: SHARED after read-shared")
    
    # Test 2: Invalidation (False Sharing)
    # Core 0 writes to 0x2000, Core 1 should be invalidated for 0x2001 (same line)
    memory_bus.request_write_sized(0, 0x2000, 0xABC, 8, 0)
    s0 = memory_bus.core_caches[0]["L1D"].get_state(0x2000)
    s1 = memory_bus.core_caches[1]["L1D"].get_state(0x2001)
    assert_true(s0 == Cache.MesiState.MODIFIED, "C0: MODIFIED after write")
    assert_true(s1 == Cache.MesiState.INVALID, "C1: INVALID after C0 write (Invalidation)")
    
    # Test 3: Cache-to-Cache Transfer
    # Core 1 reads what Core 0 modified
    var res = memory_bus.request_read_sized(1, 0x2000, 8, 0)
    assert_true(res["data"] == 0xABC, "C1: Read correct data from C0 cache")
    s0 = memory_bus.core_caches[0]["L1D"].get_state(0x2000)
    s1 = memory_bus.core_caches[1]["L1D"].get_state(0x2000)
    assert_true(s0 == Cache.MesiState.SHARED, "C0: Downgrade MODIFIED->SHARED on snoop")
    assert_true(s1 == Cache.MesiState.SHARED, "C1: SHARED after fetching from others")
    
    _run_ping_pong_trace()
    _run_lock_stress_test()
    _run_cmpxchg_stress_test()

func _run_ping_pong_trace() -> void:
    print("\n>>> Testing Mode: OoO STRESS TEST (PADDED PING-PONG)")
    setup_test(true, 2) # OoO mode
    # Use different cache lines (0x2000 and 0x2040)
    var program0: Array[String] = [
        "MOV RAX, 0x2000", "MOV RBX, 10000",
        "loop:", "CMP RBX, 0", "JE done",
        "MOVZX RCX, BYTE [RAX]", "ADD RCX, 1", "MOV BYTE [RAX], CL",
        "DEC RBX", "JMP loop",
        "done:", "HALT"
    ]
    var program1: Array[String] = [
        "MOV RAX, 0x2040", "MOV RBX, 10000",
        "loop:", "CMP RBX, 0", "JE done",
        "MOVZX RCX, BYTE [RAX]", "ADD RCX, 1", "MOV BYTE [RAX], CL",
        "DEC RBX", "JMP loop",
        "done:", "HALT"
    ]
    
    cores[0].ooo_pipeline.load_program(0x1000, program0)
    cores[1].ooo_pipeline.load_program(0x1000, program1)
    for c in cores: c.registers.rip = 0x1000
    
    var cycle = 0
    while cycle < 1000000: 
        for c in range(2):
            cores[c].tick(cycle)
        if cores[0].ooo_pipeline.has_halted and cores[1].ooo_pipeline.has_halted:
            break
        cycle += 1
    
    var rbx0 = cores[0].registers.rbx
    var rbx1 = cores[1].registers.rbx
    print("Padded OoO Finished in %d cycles. RBX0=%d, RBX1=%d" % [cycle, rbx0, rbx1])
    if cycle >= 1000000 or rbx0 < 0 or rbx1 < 0:
        push_error("FAIL: OoO Padded Ping-Pong ERROR! cycles=%d, RBX0=%d, RBX1=%d" % [cycle, rbx0, rbx1])

func _run_lock_stress_test() -> void:
    print("\n>>> Testing Mode: MULTI-CORE LOCK ADD ATOMICITY")
    setup_test(true, 2) # OoO mode
    
    # Both cores will run a loop to increment [0x2000] 10,000 times using LOCK ADD
    # If atomicity is broken, the final value will be less than 20,000 due to race conditions.
    var program: Array[String] = [
        "MOV RAX, 0x2000",
        "MOV RBX, 10000",
        "loop:",
        "CMP RBX, 0",
        "JE done",
        "LOCK ADD QWORD [RAX], 1",
        "DEC RBX",
        "JMP loop",
        "done:",
        "HALT"
    ]
    
    memory_bus.request_write_sized(0, 0x2000, 0, 8, 0) # Initialize counter to 0
    
    cores[0].ooo_pipeline.load_program(0x1000, program)
    cores[1].ooo_pipeline.load_program(0x1000, program)
    for c in cores: c.registers.rip = 0x1000
    
    var cycle = 0
    while cycle < 1000000: 
        for c in range(2):
            cores[c].tick(cycle)
        if cores[0].ooo_pipeline.has_halted and cores[1].ooo_pipeline.has_halted:
            break
        cycle += 1
        
    var final_val = memory_bus.request_read_sized(0, 0x2000, 8, 0)["data"]
    print("LOCK ADD Test Finished in %d cycles. Final [0x2000] = %d (Expected: 20000)" % [cycle, final_val])
    
    if final_val != 20000:
        push_error("FAIL: LOCK ADD Atomicity broken! Expected 20000, got %d" % final_val)
        test_failed += 1
    else:
        test_passed += 1

func _run_cmpxchg_stress_test() -> void:
    print("\n>>> Testing Mode: MULTI-CORE SPINLOCK (LOCK CMPXCHG)")
    setup_test(true, 2)
    
    # Both cores will use a spinlock to safely increment a shared counter at 0x2000.
    # The lock state is at 0x2008. 0 = unlocked, 1 = locked.
    var program: Array[String] = [
        "MOV R8, 0x2000",  # Counter address
        "MOV R9, 0x2008",  # Lock address
        "MOV R10, 10",      # Number of iterations
        
        "loop_start:",
        "CMP R10, 0",
        "JE done",
        
        # Spinlock acquire
        "spin:",
        "MOV RAX, 0",      # Expected: unlocked (0)
        "MOV RBX, 1",      # Desired: locked (1)
        "LOCK CMPXCHG [R9], RBX",
        "JNE spin",        # If ZF=0 (wasn't 0), spin again
        
        # Critical Section
        "MOV RCX, [R8]",   # Read counter
        "INC RCX",         # Increment
        "MOV [R8], RCX",   # Write back
        
        # Spinlock release
        "MOV QWORD [R9], 0",
        
        "DEC R10",
        "JMP loop_start",
        "done:",
        "HALT"
    ]
    
    memory_bus.request_write_sized(0, 0x2000, 0, 8, 0) # Counter = 0
    memory_bus.request_write_sized(0, 0x2008, 0, 8, 0) # Lock = 0
    
    cores[0].ooo_pipeline.load_program(0x1000, program)
    cores[1].ooo_pipeline.load_program(0x1000, program)
    for c in cores: c.registers.rip = 0x1000
    
    var cycle = 0
    while cycle < 1000000: 
        for c in range(2):
            cores[c].tick(cycle)
        if cores[0].ooo_pipeline.has_halted and cores[1].ooo_pipeline.has_halted:
            break
        cycle += 1
        
    var final_val = memory_bus.request_read_sized(0, 0x2000, 8, 0)["data"]
    print("Spinlock Test Finished in %d cycles. Final Counter [0x2000] = %d (Expected: 20)" % [cycle, final_val])
    
    if final_val != 20:
        push_error("FAIL: Spinlock (CMPXCHG) Atomicity broken! Expected 20, got %d" % final_val)
        test_failed += 1
    else:
        test_passed += 1
