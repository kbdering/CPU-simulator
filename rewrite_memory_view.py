import sys

content = """[gd_scene format=3 uid="uid://cbjpjc7oyyhgk"]

[ext_resource type="Script" path="res://ui/components/memory_hierarchy_view.gd" id="1_a2b3c"]

[node name="MemoryHierarchyView" type="Control"]
layout_mode = 3
anchors_preset = 15
anchor_right = 1.0
anchor_bottom = 1.0
grow_horizontal = 2
grow_vertical = 2
script = ExtResource("1_a2b3c")

[node name="Panel" type="PanelContainer" parent="."]
layout_mode = 1
anchors_preset = 15
anchor_right = 1.0
anchor_bottom = 1.0
grow_horizontal = 2
grow_vertical = 2

[node name="VBox" type="VBoxContainer" parent="Panel"]
layout_mode = 2

[node name="Header" type="Label" parent="Panel/VBox"]
layout_mode = 2
text = "Memory & Caches"
horizontal_alignment = 1

[node name="ScrollOut" type="ScrollContainer" parent="Panel/VBox"]
layout_mode = 2
size_flags_vertical = 3

[node name="ContentVBox" type="VBoxContainer" parent="Panel/VBox/ScrollOut"]
layout_mode = 2
size_flags_horizontal = 3
theme_override_constants/separation = 20

[node name="L1D" type="VBoxContainer" parent="Panel/VBox/ScrollOut/ContentVBox"]
layout_mode = 2

[node name="Header" type="Label" parent="Panel/VBox/ScrollOut/ContentVBox/L1D"]
layout_mode = 2
text = "L1 Data Caches"
horizontal_alignment = 1

[node name="L2" type="VBoxContainer" parent="Panel/VBox/ScrollOut/ContentVBox"]
layout_mode = 2

[node name="Header" type="Label" parent="Panel/VBox/ScrollOut/ContentVBox/L2"]
layout_mode = 2
text = "L2 Caches"
horizontal_alignment = 1

[node name="L3_Shared" type="VBoxContainer" parent="Panel/VBox/ScrollOut/ContentVBox"]
layout_mode = 2

[node name="Header" type="Label" parent="Panel/VBox/ScrollOut/ContentVBox/L3_Shared"]
layout_mode = 2
text = "L3 Shared Caches"
horizontal_alignment = 1

[node name="Stack" type="VBoxContainer" parent="Panel/VBox/ScrollOut/ContentVBox"]
layout_mode = 2

[node name="Header" type="Label" parent="Panel/VBox/ScrollOut/ContentVBox/Stack"]
layout_mode = 2
text = "Call Stack (Core 0)"
horizontal_alignment = 1

[node name="Grid" type="GridContainer" parent="Panel/VBox/ScrollOut/ContentVBox/Stack"]
layout_mode = 2
size_flags_horizontal = 3
columns = 2
"""

with open("ui/components/MemoryHierarchyView.tscn", "w") as f:
    f.write(content)

print("Done")
