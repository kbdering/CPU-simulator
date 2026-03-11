import sys

def modify_tscn():
    path = "ui/components/MemoryHierarchyView.tscn"
    with open(path, "r") as f:
        lines = f.readlines()
    
    # remove lines containing Stack (lines 63-75)
    with open(path, "w") as f:
        for i, line in enumerate(lines):
            if i < 62: # 0-indexed, so 0 to 61 are kept
                f.write(line)

def modify_gd():
    path = "ui/components/memory_hierarchy_view.gd"
    with open(path, "r") as f:
        lines = f.readlines()
    
    with open(path, "w") as f:
        skip = False
        for line in lines:
            if "export var registers: Registers" in line:
                continue
            if "@onready var stack_grid" in line:
                continue
            if "if registers: # The Stack view" in line:
                skip = True
                continue
            if "func _build_stack_view() -> void:" in line:
                skip = True
                continue
            if "func _add_label(" in line:
                skip = False
            
            if skip and line.strip() == "":
                continue
                
            if not skip or "func _add_label(" in line:
                skip = False
                f.write(line)

def modify_main():
    path = "ui/main_dashboard.gd"
    with open(path, "r") as f:
        lines = f.readlines()
    
    with open(path, "w") as f:
        for line in lines:
            if "memory_view.registers =" in line:
                continue
            f.write(line)

modify_tscn()
modify_gd()
modify_main()
print("Done")
