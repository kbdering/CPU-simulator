extends SceneTree

func _init() -> void:
    var raw_code = """[CPU0]
main:
; Bitwise Logic
MOV RAX, 0b1100    ; 12 in decimal
MOV RBX, 0b1010    ; 10 in decimal

AND RAX, RBX       ; Expected: RAX = 0b1000 (8)
MOV RCX, 0b1100
OR RCX, RBX        ; Expected: RCX = 0b1110 (14)
MOV RDX, 0b1100
XOR RDX, RBX       ; Expected: RDX = 0b0110 (6)

; Bit Shifts
MOV R8, 1
SHL R8, 3          ; Expected: R8 = 8 (1 << 3)
MOV R9, 16
SHR R9, 2          ; Expected: R9 = 4 (16 >> 2)

HALT"""
    
    var core_contents: Array[Array] = [[], []]
    var raw_lines = raw_code.split("\n")
    var current_target_core = -1
    
    for line in raw_lines:
        var trimmed = line.strip_edges()
        var upper_line = trimmed.to_upper()
        var is_tag = false
        for i in range(2):
            if upper_line.begins_with("[CPU%d]" % i):
                current_target_core = i
                is_tag = true
                break
        
        if not is_tag:
            if current_target_core >= 0 and current_target_core < 2:
                core_contents[current_target_core].append(line)
            elif current_target_core == -1:
                # No tag yet? Apply to all editors (pre-tag boilerplate)
                for i in range(2):
                    core_contents[i].append(line)
    
    var editor_text = "\n".join(core_contents[0]).strip_edges()
    print("--- EDITOR TEXT ---")
    print(editor_text)
    
    # Now simulate load_program
    var core_programs = [[], []]
    var raw_lines_2 = editor_text.split("\n")
    
    for line in raw_lines_2:
        var txt = line
        var comment_idx = txt.find(";")
        if comment_idx != -1: txt = txt.substr(0, comment_idx)
        txt = txt.strip_edges()
        if txt == "": continue
        core_programs[0].append(txt)
        
    print("\n--- FINAL INSTRUCTIONS ---")
    for i in core_programs[0]:
        print("'%s'" % i)
        
    print("\n--- DECODER OUTPUT ---")
    var decoder = load("res://backend/isa/decoder.gd").new()
    for inst in core_programs[0]:
        # Emulate pipeline.gd load
        var trimmed = inst.strip_edges()
        if trimmed == "" or trimmed.begins_with(";"): continue
        if trimmed.ends_with(":"): continue
        var comment_pos = trimmed.find(";")
        if comment_pos != -1: trimmed = trimmed.substr(0, comment_pos).strip_edges()
        
        var u = decoder.decode(trimmed)
        print(trimmed, " -> ", u.opcode, " : ", 
            u.src_op1.value if u.src_op1 else "null", ", ", 
            u.src_op2.value if u.src_op2 else "null", " | const val2: ", 
            u.src_op2.int_val if u.src_op2 and u.src_op2.type == 2 else "NA")
            
    quit()
