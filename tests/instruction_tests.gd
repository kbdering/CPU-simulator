extends "res://tests/cpu_test_harness.gd"

func run_all_tests() -> void:
    print("=== STARTING INSTRUCTION TESTS (In-Order) ===")
    setup_test(false)
    _run_alu_tests()
    _run_branch_tests()
    _run_memory_tests()
    
    print("\n=== STARTING INSTRUCTION TESTS (Out-of-Order) ===")
    setup_test(true)
    _run_alu_tests()
    _run_branch_tests()
    _run_memory_tests()

func _run_alu_tests() -> void:
    # ADD
    reset_harness()
    run_asm(["MOV RAX, 10", "MOV RBX, 20", "ADD RAX, RBX", "HALT"])
    assert_reg("RAX", 30, "ADD Register")
    
    # SUB
    reset_harness()
    run_asm(["MOV RAX, 50", "MOV RBX, 20", "SUB RAX, RBX", "HALT"])
    assert_reg("RAX", 30, "SUB Register")
    
    # INC
    reset_harness()
    run_asm(["MOV RCX, 5", "INC RCX", "HALT"])
    assert_reg("RCX", 6, "INC Register")
    
    # DEC
    reset_harness()
    run_asm(["MOV RCX, 10", "DEC RCX", "HALT"])
    assert_reg("RCX", 9, "DEC Register")
    
    # IMUL
    reset_harness()
    run_asm(["MOV RAX, 6", "MOV RBX, 7", "IMUL RAX, RBX", "HALT"])
    assert_reg("RAX", 42, "IMUL Register")

func _run_branch_tests() -> void:
    # JE taken
    reset_harness()
    run_asm([
        "MOV RAX, 5",
        "CMP RAX, 5",
        "JE success",
        "MOV RBX, 0",
        "JMP done",
        "success:",
        "MOV RBX, 1",
        "done:",
        "HALT"
    ])
    assert_reg("RBX", 1, "JE Taken")
    
    # JE not taken
    reset_harness()
    run_asm([
        "MOV RAX, 5",
        "CMP RAX, 6",
        "JE success",
        "MOV RBX, 0",
        "JMP done",
        "success:",
        "MOV RBX, 1",
        "done:",
        "HALT"
    ])
    assert_reg("RBX", 0, "JE Not Taken")

func _run_memory_tests() -> void:
    # MOV Store and Load
    reset_harness()
    run_asm([
        "MOV RAX, 0x1234",
        "MOV [0x2000], RAX",
        "MOV RBX, [0x2000]",
        "HALT"
    ])
    assert_reg("RBX", 0x1234, "MOV Store/Load")
    assert_mem(0x2000, 0x1234, "Memory Verify")
    
    # Complex Addressing
    reset_harness()
    run_asm([
        "MOV [0x2000], 10",
        "MOV [0x2008], 20",
        "MOV RBX, 0x2000",
        "MOV RCX, 1",
        "MOV RDX, [RBX + RCX * 8]",
        "HALT"
    ])
    assert_reg("RDX", 20, "Complex Addressing [base+idx*8]")
