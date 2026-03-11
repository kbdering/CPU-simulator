extends VBoxContainer

@onready var fetch_list: ItemList = $TopRow/FetchPanel/VBox/FetchList
@onready var rat_list: ItemList = $TopRow/RATPanel/VBox/RATList
@onready var rs_list: ItemList = $MiddleRow/RSPanel/VBox/RSList
@onready var rob_list: ItemList = $BottomRow/ROBPanel/VBox/ROBList
@onready var stall_label: Label = $TitleBox/StallLabel

func _ready() -> void:
	pass

func update_view(state: Dictionary) -> void:
	_update_list(fetch_list, state.get("FETCH_QUEUE", []))
	_update_list(rat_list, state.get("RAT", []))
	_update_list(rs_list, state.get("RS", []))
	_update_list(rob_list, state.get("ROB", []))
	
	# Append discarded "ghost" instructions for visualization
	var discarded = state.get("DISCARDED", [])
	for item in discarded:
		var idx = rob_list.add_item(str(item))
		rob_list.set_item_custom_fg_color(idx, Color(1, 0.4, 0.4)) # Red for discarded
	
	var stall_reason = state.get("STALL_REASON", "")
	if stall_reason != "":
		stall_label.text = "STALL: " + stall_reason
		stall_label.show()
	else:
		stall_label.hide()

func _update_list(list: ItemList, items: Array) -> void:
	list.clear()
	for item in items:
		var txt = str(item)
		var idx = list.add_item(txt)
		
		# Speculation coloring
		if txt.ends_with("?"):
			list.set_item_custom_fg_color(idx, Color(0.6, 0.8, 1.0)) # Light blue for speculative
		elif txt.contains("(DISCARDED)"):
			list.set_item_custom_fg_color(idx, Color(1, 0.4, 0.4))
