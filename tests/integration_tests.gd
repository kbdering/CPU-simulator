extends "res://tests/cpu_test_harness.gd"

func run_all_tests() -> void:
    print("=== STARTING INTEGRATION TESTS (In-Order) ===")
    setup_test(false)
    _run_factorial_recursive()
    _run_fibonacci_recursive()
    _run_array_sum_complex()
    _run_factorial_ui_example()

    print("\n=== STARTING INTEGRATION TESTS (Out-of-Order) ===")
    setup_test(true)
    _run_factorial_recursive()
    _run_fibonacci_recursive()
    _run_array_sum_complex()
    _run_factorial_ui_example()

func _run_factorial_recursive() -> void:
    # 5! = 120
    reset_harness()
    var program: Array[String] = [
        "MOV RSP, 0x3000",
        "MOV RDI, 5",
        "CALL fact",
        "HALT",
        "",
        "fact:",
        "CMP RDI, 1",
        "JLE ret_one",
        "PUSH RDI",
        "DEC RDI",
        "CALL fact",
        "POP RDI",
        "IMUL RAX, RDI",
        "RET",
        "ret_one:",
        "MOV RAX, 1",
        "RET"
    ]
    run_asm(program, 1000) # Give more cycles for recursion
    assert_reg("RAX", 120, "Recursive Factorial(5)")

func _run_factorial_ui_example() -> void:
    # This matches the "Recursive Factorial (Fixed)" UI example exactly.
    # Calculates 5! = 120
    reset_harness()
    var program: Array[String] = [
        "MOV RSP, 0x3000",
        "MOV RAX, 5",
        "PUSH RAX",
        "CALL factorial",
        "MOV R15, RAX",
        "POP RAX",
        "HALT",
        "",
        "factorial:",
        "PUSH RBP",
        "MOV RBP, RSP",
        "MOV RAX, [RBP+16]",
        "CMP RAX, 1",
        "NOP",
        "JLE fact_base",
        "MOV RBX, RAX",
        "DEC RBX",
        "PUSH RBX",
        "CALL factorial",
        "POP RBX",
        "MOV RCX, [RBP+16]",
        "NOP",
        "IMUL RAX, RCX",
        "fact_done:",
        "POP RBP",
        "RET",
        "fact_base:",
        "MOV RAX, 1",
        "JMP fact_done"
    ]
    run_asm(program, 5000)
    assert_reg("R15", 120, "UI Factorial 5! = 120 in R15")
    assert_reg("RAX", 5, "UI Factorial original RAX = 5 back from stack")

func _run_fibonacci_recursive() -> void:
    # fib(6) = 8 (0, 1, 1, 2, 3, 5, 8)
    reset_harness()
    var program: Array[String] = [
        "MOV RSP, 0x3000",
        "MOV RDI, 6",
        "CALL fib",
        "HALT",
        "",
        "fib:",
        "CMP RDI, 1",
        "JLE fib_base",
        "PUSH RDI",
        "DEC RDI",
        "CALL fib",
        "MOV RBX, RAX",
        "POP RDI",
        "SUB RDI, 2",
        "PUSH RBX",
        "CALL fib",
        "POP RBX",
        "ADD RAX, RBX",
        "RET",
        "fib_base:",
        "MOV RAX, RDI",
        "RET"
    ]
    run_asm(program, 2000)
    assert_reg("RAX", 8, "Recursive Fibonacci(6)")

func _run_array_sum_complex() -> void:
    reset_harness()
    var program: Array[String] = [
        "MOV [0x2000], 10",
        "MOV [0x2008], 20",
        "MOV [0x2010], 30",
        "MOV RBX, 0x2000",
        "MOV RCX, 0",
        "MOV RDX, 0",
        "loop:",
        "CMP RCX, 3",
        "JE done",
        "ADD RDX, [RBX + RCX * 8]",
        "INC RCX",
        "JMP loop",
        "done:",
        "MOV RAX, RDX",
        "HALT"
    ]
    run_asm(program, 1000)
    assert_reg("RAX", 60, "Array Sum (Complex Addressing)")
    assert_reg("RCX", 3, "Array Sum Counter check")
