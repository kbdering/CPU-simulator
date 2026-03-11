extends SceneTree

func _init() -> void:
    var text = "MOV R9, 16\r\nSHR R9, 2          ; Expected: R9 = 4 (16 >> 2)"
    var arr = text.split("\n")
    for line in arr:
        print("Raw Line: '", line, "'")
        var trimmed = line.strip_edges()
        var comment_pos = trimmed.find(";")
        if comment_pos != -1:
            trimmed = trimmed.substr(0, comment_pos).strip_edges()
        print("Trimmed Line: '", trimmed, "'")
    quit()
