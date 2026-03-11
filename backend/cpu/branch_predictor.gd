class_name BranchPredictor
extends Node

## A simple bimodal Branch Predictor (Branch History Table) and a Branch Target Buffer (BTB).

enum PredictionState {
	STRONGLY_NOT_TAKEN = 0,
	WEAKLY_NOT_TAKEN = 1,
	WEAKLY_TAKEN = 2,
	STRONGLY_TAKEN = 3
}

var bht: Dictionary = {} # address (int) -> PredictionState 
var btb: Dictionary = {} # address (int) -> target_address (int)

var hits: int = 0
var misses: int = 0

signal branch_predicted(address: int, predicted_taken: bool)
signal branch_resolved(address: int, was_correct: bool, actual_taken: bool)

func predict(address: int) -> Dictionary:
	var result = {
		"taken": false,
		"target": 0
	}
	
	if not bht.has(address):
		# Default to weakly not taken for new branches
		bht[address] = PredictionState.WEAKLY_NOT_TAKEN
		
	var state = bht[address]
	if state == PredictionState.WEAKLY_TAKEN or state == PredictionState.STRONGLY_TAKEN:
		result["taken"] = true
		if btb.has(address):
			result["target"] = btb[address]
		else:
			# Predict taken but no target known (rare, usually BTB is updated together)
			pass
			
	branch_predicted.emit(address, result["taken"])
	return result

func update(address: int, actual_taken: bool, actual_target: int, predicted_taken: bool) -> void:
	if not bht.has(address):
		bht[address] = PredictionState.WEAKLY_NOT_TAKEN
		
	var state = bht[address]
	var was_correct = (predicted_taken == actual_taken)
	
	if was_correct:
		hits += 1
	else:
		misses += 1
		
	# Update 2-bit saturating counter
	if actual_taken:
		if state < PredictionState.STRONGLY_TAKEN:
			bht[address] = state + 1
		btb[address] = actual_target # Update/Set BTB on taken branches
	else:
		if state > PredictionState.STRONGLY_NOT_TAKEN:
			bht[address] = state - 1
			
	branch_resolved.emit(address, was_correct, actual_taken)

func get_accuracy() -> float:
	var total = hits + misses
	if total == 0:
		return 0.0
	return float(hits) / float(total)

func reset() -> void:
	bht.clear()
	btb.clear()
	hits = 0
	misses = 0
