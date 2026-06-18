extends Control

const NUM_CORES: int = 2
const CoreViewScene = preload("res://ui/components/CoreView.tscn")

@onready var play_btn = $Margin/HBox/LeftPanel/ControlsPanel/Margin/HBox/PlayBtn
@onready var pause_btn = $Margin/HBox/LeftPanel/ControlsPanel/Margin/HBox/PauseBtn
@onready var step_btn = $Margin/HBox/LeftPanel/ControlsPanel/Margin/HBox/StepBtn
@onready var speed_spin = $Margin/HBox/LeftPanel/ControlsPanel/Margin/HBox/SpeedSpin
@onready var cycle_label = $Margin/HBox/LeftPanel/ControlsPanel/Margin/HBox/CycleLabel
@onready var help_btn = $Margin/HBox/LeftPanel/ControlsPanel/Margin/HBox/HelpBtn
@onready var challenges_btn = $Margin/HBox/LeftPanel/ControlsPanel/Margin/HBox/ChallengesBtn
@onready var credits_btn = $Margin/HBox/LeftPanel/ControlsPanel/Margin/HBox/CreditsBtn
@onready var help_window = $HelpWindow
@onready var unsaved_label = $Margin/HBox/RightPanel/CodeInputWrapper/VBox/Margin/HeaderBox/UnsavedLabel
@onready var custom_asm_label = $Margin/HBox/RightPanel/CodeInputWrapper/VBox/Margin/HeaderBox/Label
@onready var challenge_desc_margin = $Margin/HBox/RightPanel/CodeInputWrapper/VBox/ChallengeDescMargin
@onready var challenge_desc_label = $Margin/HBox/RightPanel/CodeInputWrapper/VBox/ChallengeDescMargin/ChallengeDesc

@onready var cores_box_container = $Margin/HBox/LeftPanel/CoresBoxContainer
@onready var memory_view = $Margin/HBox/RightPanel/MemoryHierarchyWrapper/MemoryHierarchyView

@onready var arch_select = $Margin/HBox/LeftPanel/ControlsPanel/Margin/HBox/ArchitectureSelect
@onready var load_btn = $Margin/HBox/RightPanel/CodeInputWrapper/VBox/Margin/HeaderBox/LoadProgramBtn
@onready var submit_btn = $Margin/HBox/RightPanel/CodeInputWrapper/VBox/Margin/HeaderBox/SubmitBtn
@onready var code_tab_container = $Margin/HBox/RightPanel/CodeInputWrapper/VBox/AsmCodeEdit

@onready var challenge_select_screen = $ChallengeSelectScreen
@onready var leaderboard_ui = $LeaderboardUI
@onready var result_dialog = $ResultDialog
@onready var credits_dialog = $CreditsDialog
@onready var welcome_dialog = $WelcomeDialog

# We'll replace AsmCodeEdit with a TabContainer at runtime
var code_editors: Array[TextEdit] = []

# Shared System Backend Nodes
var clock: Clock
var memory_bus: MemoryBus
var ram: MainMemory

# SMP Arrays
var cores: Array[Core] = []
var _last_loaded_code: Array[String] = [] # Tracks state for "Unsaved Changes"

var current_challenge: Challenge = null

func _ready() -> void:
	var global_theme = Theme.new()
	global_theme.default_font_size = 20
	self.theme = global_theme
	if help_window: help_window.theme = global_theme
	if challenge_select_screen: challenge_select_screen.theme = global_theme
	if leaderboard_ui: leaderboard_ui.theme = global_theme
	if result_dialog: result_dialog.theme = global_theme
	if credits_dialog: credits_dialog.theme = global_theme
	if welcome_dialog: 
		welcome_dialog.theme = global_theme
		welcome_dialog.popup_centered()

	_init_backend()
	_setup_code_editors()
	_connect_ui()
	_load_test_program()

func _init_backend() -> void:
	clock = Clock.new()
	add_child(clock)
	clock.hz = speed_spin.value
	
	ram = MainMemory.new()
	add_child(ram)
	var l3 = Cache.new()
	l3.hit_latency = 40
	l3.cache_size_bytes = 1048576 # 1MB shared L3
	add_child(l3)
	
	memory_bus = MemoryBus.new()
	add_child(memory_bus)
	memory_bus.ram = ram
	memory_bus.l3_cache = l3
	
	for i in range(NUM_CORES):
		var core = Core.new()
		core.core_id = i
		core.memory_bus = memory_bus
		add_child(core)
		cores.append(core)
		
		# Specialized Private Caches
		var l1d = Cache.new()
		l1d.hit_latency = 4
		l1d.cache_size_bytes = 32768
		add_child(l1d)
		
		var l1i = Cache.new()
		l1i.hit_latency = 4
		add_child(l1i)
		
		var l2 = Cache.new()
		l2.hit_latency = 14
		l2.cache_size_bytes = 262144
		add_child(l2)
		
		memory_bus.register_core(i, l1d, l1i, l2)
		
		# Connect Clock
		clock.tick.connect(core.tick)
		
		# Instantiate UI View
		var core_view = CoreViewScene.instantiate()
		core_view.name = "Core %d" % i
		core_view.core = core
		cores_box_container.add_child(core_view)
		
	clock.tick.connect(_on_tick)
	
	memory_view.memory_bus = memory_bus

func _setup_code_editors() -> void:
	# Replace the single AsmCodeEdit with a TabContainer holding one TextEdit per core
	var parent = code_tab_container.get_parent()
	var idx = code_tab_container.get_index()
	
	var tab_cont = TabContainer.new()
	tab_cont.name = "AsmTabs"
	tab_cont.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tab_cont.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	
	for i in range(NUM_CORES):
		var edit = TextEdit.new()
		edit.name = "Core %d" % i
		edit.size_flags_vertical = Control.SIZE_EXPAND_FILL
		edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		edit.set("theme_override_colors/background_color", Color(0.08, 0.08, 0.08))
		edit.set("theme_override_colors/font_color", Color(0.0, 1.0, 0.4))
		edit.add_theme_font_size_override("font_size", 22)
		edit.text_changed.connect(_on_code_changed)
		tab_cont.add_child(edit)
		code_editors.append(edit)
		_last_loaded_code.append("")
	
	parent.remove_child(code_tab_container)
	parent.add_child(tab_cont)
	parent.move_child(tab_cont, idx)

func _connect_ui() -> void:
	play_btn.pressed.connect(clock.start)
	pause_btn.pressed.connect(clock.pause)
	step_btn.pressed.connect(clock.step)
	speed_spin.value_changed.connect(clock.set_speed)
	load_btn.pressed.connect(_on_load_custom_program)
	help_btn.pressed.connect(func(): help_window.popup_centered())
	challenges_btn.pressed.connect(func(): challenge_select_screen.popup_centered())
	credits_btn.pressed.connect(func(): credits_dialog.popup_centered())
	challenge_select_screen.challenge_selected.connect(_on_challenge_selected)
	submit_btn.pressed.connect(_on_submit_solution_pressed)
	help_window.use_example_requested.connect(_on_use_example_requested)
	arch_select.item_selected.connect(_on_architecture_changed)

func _on_challenge_selected(challenge: Challenge) -> void:
	current_challenge = challenge
	custom_asm_label.text = "Challenge: " + challenge.title
	if challenge_desc_margin: challenge_desc_margin.visible = true
	if challenge_desc_label: challenge_desc_label.text = challenge.description
	submit_btn.visible = true
	
	for i in range(code_editors.size()):
		code_editors[i].text = ""
		_last_loaded_code[i] = ""
		
	_sync_unsaved_indicator()
	
	clock.pause()
	clock.reset()
	ram.reset()
	for core in cores:
		core.reset()
		var caches = memory_bus.core_caches[core.core_id]
		caches["L1D"].reset()
		caches["L1I"].reset()
		caches["L2"].reset()
		
	for addr in challenge.initial_memory:
		var val = challenge.initial_memory[addr]
		ram.write_byte(addr, val & 0xFF)
		ram.write_byte(addr+1, (val >> 8) & 0xFF)
		ram.write_byte(addr+2, (val >> 16) & 0xFF)
		ram.write_byte(addr+3, (val >> 24) & 0xFF)
		ram.write_byte(addr+4, (val >> 32) & 0xFF)
		ram.write_byte(addr+5, (val >> 40) & 0xFF)
		ram.write_byte(addr+6, (val >> 48) & 0xFF)
		ram.write_byte(addr+7, (val >> 56) & 0xFF)

	for core in cores:
		for reg in challenge.initial_registers:
			core.registers.write_register(reg, challenge.initial_registers[reg])
			
	cycle_label.text = "Cycle: 0"

func _on_submit_solution_pressed() -> void:
	if current_challenge == null: return
	if not _validate_syntax(): return
	
	var user_asm = ""
	for i in range(code_editors.size()):
		user_asm += code_editors[i].text + "\n"
		
	var validator = ChallengeValidator.new()
	add_child(validator)
	var is_ooo = (arch_select.selected == 0)
	var res = validator.validate(current_challenge, user_asm, is_ooo)
	validator.queue_free()
	
	if res.passed:
		var chall_id = current_challenge.resource_path
		var is_new_best = Leaderboard.submit_score(chall_id, res.cycles, res.instructions_executed, res.instructions_used)
		var msg = "Success! You completed the challenge.\n"
		msg += "Cycles: %d\n" % res.cycles
		msg += "Inst Executed: %d\n" % res.instructions_executed
		msg += "Inst Used: %d\n" % res.instructions_used
		if is_new_best:
			msg += "\n🎉 NEW HIGH SCORE! 🎉"
		
		result_dialog.dialog_text = msg
		result_dialog.popup_centered()
		leaderboard_ui.show_scores(current_challenge.title, Leaderboard.get_scores(chall_id))
	else:
		result_dialog.dialog_text = "Challenge Failed.\n\n" + res.error_message
		result_dialog.popup_centered()

func _on_architecture_changed(index: int) -> void:
	# 0 = Tomasulo, 1 = Superscalar
	var use_ooo = (index == 0)
	for core in cores:
		core.use_ooo = use_ooo
		# Request CoreView to update its visibility
		var core_view = get_node_or_null("Margin/HBox/LeftPanel/CoresBoxContainer/Core %d" % core.core_id)
		if core_view and core_view.has_method("_update_architecture_visibility"):
			core_view._update_architecture_visibility()
	_on_load_custom_program()

func _on_tick(cycle: int) -> void:
	cycle_label.text = "Cycle: %d" % cycle
	memory_view.current_cycle = cycle

func _on_load_custom_program() -> void:
	if not _validate_syntax(): return
	clock.pause()
	clock.reset()
	ram.reset()
	
	for core in cores:
		core.reset()
		
		var caches = memory_bus.core_caches[core.core_id]
		caches["L1D"].reset()
		caches["L1I"].reset()
		caches["L2"].reset()
	
	if current_challenge != null:
		for addr in current_challenge.initial_memory:
			var val = current_challenge.initial_memory[addr]
			ram.write_byte(addr, val & 0xFF)
			ram.write_byte(addr+1, (val >> 8) & 0xFF)
			ram.write_byte(addr+2, (val >> 16) & 0xFF)
			ram.write_byte(addr+3, (val >> 24) & 0xFF)
			ram.write_byte(addr+4, (val >> 32) & 0xFF)
			ram.write_byte(addr+5, (val >> 40) & 0xFF)
			ram.write_byte(addr+6, (val >> 48) & 0xFF)
			ram.write_byte(addr+7, (val >> 56) & 0xFF)

		for core in cores:
			for reg in current_challenge.initial_registers:
				core.registers.write_register(reg, current_challenge.initial_registers[reg])
	
	# Load each core's specific program
	var core_programs = []
	core_programs.resize(cores.size())
	for i in range(cores.size()):
		var arr: Array[String] = []
		core_programs[i] = arr
		
	var raw_text_0 = code_editors[0].text
	var uppercase_text_0 = raw_text_0.to_upper()
	var has_any_tags = (uppercase_text_0.find("[CPU0]") != -1) or (uppercase_text_0.find("[CPU1]") != -1)
	
	if has_any_tags:
		# Use single-box tag routing
		var raw_lines = raw_text_0.split("\n")
		var current_target_core = -1
		
		for line in raw_lines:
			var txt = line
			var comment_idx = txt.find(";")
			if comment_idx != -1: txt = txt.substr(0, comment_idx)
			txt = txt.strip_edges()
			if txt == "": continue
			
			var upper_line = txt.to_upper()
			var is_tag = false
			for i in range(cores.size()):
				if upper_line.begins_with("[CPU%d]" % i):
					current_target_core = i
					is_tag = true
					break
					
			if not is_tag:
				if current_target_core >= 0 and current_target_core < cores.size():
					core_programs[current_target_core].append(txt)
				elif current_target_core == -1:
					# Apply to all cores if no tag specified yet
					for i in range(cores.size()):
						core_programs[i].append(txt)
	else:
		# Fallback: Read each editor tab independently
		for i in range(cores.size()):
			var text = code_editors[i].text if i < code_editors.size() else code_editors[0].text
			var raw_lines = text.split("\n")
			for line in raw_lines:
				var txt = line
				var comment_idx = txt.find(";")
				if comment_idx != -1: txt = txt.substr(0, comment_idx)
				txt = txt.strip_edges()
				if txt == "": continue
				core_programs[i].append(txt)

	# Load into each core
	for i in range(cores.size()):
		var instructions = core_programs[i]
		if instructions.size() == 0:
			instructions.append("HALT")
			
		var pipe = cores[i].get_active_pipeline()
		pipe.load_program(0x1000, instructions)
		pipe._emit_state()
		
		# Sync tracked code
		_last_loaded_code[i] = code_editors[i].text
		
	_sync_unsaved_indicator()
	cycle_label.text = "Cycle: 0"

func _load_test_program() -> void:
	# Core 0: Deep Call Stack with NOPs for Superscalar & OoO Memory Bottlenecks
	var program_0: Array[String] = [
		"; CORE 0: Deep Stack & RAW Hazard Mitigation",
		"main:",
		"MOV RSP, 0x1000",
		"MOV RAX, 0",
		"MOV RBX, 5",
		"loop:",
		"CMP RAX, RBX",
		"NOP            ; Prevent grouping with JE",
		"JE done",
		"PUSH RAX",
		"CALL add_to_stack",
		"CALL complex_math ; Deep call stack",
		"POP RAX",
		"NOP            ; Prevent Load-to-Use hazard",
		"INC RAX",
		"JMP loop",
		"done:",
		"HALT",
		"",
		"add_to_stack:",
		"MOV RCX, [RSP + 8] ; Look past Return Address",
		"NOP",
		"ADD RCX, 100",
		"NOP",
		"MOV [RSP + 8], RCX",
		"RET",
		"",
		"complex_math:",
		"PUSH RDX",
		"MOV RDX, 50",
		"ADD RDX, 50",
		"POP RDX",
		"RET"
	]
	
	# Core 1: Complex Out-of-Order Memory Bottleneck Scenario
	var program_1: Array[String] = [
		"; CORE 1: OoO Memory Bottleneck & Cache Misses",
		"mem_test:",
		"MOV RAX, 0x2000",
		"MOV RBX, 10",
		"mem_loop:",
		"CMP RBX, 0",
		"JE mem_done",
		"MOV RCX, [RAX]     ; Cache Miss 1",
		"MOV RDX, [RAX+64]  ; Cache Miss 2 (Parallel in OoO)",
		"ADD RCX, RDX       ; Stalls waiting for both loads",
		"MOV [RAX], RCX     ",
		"ADD RAX, 128       ; Next cache lines",
		"DEC RBX",
		"JMP mem_loop",
		"mem_done:",
		"HALT"
	]
	
	var programs = [program_0, program_1]
	
	for i in range(cores.size()):
		var prog = programs[i] if i < programs.size() else programs[0]
		if i < code_editors.size():
			code_editors[i].text = "\n".join(prog)
			_last_loaded_code[i] = code_editors[i].text
		cores[i].pipeline.load_program(0x1000, prog)
		cores[i].registers.rip = 0x1000
	_sync_unsaved_indicator()

func _on_code_changed() -> void:
	_sync_unsaved_indicator()

func _sync_unsaved_indicator() -> void:
	var modified = false
	for i in range(code_editors.size()):
		if code_editors[i].text != _last_loaded_code[i]:
			modified = true
			break
	unsaved_label.visible = modified

func _on_use_example_requested(code: String) -> void:
	current_challenge = null
	submit_btn.visible = false
	if custom_asm_label: custom_asm_label.text = "Custom Assembly"
	if challenge_desc_margin: challenge_desc_margin.visible = false
		
	var upper_code = code.to_upper()
	if upper_code.contains("[CPU0]") or upper_code.contains("[CPU1]"):
		# Multi-core tagged code: Split and distribute to tabs
		var core_contents: Array[Array] = []
		for i in range(cores.size()):
			core_contents.append([])
			
		var raw_lines = code.split("\n")
		var current_target_core = -1
		
		for line in raw_lines:
			var trimmed = line.strip_edges()
			var upper_line = trimmed.to_upper()
			var is_tag = false
			for i in range(cores.size()):
				if upper_line.begins_with("[CPU%d]" % i):
					current_target_core = i
					is_tag = true
					break
			
			if not is_tag:
				if current_target_core >= 0 and current_target_core < cores.size():
					core_contents[current_target_core].append(line)
				elif current_target_core == -1:
					# No tag yet? Apply to all editors (pre-tag boilerplate)
					for i in range(cores.size()):
						core_contents[i].append(line)
		
		for i in range(cores.size()):
			code_editors[i].text = "\n".join(core_contents[i]).strip_edges()
	else:
		# Generic code: Apply to current active tab only
		var tab_cont = code_editors[0].get_parent() as TabContainer
		var current = tab_cont.current_tab
		if current >= 0 and current < code_editors.size():
			code_editors[current].text = code
			
	_sync_unsaved_indicator()
	
	
	# Automatically load the program into the hardware
	_on_load_custom_program()

func _validate_syntax() -> bool:
	var decoder = Decoder.new()
	
	# Clear all previous highlights
	for i in range(code_editors.size()):
		var editor = code_editors[i]
		var line_count = editor.get_line_count()
		for l in range(line_count):
			editor.set_line_background_color(l, Color(0, 0, 0, 0))
			
	for i in range(code_editors.size()):
		var editor = code_editors[i]
		var lines = editor.text.split("\n")
		for l in range(lines.size()):
			var txt = lines[l]
			var comment_idx = txt.find(";")
			if comment_idx != -1: txt = txt.substr(0, comment_idx)
			txt = txt.strip_edges()
			
			if txt == "" or txt.ends_with(":"): continue
			
			# Multi-core tagged code strip
			if txt.to_upper().begins_with("[CPU"):
				var end_brace = txt.find("]")
				if end_brace != -1:
					txt = txt.substr(end_brace + 1).strip_edges()
			
			var uop = decoder.decode(txt)
			if uop.error_message != "":
				editor.set_line_background_color(l, Color(0.8, 0.1, 0.1, 0.4))
				result_dialog.dialog_text = "Syntax Error on Line %d:\n%s" % [l + 1, uop.error_message]
				result_dialog.popup_centered()
				
				var tabs = editor.get_parent() as TabContainer
				if tabs: tabs.current_tab = i
				
				decoder.free()
				return false
				
	decoder.free()
	return true
