class_name MainMemory
extends Node

## Represents physical RAM. For visualization, we won't allocate gigabytes
## but just a small dictionary or array modeling a sparse address space.
##
## Addresses are simulated 64-bit integers, though in GDScript they will just
## be standard `int` used as keys in a dictionary.
## We'll assume a block/cacheline size, e.g., 64 bytes.

@export var numa_nodes: int = 1
@export var latency_local: int = 100 # cycles
@export var latency_remote: int = 150 # cycles

var memory_data: Dictionary = {} # address: int -> data: Array[int] (64 bytes)
const CACHE_LINE_SIZE: int = 64

func _ready() -> void:
	pass

func get_block(address: int) -> Array:
	var aligned_address = address - (address % CACHE_LINE_SIZE)
	if not memory_data.has(aligned_address):
		# Initialize block with zeros on first read
		var new_block = []
		new_block.resize(CACHE_LINE_SIZE)
		new_block.fill(0)
		memory_data[aligned_address] = new_block
	return memory_data[aligned_address]

func write_block(address: int, data: Array) -> void:
	var aligned_address = address - (address % CACHE_LINE_SIZE)
	if data.size() != CACHE_LINE_SIZE:
		push_error("MainMemory: Writing invalid block size: ", data.size())
		return
	# Deep copy the array to prevent reference sharing issues
	memory_data[aligned_address] = data.duplicate()

func determine_latency(address: int, requesting_core_numa_node: int) -> int:
	# Simplistic NUMA mapping: e.g. lower addresses vs higher, or modulo
	# We'll just map address ranges to NUMA nodes if > 1 node
	if numa_nodes <= 1:
		return latency_local
		
	# Simple division: every 4KB page alternates nodes? Or block of addresses.
	# Let's say every 1MB chunk belongs to a sequential NUMA node.
	var chunk_size = 1024 * 1024
	var target_node = (address / chunk_size) % numa_nodes
	
	if target_node == requesting_core_numa_node:
		return latency_local
	else:
		return latency_remote

func write_byte(address: int, value: int) -> void:
	var block = get_block(address)
	var offset = address % CACHE_LINE_SIZE
	block[offset] = value & 0xFF
	# Write back to memory data dictionary
	memory_data[address - offset] = block

func read_byte(address: int) -> int:
	var block = get_block(address)
	var offset = address % CACHE_LINE_SIZE
	return block[offset]

func reset() -> void:
	memory_data.clear()
