class_name Cache
extends Node

## Simulates a basic N-way Set Associative Cache with MESI protocol support.
## Cache lines are 64 bytes.

enum MesiState { INVALID, SHARED, EXCLUSIVE, MODIFIED }

var cache_size_bytes: int = 32768 # 32KB
var associativity: int = 8
var line_size: int = 64
var hit_latency: int = 4

# Internal structures
var num_sets: int = 0
var lines: Array = [] # Array of Dictionary: {tag, state, data, lru} per line

class CacheLine:
	var tag: int = -1
	var state: int = MesiState.INVALID
	var data: Array = []
	var last_used: int = 0
	var owner_core_id: int = -1
	
	func _init():
		data.resize(64)
		data.fill(0)

func _ready() -> void:
	_init_cache()

func _init_cache() -> void:
	num_sets = cache_size_bytes / (associativity * line_size)
	lines.clear()
	for s in range(num_sets):
		var set_lines = []
		for a in range(associativity):
			set_lines.append(CacheLine.new())
		lines.append(set_lines)

# Address decomposition helpers
func get_offset(address: int) -> int:
	return address % line_size

func get_set_index(address: int) -> int:
	return (address / line_size) % num_sets

func get_tag(address: int) -> int:
	return address / (num_sets * line_size)

# Returns the cache line object if hit, else null
func lookup(address: int) -> CacheLine:
	var set_idx = get_set_index(address)
	var tag = get_tag(address)
	var set_lines = lines[set_idx]
	
	for line in set_lines:
		if line.tag == tag and line.state != MesiState.INVALID:
			return line
	return null

func read_byte(address: int, current_cycle: int) -> int:
	var line = lookup(address)
	if line:
		line.last_used = current_cycle
		return line.data[get_offset(address)]
	return -1 # Miss

# In MESI, writing usually requires Exclusive or Modified state.
# We will simulate bus requests in a higher level MemoryBus, this just does the local storage.
func write_byte(address: int, value: int, current_cycle: int) -> bool:
	var line = lookup(address)
	if line:
		# If it was shared, the bus would have to send an Invalidate first. 
		# We assume the Bus handled permissions before calling this.
		if line.state == MesiState.SHARED:
			line.state = MesiState.MODIFIED # Simplified transition for now
			
		line.data[get_offset(address)] = value & 0xFF
		line.last_used = current_cycle
		line.state = MesiState.MODIFIED
		return true
	return false # Miss

func allocate_line(address: int, new_data: Array, initial_state: int, current_cycle: int, owner_id: int = -1) -> CacheLine:
	var set_idx = get_set_index(address)
	var tag = get_tag(address)
	var set_lines = lines[set_idx]
	
	# Find invalid line or LRU
	var target_line = null
	for line in set_lines:
		if line.state == MesiState.INVALID:
			target_line = line
			break
			
	if not target_line:
		# Eviction needed (LRU)
		target_line = set_lines[0]
		for line in set_lines:
			if line.last_used < target_line.last_used:
				target_line = line
		# TODO: If target_line.state == MODIFIED, we need to write back to lower level
		# The MemoryBus will handle eviction callbacks.
		pass
		
	target_line.tag = tag
	target_line.state = initial_state
	target_line.data = new_data.duplicate()
	target_line.last_used = current_cycle
	target_line.owner_core_id = owner_id
	
	return target_line

func invalidate(address: int) -> bool:
	var line = lookup(address)
	if line:
		line.state = MesiState.INVALID
		return true
	return false

func get_state(address: int) -> int:
	var line = lookup(address)
	if line:
		return line.state
	return MesiState.INVALID

func reset() -> void:
	_init_cache()
