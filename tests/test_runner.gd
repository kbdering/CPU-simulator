extends SceneTree

func _init() -> void:
    call_deferred("_run_tests")

func _run_tests() -> void:
    await process_frame
    
    print("\n--- STARTING CPU SIMULATOR TEST SUITE ---")
    
    # Instruction Tests
    var i_tests = load("res://tests/instruction_tests.gd").new()
    root.add_child(i_tests)
    await process_frame
    i_tests.run_all_tests()
    i_tests.print_summary()
    
    # Integration Tests
    var n_tests = load("res://tests/integration_tests.gd").new()
    root.add_child(n_tests)
    await process_frame
    n_tests.run_all_tests()
    n_tests.print_summary()

    # Compatibility Tests
    var c_tests = load("res://tests/compatibility_tests.gd").new()
    root.add_child(c_tests)
    await process_frame
    c_tests.run_all_tests()
    c_tests.print_summary()
    
    print("\n--- ALL TESTS COMPLETE ---")
    
    # Clean up
    i_tests.queue_free()
    n_tests.queue_free()
    c_tests.queue_free()
    
    quit()
