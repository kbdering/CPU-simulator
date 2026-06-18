class_name ChallengeTest
extends Resource

## A specific validation test case for a Challenge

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
