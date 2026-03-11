extends Control

@export var core: Core

@onready var pipeline_wrapper = $TopBox/PipelineWrapper
@onready var pipeline_view = $TopBox/PipelineWrapper/PipelineView
@onready var registers_view = $TopBox/RegistersWrapper/RegistersView
@onready var branch_predictor_view = $BranchPredictorWrapper/BranchPredictorView
@onready var call_stack_view = $CallStackWrapper/CallStackView

var ooo_pipeline_view

func _ready() -> void:
	# Instantiate OOO Pipeline View
	var ooo_scene = preload("res://ui/components/OOOPipelineView.tscn")
	ooo_pipeline_view = ooo_scene.instantiate()
	pipeline_wrapper.add_child(ooo_pipeline_view)
	
	if core:
		pipeline_view.pipeline = core.pipeline
		registers_view.registers = core.registers
		branch_predictor_view.branch_predictor = core.branch_predictor
		
		call_stack_view.pipeline = core.pipeline
		call_stack_view.registers = core.registers
		call_stack_view.memory_bus = core.memory_bus
		
		# Connect OoO Pipeline UI
		core.ooo_pipeline.pipeline_updated.connect(ooo_pipeline_view.update_view)
		
		_update_architecture_visibility()

func _update_architecture_visibility() -> void:
	if core and core.use_ooo:
		pipeline_view.hide()
		ooo_pipeline_view.show()
	else:
		ooo_pipeline_view.hide()
		pipeline_view.show()


func _process(_delta: float) -> void:
	if not core: return
	
	var pl = core.get_active_pipeline()
	if not pl: return
	
	var total = pl.total_cycles
	var stalled = pl.stalled_cycles
	var retired = pl.instructions_retired
	
	var ipc: float = 0.0
	var util: float = 0.0
	
	if total > 0:
		ipc = float(retired) / float(total)
		var active = total - stalled
		util = (float(active) / float(total)) * 100.0
		
	var metrics_text = "CPU %d Metrics  |  IPC: %.2f  |  Utilization: %.1f%%  |  Retired: %d  |  Cycles: %d  |  Stalled: %d" % [
		core.core_id, ipc, util, retired, total, stalled
	]
	
	var label = get_node_or_null("HeaderBox/MetricsLabel")
	if label:
		label.text = metrics_text
