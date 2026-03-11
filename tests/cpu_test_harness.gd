extends Node

## Base class for CPU instruction and integration tests.
## Can be run headlessly using Godot's CLI.

var ram: MainMemory
var memory_bus: MemoryBus
var l3: Cache
var core: Core
var pipeline: Node # Active pipeline (Pipeline or OOOPipeline)

var test_passed: int = 0
var test_failed: int = 0

func setup_test(use_ooo: bool = false) -> void:
    # 1. Memory Setup
    ram = MainMemory.new()
    add_child(ram)
    
    l3 = Cache.new()
    l3.hit_latency = 40
    l3.cache_size_bytes = 1048576
    add_child(l3)
    
    memory_bus = MemoryBus.new()
    memory_bus.ram = ram
    memory_bus.l3_cache = l3
    add_child(memory_bus)
    
    # 2. Core Setup
    core = Core.new()
    core.memory_bus = memory_bus
    core.use_ooo = use_ooo
    add_child(core)
    
    # 3. Private Caches Setup (Required by MemoryBus)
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
    
    pipeline = core.get_active_pipeline()

func reset_harness() -> void:
    core.reset()
    ram.reset()
    memory_bus.l3_cache.reset()
    var caches = memory_bus.core_caches[core.core_id]
    caches["L1D"].reset()
    caches["L1I"].reset()
    caches["L2"].reset()

func run_asm(asm_lines: Array[String], max_cycles: int = 500) -> void:
    pipeline.load_program(0x1000, asm_lines)
    core.registers.rip = 0x1000
    
    var cycle = 0
    var halted = false
    
    while cycle < max_cycles:
        core.tick(cycle)
        
        # Check if naturally halted
        halted = false
        if core.use_ooo:
            halted = core.ooo_pipeline.has_halted
        else:
            halted = core.pipeline.halted
            
        if halted:
            # print("Halted at cycle %d" % cycle)
            break
            
        cycle += 1
    
    # Print state for debugging if needed
    # print("Executed %d cycles" % cycle)

func assert_reg(reg_name: String, expected: int, test_name: String = "") -> bool:
    var actual = core.registers.read_register(reg_name)
    if actual == expected:
        test_passed += 1
        return true
    else:
        test_failed += 1
        push_error("FAIL [%s]: %s expected %d, got %d" % [test_name, reg_name, expected, actual])
        return false

func assert_mem(addr: int, expected: int, test_name: String = "") -> bool:
    # Memory read sized (8 bytes usually)
    var actual = memory_bus.request_read_sized(core.core_id, addr, 8, 0)["data"]
    if actual == expected:
        test_passed += 1
        return true
    else:
        test_failed += 1
        push_error("FAIL [%s]: [0x%X] expected %d, got %d" % [test_name, addr, expected, actual])
        return false

func print_summary() -> void:
    print("--- TEST SUMMARY ---")
    print("Passed: %d" % test_passed)
    print("Failed: %d" % test_failed)
    if test_failed > 0:
        print("RESULT: FAILED")
    else:
        print("RESULT: PASSED")
