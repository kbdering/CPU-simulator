class_name ReservationStations
extends Node

## Reservation Stations (RS) for Out-of-Order Execution
## Holds instructions waiting for operands to become available on the CDB.

enum RSType { ALU, STORE, LOAD, BRANCH }

var stations: Dictionary = {}
var capacity_per_type: Dictionary = {
	RSType.ALU: 4,
	RSType.STORE: 2,
	RSType.LOAD: 2,
	RSType.BRANCH: 2
}

func _ready() -> void:
	reset()

func reset() -> void:
	stations.clear()
	for type in capacity_per_type.keys():
		var arr = []
		for i in range(capacity_per_type[type]):
			arr.append({
				"busy": false,
				"name": "%s%d" % [_get_type_name(type), i],
				"type": type,
				"op": "",
				"uop": null,
				"Vj": 0,    # Value of operand 1
				"Vk": 0,    # Value of operand 2
				"Vl": 0,    # Value of operand 3 (Complex stores/loads)
				"Qj": -1,   # ROB index producing operand 1 (-1 if ready)
				"Qk": -1,   # ROB index producing operand 2 (-1 if ready)
				"Ql": -1,   # ROB index producing operand 3 (-1 if ready)
				"Qj_sec": false, # Waiting for secondary result of Qj
				"Qk_sec": false, # Waiting for secondary result of Qk
				"Ql_sec": false, # Waiting for secondary result of Ql
				"Vj_version": -1, # Expected version of Qj
				"Vk_version": -1, # Expected version of Qk
				"Vl_version": -1, # Expected version of Ql
				"Dest": -1, # ROB index to write result to
				"A": 0,     # Memory Address (for loads/stores)
				"rip": 0
			})
		stations[type] = arr

func _get_type_name(type: RSType) -> String:
	match type:
		RSType.ALU: return "ALU"
		RSType.STORE: return "STR"
		RSType.LOAD: return "LD"
		RSType.BRANCH: return "BR"
	return "UNK"

func get_free_station(type: RSType) -> Dictionary:
	for rs in stations[type]:
		if not rs["busy"]:
			return rs
	return {}

func issue(type: RSType, op: String, uop, vj: int, vk: int, vl: int, qj: int, qk: int, ql: int, dest_rob: int, a: int, rip: int, 
	qj_sec: bool = false, qk_sec: bool = false, ql_sec: bool = false,
	qj_ver: int = -1, qk_ver: int = -1, ql_ver: int = -1) -> bool:
	var rs = get_free_station(type)
	if rs.is_empty():
		return false # Stalls issue stage if RS is full
		
	rs["busy"] = true
	rs["op"] = op
	rs["uop"] = uop
	rs["Vj"] = vj
	rs["Vk"] = vk
	rs["Vl"] = vl
	rs["Qj"] = qj
	rs["Qk"] = qk
	rs["Ql"] = ql
	rs["Qj_sec"] = qj_sec
	rs["Qk_sec"] = qk_sec
	rs["Ql_sec"] = ql_sec
	rs["Vj_version"] = qj_ver
	rs["Vk_version"] = qk_ver
	rs["Vl_version"] = ql_ver
	rs["Dest"] = dest_rob
	rs["A"] = a
	rs["rip"] = rip
	return true

func broadcast_cdb(rob_idx: int, value: int, version: int, is_secondary: bool = false) -> void:
	# Snooping the Common Data Bus
	for type in stations.keys():
		for rs in stations[type]:
			if rs["busy"]:
				if rs["Qj"] == rob_idx and rs["Qj_sec"] == is_secondary:
					if rs["Vj_version"] == -1 or rs["Vj_version"] == version:
						rs["Vj"] = value
						rs["Qj"] = -1 # Mark as ready
					else:
						# VERSION MISMATCH
						print("!!! CDB VERSION MISMATCH: Station %s waiting for Qj ROB%d v%d, but broadcast was v%d" % [rs["name"], rob_idx, rs["Vj_version"], version])
						
				if rs["Qk"] == rob_idx and rs["Qk_sec"] == is_secondary:
					if rs["Vk_version"] == -1 or rs["Vk_version"] == version:
						rs["Vk"] = value
						rs["Qk"] = -1 # Mark as ready
					else:
						# VERSION MISMATCH
						print("!!! CDB VERSION MISMATCH: Station %s waiting for Qk ROB%d v%d, but broadcast was v%d" % [rs["name"], rob_idx, rs["Vk_version"], version])
						
				if rs["Ql"] == rob_idx and rs["Ql_sec"] == is_secondary:
					if rs["Vl_version"] == -1 or rs["Vl_version"] == version:
						rs["Vl"] = value
						rs["Ql"] = -1 # Mark as ready
					else:
						# VERSION MISMATCH
						print("!!! CDB VERSION MISMATCH: Station %s waiting for Ql ROB%d v%d, but broadcast was v%d" % [rs["name"], rob_idx, rs["Vl_version"], version])
					
func get_ready_instructions() -> Array:
	var ready = []
	for type in stations.keys():
		for rs in stations[type]:
			if rs["busy"] and rs["Qj"] == -1 and rs["Qk"] == -1 and rs["Ql"] == -1:
				ready.append(rs)
	return ready
	
func get_station_by_rob(rob_idx: int) -> Dictionary:
	for type in stations.keys():
		for rs in stations[type]:
			if rs["busy"] and rs["Dest"] == rob_idx:
				return rs
	return {}

func free_station(name: String) -> void:
	for type in stations.keys():
		for rs in stations[type]:
			if rs["name"] == name:
				rs["busy"] = false
				rs["op"] = ""
				break
				
func get_state() -> Array:
	var state = []
	for type in stations.keys():
		for rs in stations[type]:
			if rs["busy"]:
				var qj_str = str(rs["Qj"]) + ("s" if rs["Qj_sec"] else "") if rs["Qj"] != -1 else "Val:" + str(rs["Vj"])
				var qk_str = str(rs["Qk"]) + ("s" if rs["Qk_sec"] else "") if rs["Qk"] != -1 else "Val:" + str(rs["Vk"])
				state.append("%s | %s | DestROB:%d | Op1:%s | Op2:%s" % [rs["name"], rs["op"], rs["Dest"], qj_str, qk_str])
	return state
