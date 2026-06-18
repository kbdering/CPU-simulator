extends Window

@onready var title_label = $Panel/Margin/VBox/TitleLabel
@onready var cycles_val = $Panel/Margin/VBox/Grid/CyclesVal
@onready var inst_exec_val = $Panel/Margin/VBox/Grid/InstExecVal
@onready var inst_used_val = $Panel/Margin/VBox/Grid/InstUsedVal
@onready var close_btn = $Panel/Margin/VBox/CloseBtn

func _ready() -> void:
	close_requested.connect(hide)
	close_btn.pressed.connect(hide)

func show_scores(challenge_title: String, scores: Dictionary) -> void:
	title_label.text = challenge_title + " Leaderboard"
	cycles_val.text = str(scores.get("best_cycles", 0))
	inst_exec_val.text = str(scores.get("best_inst_exec", 0))
	inst_used_val.text = str(scores.get("best_inst_used", 0))
	popup_centered()
