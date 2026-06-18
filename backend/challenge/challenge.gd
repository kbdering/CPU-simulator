class_name Challenge
extends Resource

## Represents a single assembly challenge

@export var title: String = "New Challenge"
@export_multiline var description: String = ""

@export_group("Starting State")
## Address -> Value dictionary mapped to memory on startup
@export var initial_memory: Dictionary = {}
## Register Name -> Value dictionary mapped on startup
@export var initial_registers: Dictionary = {}

@export_group("Validation Requirements")
## Address -> Value dictionary expected after completion
@export var target_memory: Dictionary = {}
## Register Name -> Value dictionary expected after completion
@export var target_registers: Dictionary = {}

@export_group("Restrictions")
@export var max_cycles: int = 1500
@export var max_instructions: int = 1000
## Array of instruction strings (e.g. `["MUL", "DIV"]`) not allowed
@export var restricted_instructions: Array[String] = []
## Allowed core count. 1 means only core 0 is used.
@export var restricted_cores: int = 1

@export_group("Progression")
## Filenames (e.g. `01_basic_math.tres`) of challenges required to unlock this one.
@export var required_challenges: Array[String] = []

@export_group("Hidden Tests")
## Series of hidden runtime tests evaluated after the main test completes
@export var hidden_tests: Array[ChallengeTest] = []
