extends "res://tests/cpu_test_harness.gd"

func run_all_tests() -> void:
    print("=== STARTING COMPATIBILITY TESTS (In-Order) ===")
    setup_test(false)
    _run_intel_syntax_tests()
    
    print("\n=== STARTING COMPATIBILITY TESTS (Out-of-Order) ===")
    setup_test(true)
    _run_intel_syntax_tests()

func _run_intel_syntax_tests() -> void:
    # 1. PTR and Sizing
    reset_harness()
    run_asm([
        "MOV RAX, 0",
        "MOV QWORD PTR [RAX], 123",
        "MOV RCX, QWORD PTR [RAX]",
        "HALT"
    ])
    assert_reg("RCX", 123, "QWORD PTR")

    # 2. Mixed Case & Spacing
    reset_harness()
    run_asm([
        "mov eax, 100",
        "add DWORD PTR [rsp - 8], eax",
        "mov ebx, dword ptr [RSP-8]",
        "halt"
    ])
    assert_reg("RBX", 100, "Mixed Case & PTR")

    # 3. Compiler-style Labels (Dot labels)
    reset_harness()
    run_asm([
        "MOV RAX, 0",
        ".L1:",
        "ADD RAX, 1",
        "CMP RAX, 5",
        "JLE .L1",
        "HALT"
    ])
    assert_reg("RAX", 6, "Dot Labels") # Executed 6 times (0, 1, 2, 3, 4, 5) then loop ends at 6? 
    # Wait: JLE .L1 -> if RAX <= 5, jump to .L1.
    # Cycle:
    # 1: RAX=1, CMP 1, 5 (L), JLE .L1 (taken)
    # 2: RAX=2, ...
    # 5: RAX=5, CMP 5, 5 (E), JLE .L1 (taken)
    # 6: RAX=6, CMP 6, 5 (G), JLE .L1 (not taken)
    # Result should be 6.

    # 4. User's specific snippet (Reduced loop)
    reset_harness()
    run_asm([
        "main:",
        "push rbp",
        "mov rbp, rsp",
        "mov QWORD PTR [rbp-32], 0",
        "mov QWORD PTR [rbp-24], 0",
        "mov DWORD PTR [rbp-4], 0",
        "jmp .L2",
        ".L3:",
        "mov rax, QWORD PTR [rbp-32]",
        "add rax, 1",
        "mov QWORD PTR [rbp-32], rax",
        "mov rax, QWORD PTR [rbp-24]",
        "add rax, 1",
        "mov QWORD PTR [rbp-24], rax",
        "add DWORD PTR [rbp-4], 1",
        ".L2:",
        "cmp DWORD PTR [rbp-4], 10",
        "jle .L3",
        "mov eax, 0",
        "pop rbp",
        "halt"
    ], 2000)
    assert_reg("RAX", 11, "User Snippet Logic") # Loop runs 11 times (0 to 10)
