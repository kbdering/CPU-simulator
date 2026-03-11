class_name Clock
extends Node

## Emitted when the clock transitions from low to high (or start of a cycle)
signal tick(cycle_count: int)
## Emitted when the clock transitions from high to low (or middle of a cycle)
signal tock(cycle_count: int)

@export var hz: float = 1.0 # Clock speed in Hz
@export var is_running: bool = false

var current_cycle: int = 0
var _time_accumulator: float = 0.0
var _seconds_per_cycle: float = 1.0

func _ready() -> void:
	_update_speed()

func _process(delta: float) -> void:
	if not is_running:
		return
		
	_time_accumulator += delta
	while _time_accumulator >= _seconds_per_cycle:
		_time_accumulator -= _seconds_per_cycle
		step()

func set_speed(new_hz: float) -> void:
	hz = max(0.001, new_hz) # Prevent division by zero or negative
	_update_speed()

func _update_speed() -> void:
	_seconds_per_cycle = 1.0 / hz

func start() -> void:
	is_running = true

func pause() -> void:
	is_running = false

func step() -> void:
	# A single full cycle
	current_cycle += 1
	tick.emit(current_cycle)
	tock.emit(current_cycle)

func reset() -> void:
	current_cycle = 0
	_time_accumulator = 0.0
