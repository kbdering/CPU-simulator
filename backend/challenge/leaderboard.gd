class_name Leaderboard
extends Object

const SCORES_FILE = "user://leaderboard.json"

static func load_scores() -> Dictionary:
	if not FileAccess.file_exists(SCORES_FILE):
		return {}
		
	var file = FileAccess.open(SCORES_FILE, FileAccess.READ)
	if file == null:
		return {}
		
	var json_string = file.get_as_text()
	var json = JSON.new()
	var error = json.parse(json_string)
	if error == OK:
		var data = json.data
		if typeof(data) == TYPE_DICTIONARY:
			return data
	return {}

static func save_scores(data: Dictionary) -> void:
	var file = FileAccess.open(SCORES_FILE, FileAccess.WRITE)
	if file != null:
		var json_string = JSON.stringify(data, "\t")
		file.store_string(json_string)

## Submit a score for a challenge. Updates if it's a new best!
## Returns true if a new high score was reached in any category, else false
static func submit_score(challenge_id: String, cycles: int, inst_exec: int, inst_used: int) -> bool:
	var data = load_scores()
	var new_high_score = false
	
	if not data.has(challenge_id):
		data[challenge_id] = {
			"best_cycles": cycles,
			"best_inst_exec": inst_exec,
			"best_inst_used": inst_used
		}
		new_high_score = true
	else:
		var prev = data[challenge_id]
		if cycles < prev["best_cycles"] or prev["best_cycles"] == 0:
			prev["best_cycles"] = cycles
			new_high_score = true
		if inst_exec < prev["best_inst_exec"] or prev["best_inst_exec"] == 0:
			prev["best_inst_exec"] = inst_exec
			new_high_score = true
		if inst_used < prev["best_inst_used"] or prev["best_inst_used"] == 0:
			prev["best_inst_used"] = inst_used
			new_high_score = true
			
	if new_high_score:
		save_scores(data)
		
	return new_high_score

static func get_scores(challenge_id: String) -> Dictionary:
	var data = load_scores()
	if data.has(challenge_id):
		return data[challenge_id]
	return {
		"best_cycles": 0,
		"best_inst_exec": 0,
		"best_inst_used": 0
	}
