class_name MemoryBus
extends Node

## Handles requests from CPUs to their L1 caches, and propagates misses down to L2, L3, and RamNuma.
## Also orchestrates MESI cache coherence protocol messages (BusRd, BusRdX, BusUpgr).

@export var ram: MainMemory
@export var l3_cache: Cache
# Dictionary of CPU ID -> Dictionary of { "L1D": Cache, "L1I": Cache, "L2": Cache }
var core_caches: Dictionary = {}

var pending_requests: Array = [] # Simulate bus contention and latency

# Bus lock state for LOCK prefix (atomic operations)
var locked_by_core_id: int = -1 # Which core holds the bus lock (-1 = none)
var lock_address: int = -1       # Address being locked
var bus_lock_penalty: int = 10   # Extra cycles for asserting the bus lock

enum BusMessage { READ, READ_EXCLUSIVE, UPGRADE, WRITE_BACK }

func register_core(core_id: int, l1d: Cache, l1i: Cache, l2: Cache) -> void:
	core_caches[core_id] = {
		"L1D": l1d,
		"L1I": l1i,
		"L2": l2
	}

# Returns a Dictionary: { "latency": int, "data": int }
func request_read_sized(core_id: int, address: int, size_bytes: int, request_cycle: int) -> Dictionary:
	var l1d = core_caches[core_id]["L1D"]
	var line = l1d.lookup(address)
	
	if line:
		return { "latency": l1d.hit_latency, "data": _read_sized_from_line(line, address, size_bytes) }
		
	# Cache Miss Logic
	var l2 = core_caches[core_id]["L2"]
	var upper_line = l2.lookup(address)
	var latency_accum = 0
	if upper_line:
		latency_accum = l2.hit_latency
	elif l3_cache:
		upper_line = l3_cache.lookup(address)
		if upper_line:
			latency_accum = l2.hit_latency + l3_cache.hit_latency
			
	var snoop_result = _broadcast_snoop(core_id, address, BusMessage.READ)
	var data_block = null
	var final_state = Cache.MesiState.SHARED if snoop_result["found_in_others"] else Cache.MesiState.EXCLUSIVE
	
	if snoop_result["modified_data"] != null:
		data_block = snoop_result["modified_data"]
		final_state = Cache.MesiState.SHARED
		ram.write_block(address, data_block) # Write back to RAM
		if l3_cache: l3_cache.allocate_line(address, data_block, final_state, request_cycle)
	elif upper_line:
		data_block = upper_line.data.duplicate()
		if snoop_result["found_in_others"]: final_state = Cache.MesiState.SHARED
	else:
		# Main Memory Fallback
		latency_accum += ram.determine_latency(address, core_id)
		data_block = ram.get_block(address)
		
	# Allocate up the hierarchy
	l2.allocate_line(address, data_block, final_state, request_cycle, core_id)
	var new_line = l1d.allocate_line(address, data_block, final_state, request_cycle, core_id)
	
	return {
		"latency": l1d.hit_latency + latency_accum + snoop_result["penalty"],
		"data": _read_sized_from_line(new_line, address, size_bytes)
	}

func request_write_sized(core_id: int, address: int, value: int, size_bytes: int, request_cycle: int) -> int:
	var l1d = core_caches[core_id]["L1D"]
	var l2 = core_caches[core_id]["L2"]
	var current_line = l1d.lookup(address)
	var total_latency = 0
	
	# MESI Enforcement
	if not current_line or current_line.state == Cache.MesiState.SHARED:
		var msg = BusMessage.READ_EXCLUSIVE if not current_line else BusMessage.UPGRADE
		if not current_line:
			var read_res = request_read_sized(core_id, address, 8, request_cycle) # Always fetch 64-bit line
			total_latency += read_res["latency"]
			current_line = l1d.lookup(address)
			
		var snoop = _broadcast_snoop(core_id, address, msg)
		total_latency += snoop["penalty"]
		
		# CRITICAL: If someone had it MODIFIED, we MUST take their data
		if snoop["modified_data"] != null:
			var data = snoop["modified_data"]
			if current_line:
				current_line.data = data.duplicate()
			l2.allocate_line(address, data, Cache.MesiState.EXCLUSIVE, request_cycle, core_id)
			if not current_line:
				current_line = l1d.allocate_line(address, data, Cache.MesiState.EXCLUSIVE, request_cycle, core_id)

	# Final local write (now guaranteed to be MODIFIED or EXCLUSIVE)
	if current_line:
		current_line.state = Cache.MesiState.MODIFIED
		_write_sized_to_line(current_line, address, value, size_bytes, request_cycle)
		# Sync to L2 so if L1 is evicted, L2 has the new data
		l2.allocate_line(address, current_line.data, Cache.MesiState.MODIFIED, request_cycle, core_id)
		
		# Visual/Coherence Sync to RAM
		for i in range(size_bytes):
			ram.write_byte(address + i, (value >> (i * 8)) & 0xFF)
			
		if total_latency == 0:
			total_latency = l1d.hit_latency
	
	return total_latency

func _read_sized_from_line(line: Cache.CacheLine, address: int, size: int) -> int:
	var offset = address % 64
	var val: int = 0
	for i in range(size):
		var b = line.data[offset + i] & 0xFF
		val |= (b << (i * 8))
	return val

func _write_sized_to_line(line: Cache.CacheLine, address: int, value: int, size: int, cycle: int) -> void:
	var offset = address % 64
	for i in range(size):
		line.data[offset + i] = (value >> (i * 8)) & 0xFF
	line.last_used = cycle
	line.state = Cache.MesiState.MODIFIED

# Helper for hierarchical fill
func _allocate_downwards(core_id: int, upper_cache: Cache, lower_cache: Cache, address: int, cycle: int) -> void:
	var line = upper_cache.lookup(address)
	lower_cache.allocate_line(address, line.data, line.state, cycle, core_id)

func _broadcast_snoop(initiator_core_id: int, address: int, msg: int) -> Dictionary:
	var result = { "found_in_others": false, "modified_data": null, "penalty": 0 }
	
	var snoop_latency = 2
	var invalidate_latency = 5
	var cache_to_cache_latency = 10
	
	for core_id in core_caches.keys():
		if core_id == initiator_core_id:
			continue
			
		var caches = core_caches[core_id]
		var l1d = caches["L1D"] as Cache
		var l1i = caches["L1I"] as Cache
		var l2 = caches["L2"] as Cache
		
		# Check ALL private caches for this core
		var found_line = l1d.lookup(address)
		if not found_line: found_line = l2.lookup(address)
		if not found_line: found_line = l1i.lookup(address)
		
		if found_line:
			result["found_in_others"] = true
			if result["penalty"] == 0:
				result["penalty"] = snoop_latency
				
			if msg == BusMessage.READ:
				# If we are reading, and another core has it MODIFIED or EXCLUSIVE,
				# they MUST downgrade to SHARED.
				if found_line.state == Cache.MesiState.MODIFIED:
					result["modified_data"] = found_line.data.duplicate()
					result["penalty"] = cache_to_cache_latency
				
				# Downgrade states in ALL private caches for this core
				var l1_line = l1d.lookup(address)
				if l1_line: l1_line.state = Cache.MesiState.SHARED
				var l2_line = l2.lookup(address)
				if l2_line: l2_line.state = Cache.MesiState.SHARED
				var li_line = l1i.lookup(address)
				if li_line: li_line.state = Cache.MesiState.SHARED
				
			elif msg == BusMessage.READ_EXCLUSIVE or msg == BusMessage.UPGRADE:
				# Someone wants to write. We MUST invalidate.
				if found_line.state == Cache.MesiState.MODIFIED:
					result["modified_data"] = found_line.data.duplicate()
					result["penalty"] = cache_to_cache_latency
				elif result["penalty"] < invalidate_latency:
					result["penalty"] = invalidate_latency
				
				l1d.invalidate(address)
				l1i.invalidate(address)
				l2.invalidate(address)

	# Update L3 state if it exists
	if l3_cache:
		var l3_line = l3_cache.lookup(address)
		if l3_line:
			if msg == BusMessage.READ:
				# If others have it, L3 is also SHARED at best
				if result["found_in_others"]:
					l3_line.state = Cache.MesiState.SHARED
				if result["modified_data"] != null:
					l3_line.data = result["modified_data"].duplicate()
					l3_line.state = Cache.MesiState.SHARED
			elif msg == BusMessage.READ_EXCLUSIVE or msg == BusMessage.UPGRADE:
				# Exclusive access usually means L3 stays as a shared copy or gets invalidated
				l3_line.state = Cache.MesiState.SHARED
				
	return result

## Bus lock interface for LOCK prefix instructions.
## Real x86 LOCK asserts #LOCK on the bus, preventing other agents from
## accessing memory during the locked instruction's read-modify-write.

func request_lock(core_id: int, address: int) -> int:
	## Acquires the bus lock for a given core. Returns the latency penalty.
	if locked_by_core_id != -1 and locked_by_core_id != core_id:
		push_warning("Bus lock contention: Core %d waiting on Core %d" % [core_id, locked_by_core_id])
		return bus_lock_penalty * 2 # Double penalty for contention
	locked_by_core_id = core_id
	lock_address = address
	return bus_lock_penalty

func release_lock(core_id: int) -> void:
	## Releases the bus lock.
	if locked_by_core_id == core_id:
		locked_by_core_id = -1
		lock_address = -1

func is_locked() -> bool:
	return locked_by_core_id != -1

func locked_read_modify_write(core_id: int, address: int, size_bytes: int, cycle: int, operation: Callable) -> Dictionary:
	## Performs an atomic read-modify-write operation under bus lock.
	## `operation` is a Callable that takes (old_value: int) -> int and returns the new value.
	## Returns { "latency": int, "old_value": int, "new_value": int }
	var total_latency = request_lock(core_id, address)
	
	# Read
	var read_res = request_read_sized(core_id, address, size_bytes, cycle)
	total_latency += read_res["latency"]
	var old_value = read_res["data"]
	
	# Modify
	var new_value = operation.call(old_value)
	
	# Write
	var write_lat = request_write_sized(core_id, address, new_value, size_bytes, cycle)
	total_latency += write_lat
	
	if address == 0x2000 and cycle < 100:
		print("DEBUG RMW: Core ", core_id, " cycle ", cycle, " addr ", address, " old ", old_value, " new ", new_value)
	
	release_lock(core_id)
	
	return { "latency": total_latency, "old_value": old_value, "new_value": new_value }
