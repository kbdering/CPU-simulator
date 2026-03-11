extends Control

@export var branch_predictor: BranchPredictor:
	set(val):
		if branch_predictor and branch_predictor.branch_resolved.is_connected(_on_branch_resolved):
			branch_predictor.branch_resolved.disconnect(_on_branch_resolved)
		branch_predictor = val
		if branch_predictor:
			if not branch_predictor.branch_resolved.is_connected(_on_branch_resolved):
				branch_predictor.branch_resolved.connect(_on_branch_resolved)
			if is_node_ready():
				_update_view()

@onready var stats_label = $Panel/VBox/StatsLabel
@onready var table_grid = $Panel/VBox/Scroll/TableGrid

func _ready() -> void:
	if branch_predictor:
		if not branch_predictor.branch_resolved.is_connected(_on_branch_resolved):
			branch_predictor.branch_resolved.connect(_on_branch_resolved)
		_update_view()

func _on_branch_resolved(address: int, was_correct: bool, actual_taken: bool) -> void:
	_update_view()

func _update_view() -> void:
	if not branch_predictor: return
	
	# Clear old rows (keep first 3 headers)
	while table_grid.get_child_count() > 3:
		var child = table_grid.get_child(table_grid.get_child_count() - 1)
		table_grid.remove_child(child)
		child.queue_free()
		
	# Update Stats
	stats_label.text = "Accuracy: %.2f%% (Hits: %d | Misses: %d)" % [
		branch_predictor.get_accuracy() * 100.0,
		branch_predictor.hits,
		branch_predictor.misses
	]
	
	# Build Table - show only 5 most recent entries (LRU)
	var addrs = branch_predictor.bht.keys()
	# Sort by address descending as a simple "most recently added" heuristic
	# (In reality we'd track timestamps, but BHT is small enough)
	addrs.sort()
	addrs.reverse()
	var shown = 0
	for addr in addrs:
		if shown >= 5: break
		var state = branch_predictor.bht[addr]
		var target = branch_predictor.btb.get(addr, 0)
		
		var addr_lbl = Label.new()
		addr_lbl.text = "0x%X" % addr
		addr_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		table_grid.add_child(addr_lbl)
		
		var state_lbl = Label.new()
		match state:
			BranchPredictor.PredictionState.STRONGLY_NOT_TAKEN: state_lbl.text = "Strongly NT"
			BranchPredictor.PredictionState.WEAKLY_NOT_TAKEN: state_lbl.text = "Weakly NT"
			BranchPredictor.PredictionState.WEAKLY_TAKEN: state_lbl.text = "Weakly Taken"
			BranchPredictor.PredictionState.STRONGLY_TAKEN: state_lbl.text = "Strongly Taken"
		state_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		table_grid.add_child(state_lbl)
		
		var tgt_lbl = Label.new()
		if target != 0:
			tgt_lbl.text = "0x%X" % target
		else:
			tgt_lbl.text = "---"
		tgt_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		table_grid.add_child(tgt_lbl)
		shown += 1
