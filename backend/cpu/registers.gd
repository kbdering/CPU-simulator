class_name Registers
extends Node

## General Purpose Registers (64-bit)
var rax: int = 0
var rbx: int = 0
var rcx: int = 0
var rdx: int = 0
var rsi: int = 0
var rdi: int = 0
var rbp: int = 0
var rsp: int = 0

var r8: int = 0
var r9: int = 0
var r10: int = 0
var r11: int = 0
var r12: int = 0
var r13: int = 0
var r14: int = 0
var r15: int = 0

## Instruction Pointer
var rip: int = 0

## EFLAGS (simplified)
var zf: bool = false # Zero flag
var sf: bool = false # Sign flag
var of: bool = false # Overflow flag
var cf: bool = false # Carry flag

func write_register(reg_name: String, value: int) -> void:
	var name = reg_name.to_lower()
	match name:
		"rax": rax = value
		"eax": rax = value & 0xFFFFFFFF # x86-64: 32-bit writes zero-extend
		"ax": rax = (rax & ~0xFFFF) | (value & 0xFFFF)
		"al": rax = (rax & ~0xFF) | (value & 0xFF)
		"ah": rax = (rax & ~0xFF00) | ((value & 0xFF) << 8)
		
		"rbx": 
			rbx = value
			if rbx < 0:
				# Log but don't stop, let the pipeline trace handle the dump
				pass 
		"ebx": rbx = value & 0xFFFFFFFF
		"bx": rbx = (rbx & ~0xFFFF) | (value & 0xFFFF)
		"bl": rbx = (rbx & ~0xFF) | (value & 0xFF)
		"bh": rbx = (rbx & ~0xFF00) | ((value & 0xFF) << 8)
		
		"rcx": rcx = value
		"ecx": rcx = value & 0xFFFFFFFF
		"cx": rcx = (rcx & ~0xFFFF) | (value & 0xFFFF)
		"cl": rcx = (rcx & ~0xFF) | (value & 0xFF)
		"ch": rcx = (rcx & ~0xFF00) | ((value & 0xFF) << 8)
		
		"rdx": rdx = value
		"edx": rdx = value & 0xFFFFFFFF
		"dx": rdx = (rdx & ~0xFFFF) | (value & 0xFFFF)
		"dl": rdx = (rdx & ~0xFF) | (value & 0xFF)
		"dh": rdx = (rdx & ~0xFF00) | ((value & 0xFF) << 8)
		
		"rsi": rsi = value
		"esi": rsi = value & 0xFFFFFFFF
		"si": rsi = (rsi & ~0xFFFF) | (value & 0xFFFF)
		"sil": rsi = (rsi & ~0xFF) | (value & 0xFF)
		
		"rdi": rdi = value
		"edi": rdi = value & 0xFFFFFFFF
		"di": rdi = (rdi & ~0xFFFF) | (value & 0xFFFF)
		"dil": rdi = (rdi & ~0xFF) | (value & 0xFF)
		
		"rbp": rbp = value
		"ebp": rbp = value & 0xFFFFFFFF
		"bp": rbp = (rbp & ~0xFFFF) | (value & 0xFFFF)
		"bpl": rbp = (rbp & ~0xFF) | (value & 0xFF)
		
		"rsp": rsp = value
		"esp": rsp = value & 0xFFFFFFFF
		"sp": rsp = (rsp & ~0xFFFF) | (value & 0xFFFF)
		"spl": rsp = (rsp & ~0xFF) | (value & 0xFF)
		
		"r8": r8 = value
		"r8d": r8 = value & 0xFFFFFFFF
		"r8w": r8 = (r8 & ~0xFFFF) | (value & 0xFFFF)
		"r8b": r8 = (r8 & ~0xFF) | (value & 0xFF)
		
		"r9": r9 = value
		"r9d": r9 = value & 0xFFFFFFFF
		"r9w": r9 = (r9 & ~0xFFFF) | (value & 0xFFFF)
		"r9b": r9 = (r9 & ~0xFF) | (value & 0xFF)
		
		"r10": r10 = value
		"r10d": r10 = value & 0xFFFFFFFF
		"r10w": r10 = (r10 & ~0xFFFF) | (value & 0xFFFF)
		"r10b": r10 = (r10 & ~0xFF) | (value & 0xFF)
		
		"r11": r11 = value
		"r11d": r11 = value & 0xFFFFFFFF
		"r11w": r11 = (r11 & ~0xFFFF) | (value & 0xFFFF)
		"r11b": r11 = (r11 & ~0xFF) | (value & 0xFF)
		
		"r12": r12 = value
		"r12d": r12 = value & 0xFFFFFFFF
		"r12w": r12 = (r12 & ~0xFFFF) | (value & 0xFFFF)
		"r12b": r12 = (r12 & ~0xFF) | (value & 0xFF)
		
		"r13": r13 = value
		"r13d": r13 = value & 0xFFFFFFFF
		"r13w": r13 = (r13 & ~0xFFFF) | (value & 0xFFFF)
		"r13b": r13 = (r13 & ~0xFF) | (value & 0xFF)
		
		"r14": r14 = value
		"r14d": r14 = value & 0xFFFFFFFF
		"r14w": r14 = (r14 & ~0xFFFF) | (value & 0xFFFF)
		"r14b": r14 = (r14 & ~0xFF) | (value & 0xFF)
		
		"r15": r15 = value
		"r15d": r15 = value & 0xFFFFFFFF
		"r15w": r15 = (r15 & ~0xFFFF) | (value & 0xFFFF)
		"r15b": r15 = (r15 & ~0xFF) | (value & 0xFF)
		
		"rip": rip = value
		"flags":
			zf = (value & 1) != 0
			sf = (value & 2) != 0
			of = (value & 4) != 0
			cf = (value & 8) != 0
		"zf": zf = bool(value)
		"sf": sf = bool(value)
		"of": of = bool(value)
		"cf": cf = bool(value)

func read_register(reg_name: String) -> int:
	match reg_name.to_lower():
		"rax": return rax
		"eax": return rax & 0xFFFFFFFF
		"ax": return rax & 0xFFFF
		"al": return rax & 0xFF
		"ah": return (rax >> 8) & 0xFF
		
		"rbx": return rbx
		"ebx": return rbx & 0xFFFFFFFF
		"bx": return rbx & 0xFFFF
		"bl": return rbx & 0xFF
		"bh": return (rbx >> 8) & 0xFF
		
		"rcx": return rcx
		"ecx": return rcx & 0xFFFFFFFF
		"cx": return rcx & 0xFFFF
		"cl": return rcx & 0xFF
		"ch": return (rcx >> 8) & 0xFF
		
		"rdx": return rdx
		"edx": return rdx & 0xFFFFFFFF
		"dx": return rdx & 0xFFFF
		"dl": return rdx & 0xFF
		"dh": return (rdx >> 8) & 0xFF
		
		"rsi": return rsi
		"esi": return rsi & 0xFFFFFFFF
		"si": return rsi & 0xFFFF
		"sil": return rsi & 0xFF
		
		"rdi": return rdi
		"edi": return rdi & 0xFFFFFFFF
		"di": return rdi & 0xFFFF
		"dil": return rdi & 0xFF
		
		"rbp": return rbp
		"ebp": return rbp & 0xFFFFFFFF
		"bp": return rbp & 0xFFFF
		"bpl": return rbp & 0xFF
		
		"rsp": return rsp
		"esp": return rsp & 0xFFFFFFFF
		"sp": return rsp & 0xFFFF
		"spl": return rsp & 0xFF
		
		"r8": return r8
		"r8d": return r8 & 0xFFFFFFFF
		"r8w": return r8 & 0xFFFF
		"r8b": return r8 & 0xFF
		
		"r9": return r9
		"r9d": return r9 & 0xFFFFFFFF
		"r9w": return r9 & 0xFFFF
		"r9b": return r9 & 0xFF
		
		"r10": return r10
		"r10d": return r10 & 0xFFFFFFFF
		"r10w": return r10 & 0xFFFF
		"r10b": return r10 & 0xFF
		
		"r11": return r11
		"r11d": return r11 & 0xFFFFFFFF
		"r11w": return r11 & 0xFFFF
		"r11b": return r11 & 0xFF
		
		"r12": return r12
		"r12d": return r12 & 0xFFFFFFFF
		"r12w": return r12 & 0xFFFF
		"r12b": return r12 & 0xFF
		
		"r13": return r13
		"r13d": return r13 & 0xFFFFFFFF
		"r13w": return r13 & 0xFFFF
		"r13b": return r13 & 0xFF
		
		"r14": return r14
		"r14d": return r14 & 0xFFFFFFFF
		"r14w": return r14 & 0xFFFF
		"r14b": return r14 & 0xFF
		
		"r15": return r15
		"r15d": return r15 & 0xFFFFFFFF
		"r15w": return r15 & 0xFFFF
		"r15b": return r15 & 0xFF
		
		"rip": return rip
		"flags":
			var packed = 0
			if zf: packed |= 1
			if sf: packed |= 2
			if of: packed |= 4
			if cf: packed |= 8
			return packed
		"zf": return 1 if zf else 0
		"sf": return 1 if sf else 0
		"of": return 1 if of else 0
		"cf": return 1 if cf else 0
		_: 
			push_error("Invalid register read: ", reg_name)
			return 0

func update_flags(op_name: String, result: int, dest_val: int, src_val: int) -> void:
	var f = get_flags_update(op_name, result, dest_val, src_val)
	zf = f["zf"]
	sf = f["sf"]
	of = f["of"]
	cf = f["cf"]

func get_flags_update(op_name: String, result: int, dest_val: int, src_val: int) -> Dictionary:
	var f = {
		"zf": (result == 0),
		"sf": (result < 0),
		"of": false,
		"cf": false
	}
	
	match op_name.to_upper():
		"ADD":
			f["cf"] = _is_unsigned_less(result, dest_val)
			var s1 = (dest_val < 0)
			var s2 = (src_val < 0)
			var sr = (result < 0)
			f["of"] = (s1 == s2) and (sr != s1)
		"SUB", "CMP":
			f["cf"] = _is_unsigned_less(dest_val, src_val)
			var s_dest = (dest_val < 0)
			var s_src = (src_val < 0)
			var sr = (result < 0)
			f["of"] = (s_dest != s_src) and (sr != s_dest)
		"INC":
			var s_orig = (dest_val < 0)
			var s_res = (result < 0)
			f["of"] = (not s_orig and s_res)
		"DEC":
			var s_orig = (dest_val < 0)
			var s_res = (result < 0)
			f["of"] = (s_orig and not s_res)
		"AND", "OR", "XOR", "TEST":
			f["cf"] = false
			f["of"] = false
		"SHL", "SAL", "SHR", "SAR":
			# CF usually holds the last bit shifted out.
			# OF is set for 1-bit shifts if sign changed.
			# Simplified for now.
			f["cf"] = false
			f["of"] = false
		_:
			# Default: set ZF and SF based on result, clear others
			pass
			
	return f

func _is_unsigned_less(a: int, b: int) -> bool:
	# For 64-bit signed ints, we can compare directly if signs are same.
	# If signs are different, the negative one is actually a VERY LARGE positive unsigned value.
	if (a < 0) == (b < 0):
		return a < b
	# Signs differ. a < 0 means a is >= 0x800... (large), so a < b is false if b > 0.
	# If a >= 0 and b < 0, then a is smaller than the large b.
	return a >= 0 and b < 0

func reset() -> void:
	rax = 0; rbx = 0; rcx = 0; rdx = 0
	rsi = 0; rdi = 0; rbp = 0; rsp = 0
	r8 = 0; r9 = 0; r10 = 0; r11 = 0
	r12 = 0; r13 = 0; r14 = 0; r15 = 0
	rip = 0
	zf = false; sf = false; of = false; cf = false

# Formatting helpers
func get_hex(reg_name: String) -> String:
	return "0x%016X" % read_register(reg_name)

# Helper function to convert integer into binary string format since String.num_int64 doesn't support binary base easily in GDScript 4?
# Wait, let me check if GDScript 4 has a built-in integer to binary string. it does not natively format with zero padding easily.
func get_bin(reg_name: String) -> String:
	var val = read_register(reg_name)
	var bin_str = ""
	for i in range(63, -1, -1):
		bin_str += "1" if (val & (1 << i)) != 0 else "0"
	return "0b" + bin_str

# Returns the 64-bit parent name for any sub-register
static func get_canonical_name(reg_name: String) -> String:
	var n = reg_name.to_lower()
	if n in ["rax", "eax", "ax", "al", "ah"]: return "rax"
	if n in ["rbx", "ebx", "bx", "bl", "bh"]: return "rbx"
	if n in ["rcx", "ecx", "cx", "cl", "ch"]: return "rcx"
	if n in ["rdx", "edx", "dx", "dl", "dh"]: return "rdx"
	if n in ["rsi", "esi", "si", "sil"]: return "rsi"
	if n in ["rdi", "edi", "di", "dil"]: return "rdi"
	if n in ["rbp", "ebp", "bp", "bpl"]: return "rbp"
	if n in ["rsp", "esp", "sp", "spl"]: return "rsp"
	if n in ["r8", "r8d", "r8w", "r8b"]: return "r8"
	if n in ["r9", "r9d", "r9w", "r9b"]: return "r9"
	if n in ["r10", "r10d", "r10w", "r10b"]: return "r10"
	if n in ["r11", "r11d", "r11w", "r11b"]: return "r11"
	if n in ["r12", "r12d", "r12w", "r12b"]: return "r12"
	if n in ["r13", "r13d", "r13w", "r13b"]: return "r13"
	if n in ["r14", "r14d", "r14w", "r14b"]: return "r14"
	if n in ["r15", "r15d", "r15w", "r15b"]: return "r15"
	return n
