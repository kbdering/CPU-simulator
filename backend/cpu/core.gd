class_name Core
extends Node

## Encapsulates an individual processing unit.

@export var core_id: int = 0
@export var memory_bus: MemoryBus

var registers: Registers
var decoder: Decoder
var branch_predictor: BranchPredictor
var pipeline: Pipeline
var ooo_pipeline: OOOPipeline
var use_ooo: bool = false # Default to Classic In-Order

func _ready() -> void:
	registers = Registers.new()
	add_child(registers)
	
	decoder = Decoder.new()
	add_child(decoder)
	
	branch_predictor = BranchPredictor.new()
	add_child(branch_predictor)
	
	pipeline = Pipeline.new()
	pipeline.core_id = core_id
	pipeline.registers = registers
	pipeline.decoder = decoder
	pipeline.memory_bus = memory_bus
	pipeline.branch_predictor = branch_predictor
	add_child(pipeline)
	
	ooo_pipeline = OOOPipeline.new()
	ooo_pipeline.core_id = core_id
	ooo_pipeline.registers = registers
	ooo_pipeline.decoder = decoder
	ooo_pipeline.memory_bus = memory_bus
	ooo_pipeline.branch_predictor = branch_predictor
	add_child(ooo_pipeline)

func get_active_pipeline() -> Node:
	return ooo_pipeline if use_ooo else pipeline

func tick(current_cycle: int) -> void:
	if use_ooo:
		ooo_pipeline.tick(current_cycle)
	else:
		pipeline.tick(current_cycle)

func reset() -> void:
	registers.reset()
	branch_predictor.reset()
	
	# Reset classic pipeline
	pipeline.reset()
	
	# Reset OoO pipeline
	ooo_pipeline.reset()
