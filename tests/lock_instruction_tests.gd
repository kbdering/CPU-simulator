extends "res://tests/cpu_test_harness.gd"

## Tests for LOCK prefix instructions and CMPXCHG.
## LOCK ensures atomic read-modify-write on memory operands.

func run_all_tests() -> void:
    print("=== STARTING LOCK INSTRUCTION TESTS (In-Order) ===")
    setup_test(false)
    _run_lock_add_tests()
    _run_lock_sub_tests()
    _run_lock_inc_dec_tests()
    _run_lock_bitwise_tests()
    _run_lock_xchg_tests()
    _run_cmpxchg_tests()
    _run_lock_bts_btr_tests()
    _run_lock_neg_not_tests()
    print_summary()

    print("\n=== STARTING LOCK INSTRUCTION TESTS (Out-of-Order) ===")
    test_passed = 0
    test_failed = 0
    setup_test(true)
    _run_lock_add_tests()
    _run_lock_sub_tests()
    _run_lock_inc_dec_tests()
    _run_lock_bitwise_tests()
    _run_lock_xchg_tests()
    _run_cmpxchg_tests()
    _run_lock_bts_btr_tests()
    _run_lock_neg_not_tests()
    print_summary()

# --- LOCK ADD ---
func _run_lock_add_tests() -> void:
    # LOCK ADD [mem], reg — atomically adds register value to memory
    reset_harness()
    run_asm([
        "MOV [0x2000], 100",
        "MOV RBX, 50",
        "LOCK ADD [0x2000], RBX",
        "MOV RAX, [0x2000]",
        "HALT"
    ])
    assert_reg("RAX", 150, "LOCK ADD [mem], reg")
    assert_mem(0x2000, 150, "LOCK ADD memory verify")

    # LOCK ADD [mem], imm
    reset_harness()
    run_asm([
        "MOV [0x2000], 200",
        "LOCK ADD [0x2000], 55",
        "MOV RAX, [0x2000]",
        "HALT"
    ])
    assert_reg("RAX", 255, "LOCK ADD [mem], imm")
    assert_mem(0x2000, 255, "LOCK ADD imm memory verify")

# --- LOCK SUB ---
func _run_lock_sub_tests() -> void:
    # LOCK SUB [mem], reg
    reset_harness()
    run_asm([
        "MOV [0x2000], 100",
        "MOV RBX, 30",
        "LOCK SUB [0x2000], RBX",
        "MOV RAX, [0x2000]",
        "HALT"
    ])
    assert_reg("RAX", 70, "LOCK SUB [mem], reg")
    assert_mem(0x2000, 70, "LOCK SUB memory verify")

    # LOCK SUB [mem], imm
    reset_harness()
    run_asm([
        "MOV [0x2000], 500",
        "LOCK SUB [0x2000], 200",
        "MOV RAX, [0x2000]",
        "HALT"
    ])
    assert_reg("RAX", 300, "LOCK SUB [mem], imm")

# --- LOCK INC / LOCK DEC ---
func _run_lock_inc_dec_tests() -> void:
    # LOCK INC [mem]
    reset_harness()
    run_asm([
        "MOV [0x2000], 41",
        "LOCK INC QWORD [0x2000]",
        "MOV RAX, [0x2000]",
        "HALT"
    ])
    assert_reg("RAX", 42, "LOCK INC [mem]")
    assert_mem(0x2000, 42, "LOCK INC memory verify")

    # LOCK DEC [mem]
    reset_harness()
    run_asm([
        "MOV [0x2000], 10",
        "LOCK DEC QWORD [0x2000]",
        "MOV RAX, [0x2000]",
        "HALT"
    ])
    assert_reg("RAX", 9, "LOCK DEC [mem]")
    assert_mem(0x2000, 9, "LOCK DEC memory verify")

    # LOCK INC multiple times
    reset_harness()
    run_asm([
        "MOV [0x2000], 0",
        "LOCK INC QWORD [0x2000]",
        "LOCK INC QWORD [0x2000]",
        "LOCK INC QWORD [0x2000]",
        "MOV RAX, [0x2000]",
        "HALT"
    ])
    assert_reg("RAX", 3, "LOCK INC x3")

# --- LOCK AND / OR / XOR ---
func _run_lock_bitwise_tests() -> void:
    # LOCK AND [mem], reg
    reset_harness()
    run_asm([
        "MOV [0x2000], 0xFF",
        "MOV RBX, 0x0F",
        "LOCK AND [0x2000], RBX",
        "MOV RAX, [0x2000]",
        "HALT"
    ])
    assert_reg("RAX", 0x0F, "LOCK AND [mem], reg")
    assert_mem(0x2000, 0x0F, "LOCK AND memory verify")

    # LOCK OR [mem], reg
    reset_harness()
    run_asm([
        "MOV [0x2000], 0xF0",
        "MOV RBX, 0x0F",
        "LOCK OR [0x2000], RBX",
        "MOV RAX, [0x2000]",
        "HALT"
    ])
    assert_reg("RAX", 0xFF, "LOCK OR [mem], reg")
    assert_mem(0x2000, 0xFF, "LOCK OR memory verify")

    # LOCK XOR [mem], reg
    reset_harness()
    run_asm([
        "MOV [0x2000], 0xFF",
        "MOV RBX, 0x0F",
        "LOCK XOR [0x2000], RBX",
        "MOV RAX, [0x2000]",
        "HALT"
    ])
    assert_reg("RAX", 0xF0, "LOCK XOR [mem], reg")
    assert_mem(0x2000, 0xF0, "LOCK XOR memory verify")

# --- LOCK XCHG (implicit LOCK on XCHG with memory) ---
func _run_lock_xchg_tests() -> void:
    # XCHG reg, [mem] — should be implicitly locked
    reset_harness()
    run_asm([
        "MOV [0x2000], 42",
        "MOV RAX, 99",
        "XCHG RAX, [0x2000]",
        "HALT"
    ])
    assert_reg("RAX", 42, "XCHG reg, [mem] — reg gets old mem value")
    assert_mem(0x2000, 99, "XCHG reg, [mem] — mem gets old reg value")

    # LOCK XCHG explicit prefix (same behavior)
    reset_harness()
    run_asm([
        "MOV [0x2000], 7",
        "MOV RBX, 13",
        "LOCK XCHG RBX, [0x2000]",
        "HALT"
    ])
    assert_reg("RBX", 7, "LOCK XCHG explicit — reg gets old mem")
    assert_mem(0x2000, 13, "LOCK XCHG explicit — mem gets old reg")

# --- CMPXCHG ---
func _run_cmpxchg_tests() -> void:
    # CMPXCHG [mem], reg — match case (RAX == [mem])
    # When RAX == [mem]: ZF=1, [mem] <- src_reg
    reset_harness()
    run_asm([
        "MOV [0x2000], 42",
        "MOV RAX, 42",        ; RAX == [0x2000], so exchange should happen
        "MOV RBX, 99",
        "LOCK CMPXCHG [0x2000], RBX",
        "HALT"
    ])
    assert_reg("RAX", 42, "CMPXCHG match — RAX unchanged")
    assert_mem(0x2000, 99, "CMPXCHG match — mem gets RBX value")

    # CMPXCHG [mem], reg — mismatch case (RAX != [mem])
    # When RAX != [mem]: ZF=0, RAX <- [mem]
    reset_harness()
    run_asm([
        "MOV [0x2000], 50",
        "MOV RAX, 42",        ; RAX != [0x2000], no exchange
        "MOV RBX, 99",
        "LOCK CMPXCHG [0x2000], RBX",
        "HALT"
    ])
    assert_reg("RAX", 50, "CMPXCHG mismatch — RAX gets mem value")
    assert_mem(0x2000, 50, "CMPXCHG mismatch — mem unchanged")

    # CMPXCHG used in a spin-lock pattern (CAS loop)
    reset_harness()
    run_asm([
        "MOV [0x2000], 0",     ; lock = 0 (unlocked)
        "MOV RAX, 0",          ; expected = 0
        "MOV RCX, 1",          ; desired = 1
        "LOCK CMPXCHG [0x2000], RCX",
        "MOV RDX, [0x2000]",   ; RDX should be 1 (locked)
        "HALT"
    ])
    assert_reg("RAX", 0, "CAS lock acquire — RAX still 0 (matched)")
    assert_reg("RDX", 1, "CAS lock acquire — lock set to 1")
    assert_mem(0x2000, 1, "CAS lock acquire — memory is 1")

# --- LOCK BTS / LOCK BTR ---
func _run_lock_bts_btr_tests() -> void:
    # LOCK BTS [mem], bit — atomically test and set bit
    reset_harness()
    run_asm([
        "MOV [0x2000], 0",
        "LOCK BTS QWORD [0x2000], 3",   ; Set bit 3 (value becomes 8)
        "MOV RAX, [0x2000]",
        "HALT"
    ])
    assert_reg("RAX", 8, "LOCK BTS bit 3")
    assert_mem(0x2000, 8, "LOCK BTS memory verify")

    # LOCK BTR [mem], bit — atomically test and reset bit
    reset_harness()
    run_asm([
        "MOV [0x2000], 0xFF",
        "LOCK BTR QWORD [0x2000], 0",   ; Clear bit 0 (0xFF -> 0xFE)
        "MOV RAX, [0x2000]",
        "HALT"
    ])
    assert_reg("RAX", 0xFE, "LOCK BTR bit 0")
    assert_mem(0x2000, 0xFE, "LOCK BTR memory verify")

# --- LOCK NEG / LOCK NOT ---
func _run_lock_neg_not_tests() -> void:
    # LOCK NEG [mem] — atomically negate
    reset_harness()
    run_asm([
        "MOV [0x2000], 42",
        "LOCK NEG QWORD [0x2000]",
        "MOV RAX, [0x2000]",
        "HALT"
    ])
    assert_reg("RAX", -42, "LOCK NEG [mem]")
    assert_mem(0x2000, -42, "LOCK NEG memory verify")

    # LOCK NOT [mem] — atomically bitwise NOT
    reset_harness()
    run_asm([
        "MOV [0x2000], 0",
        "LOCK NOT QWORD [0x2000]",
        "MOV RAX, [0x2000]",
        "HALT"
    ])
    assert_reg("RAX", ~0, "LOCK NOT [mem]")
    assert_mem(0x2000, ~0, "LOCK NOT memory verify")
