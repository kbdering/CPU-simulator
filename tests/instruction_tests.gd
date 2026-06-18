extends "res://tests/cpu_test_harness.gd"

func run_all_tests() -> void:
    print("=== STARTING INSTRUCTION TESTS (In-Order) ===")
    setup_test(false)
    _run_alu_tests()
    _run_branch_tests()
    _run_memory_tests()
    _run_bitwise_tests()
    _run_cmov_tests()
    _run_string_literal_tests()
    _run_lock_tests()
    
    print("\n=== STARTING INSTRUCTION TESTS (Out-of-Order) ===")
    setup_test(true)
    _run_alu_tests()
    _run_branch_tests()
    _run_memory_tests()
    _run_bitwise_tests()
    _run_cmov_tests()
    _run_string_literal_tests()
    _run_lock_tests()

func _run_string_literal_tests() -> void:
    # Single Char
    reset_harness()
    run_asm(["MOV RAX, 'A'", "HALT"])
    assert_reg("RAX", 65, "Single Char Literal")

    # Multi Char ASCII packing
    reset_harness()
    run_asm(["MOV RAX, 'AB'", "HALT"])
    var expected = (66 << 8) | 65  # 'B' is 66, 'A' is 65
    assert_reg("RAX", expected, "Multi Char Literal Packed")
    
    # 8-char string
    reset_harness()
    run_asm(["MOV R8, \"12345678\"", "HALT"])
    var e = (56 << 56) | (55 << 48) | (54 << 40) | (53 << 32) | (52 << 24) | (51 << 16) | (50 << 8) | 49
    assert_reg("R8", e, "8-Byte String Literal Packed")

func _run_bitwise_tests() -> void:
    # AND
    reset_harness()
    run_asm(["MOV RAX, 0b1100", "MOV RBX, 0b1010", "AND RAX, RBX", "HALT"])
    assert_reg("RAX", 0b1000, "AND Register")

    # OR
    reset_harness()
    run_asm(["MOV RAX, 0b1100", "MOV RBX, 0b1010", "OR RAX, RBX", "HALT"])
    assert_reg("RAX", 0b1110, "OR Register")

    # XOR
    reset_harness()
    run_asm(["MOV RAX, 0b1100", "MOV RBX, 0b1010", "XOR RAX, RBX", "HALT"])
    assert_reg("RAX", 0b0110, "XOR Register")

    # SHL
    reset_harness()
    run_asm(["MOV RAX, 1", "SHL RAX, 3", "HALT"])
    assert_reg("RAX", 8, "SHL Register")

    # SHR
    reset_harness()
    run_asm(["MOV RAX, 16", "SHR RAX, 2", "HALT"])
    assert_reg("RAX", 4, "SHR Register")

func _run_cmov_tests() -> void:
    # CMOVL (taken)
    reset_harness()
    run_asm(["MOV RAX, 10", "MOV RBX, 20", "CMP RAX, RBX", "MOV RCX, 100", "MOV RDX, 200", "CMOVL RCX, RDX", "HALT"])
    assert_reg("RCX", 200, "CMOVL Taken")

    # CMOVG (not taken)
    reset_harness()
    run_asm(["MOV RAX, 10", "MOV RBX, 20", "CMP RAX, RBX", "MOV RCX, 100", "MOV RDX, 200", "CMOVG RCX, RDX", "HALT"])
    assert_reg("RCX", 100, "CMOVG Not Taken")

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

func _run_lock_tests() -> void:
    # LOCK ADD
    reset_harness()
    run_asm(["MOV [0x2000], 100", "MOV RBX, 50", "LOCK ADD [0x2000], RBX", "MOV RAX, [0x2000]", "HALT"])
    assert_reg("RAX", 150, "LOCK ADD [mem], reg")
    assert_mem(0x2000, 150, "LOCK ADD memory verify")

    # LOCK INC
    reset_harness()
    run_asm(["MOV [0x2000], 41", "LOCK INC QWORD [0x2000]", "MOV RAX, [0x2000]", "HALT"])
    assert_reg("RAX", 42, "LOCK INC [mem]")

    # LOCK DEC
    reset_harness()
    run_asm(["MOV [0x2000], 10", "LOCK DEC QWORD [0x2000]", "MOV RAX, [0x2000]", "HALT"])
    assert_reg("RAX", 9, "LOCK DEC [mem]")

    # LOCK XCHG (implicit lock)
    reset_harness()
    run_asm(["MOV [0x2000], 42", "MOV RAX, 99", "XCHG RAX, [0x2000]", "HALT"])
    assert_reg("RAX", 42, "XCHG reg<->mem reg value")
    assert_mem(0x2000, 99, "XCHG reg<->mem mem value")

    # LOCK CMPXCHG match
    reset_harness()
    run_asm(["MOV [0x2000], 42", "MOV RAX, 42", "MOV RBX, 99", "LOCK CMPXCHG [0x2000], RBX", "HALT"])
    assert_reg("RAX", 42, "CMPXCHG match — RAX")
    assert_mem(0x2000, 99, "CMPXCHG match — mem")

    # LOCK CMPXCHG mismatch
    reset_harness()
    run_asm(["MOV [0x2000], 50", "MOV RAX, 42", "MOV RBX, 99", "LOCK CMPXCHG [0x2000], RBX", "HALT"])
    assert_reg("RAX", 50, "CMPXCHG mismatch — RAX gets mem")
    assert_mem(0x2000, 50, "CMPXCHG mismatch — mem unchanged")
