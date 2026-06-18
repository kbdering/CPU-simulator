extends Window

signal challenge_selected(challenge: Challenge)

@onready var item_list = $Panel/Margin/HSplit/ItemList
@onready var title_label = $Panel/Margin/HSplit/Details/TitleLabel
@onready var desc_label = $Panel/Margin/HSplit/Details/DescLabel
@onready var select_btn = $Panel/Margin/HSplit/Details/HBox/SelectBtn

var challenges: Array[Challenge] = []

func _ready() -> void:
	close_requested.connect(hide)
	about_to_popup.connect(_load_challenges)
	item_list.item_selected.connect(_on_item_selected)
	select_btn.pressed.connect(_on_select_pressed)
	_clear_details()
	_load_challenges()

const CHALLENGE_PATHS: Array[String] = [
	"res://data/challenges/01_basic_math.tres",
	"res://data/challenges/02_array_sum.tres",
	"res://data/challenges/03_conditional_logic.tres",
	"res://data/challenges/04_corrupted_memory.tres",
	"res://data/challenges/05_linked_list.tres",
	"res://data/challenges/06_message_recovery.tres",
	"res://data/challenges/07_string_manipulation.tres",
	"res://data/challenges/08_basic_encryption.tres",
	"res://data/challenges/09_hash_map.tres",
	"res://data/challenges/10_multi_core.tres",
	"res://data/challenges/11_xor_duplicate.tres",
	"res://data/challenges/12_no_mul_multiply.tres",
	"res://data/challenges/13_no_div_divide.tres",
	"res://data/challenges/14_bit_packing.tres"
]

func _load_challenges() -> void:
	challenges.clear()
	item_list.clear()
	
	for path in CHALLENGE_PATHS:
		var r = ResourceLoader.load(path) as Challenge
		if r: challenges.append(r)
			
	challenges.sort_custom(func(a, b): return a.title < b.title)
			
	var scores = Leaderboard.load_scores()
	for i in range(challenges.size()):
		var c = challenges[i]
		var locked = false
		for req in c.required_challenges:
			if not scores.has(req):
				locked = true
				break
				
		if locked:
			item_list.add_item("🔒 " + c.title)
		else:
			item_list.add_item("🔓 " + c.title)
		
	if challenges.size() > 0:
		item_list.select(0)
		_on_item_selected(0)

func _clear_details() -> void:
	title_label.text = "Select a Challenge"
	desc_label.text = ""
	select_btn.disabled = true

func _on_item_selected(index: int) -> void:
	if index >= 0 and index < challenges.size():
		var c = challenges[index]
		title_label.text = c.title
		
		var scores = Leaderboard.load_scores()
		var locked = false
		var missing_reqs = []
		for req in c.required_challenges:
			if not scores.has(req):
				locked = true
				missing_reqs.append(req)
				
		var d = c.description + "\n\n"
		if locked:
			d += "[b][color=red]LOCKED[/color][/b]\n"
			d += "Requires completing:\n"
			for req in missing_reqs:
				d += "- " + req.get_file().get_basename() + "\n"
			select_btn.disabled = true
		else:
			d += "[b]Constraints:[/b]\n"
			d += "- Max Cycles: " + str(c.max_cycles) + "\n"
			d += "- Max Instructions: " + str(c.max_instructions) + "\n"
			if c.restricted_instructions.size() > 0:
				d += "- Restricted: " + ", ".join(c.restricted_instructions) + "\n"
			select_btn.disabled = false
			
		desc_label.text = d

func _on_select_pressed() -> void:
	var selected = item_list.get_selected_items()
	if selected.size() > 0:
		challenge_selected.emit(challenges[selected[0]])
		hide()
