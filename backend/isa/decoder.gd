class_name Decoder
extends Node

## Parses pseudo-assembly into Micro-Operations (uOps) for the Pipeline.

enum Opcode {
	NOP = 0,
	MOV = 1,
	ADD = 2,
	SUB = 3,
	CMP = 4,
	JMP = 5,
	JE = 6, # Jump if Equal (ZF=1)
	JNE = 7, # Jump if Not Equal (ZF=0)
	PUSH = 8,
	POP = 9,
	CALL = 10,
	RET = 11,
	MUL = 12,
	DIV = 13,
	AND = 14,
	OR = 15,
	XOR = 16,
	SHL = 17,
	SAR = 18,
	LEA = 19,
	INC = 20,
	DEC = 21,
	NEG = 22,
	NOT = 23,
	TEST = 24,
	XCHG = 25,
	JG = 26,  # Jump if Greater
	JL = 27,  # Jump if Less
	JGE = 28, # Jump if Greater or Equal
	JLE = 29, # Jump if Less or Equal
	JA = 30,  # Jump if Above (Unsigned >)
	JB = 31,  # Jump if Below (Unsigned <)
	JAE = 32, # Jump if Above or Equal
	JBE = 33, # Jump if Below or Equal
	SHR = 34,
	SAL = 35,
	IMUL = 36,
	IDIV = 37,
	CMOVE = 38,
	CMOVNE = 39,
	CMOVG = 40,
	CMOVL = 41,
	MOVZX = 42,
	MOVSX = 43,
	BT = 44,
	BTS = 45,
	BTR = 46,
	CMPXCHG = 47,
	HALT = 99
}

static func get_execution_latency(opcode: int) -> int:
	match opcode:
		Opcode.IDIV, Opcode.DIV:
			return 12
		Opcode.IMUL, Opcode.MUL:
			return 3
		Opcode.CALL, Opcode.RET:
			return 2
		Opcode.PUSH, Opcode.POP:
			return 2
		Opcode.XCHG, Opcode.CMPXCHG:
			return 3
		Opcode.JMP, Opcode.JE, Opcode.JNE, Opcode.JG, Opcode.JL, Opcode.JGE, Opcode.JLE, Opcode.JA, Opcode.JB, Opcode.JAE, Opcode.JBE:
			return 1
		_:
			return 1

enum OperandType {
	NONE,
	REGISTER,
	IMMEDIATE,
	MEMORY_ADDRESS,
	MEMORY_REGISTER_INDIRECT # e.g. [rax]
}

class MicroOperand:
	var type: int = OperandType.NONE
	var value: String = "" # Register name or string representation of immediate/address
	var int_val: int = 0   # Parsed integer value if immediate or address
	var reg_offset: int = 0 # Displacement
	var index_reg: String = "" # Optional index register
	var scale: int = 1      # Scale for index register (1, 2, 4, 8)
	
	func _init(t, v=""):
		type = t
		value = v
		if t in [OperandType.IMMEDIATE, OperandType.MEMORY_ADDRESS]:
			int_val = value.to_int()

class MicroOperation:
	var opcode: int = Opcode.NOP
	var src_op1: MicroOperand = null
	var src_op2: MicroOperand = null
	var dest_op: MicroOperand = null
	var data_size: int = 8 # Default to 64-bit (8 bytes)
	var original_text: String = ""
	var error_message: String = ""
	var is_locked: bool = false # LOCK prefix: atomic read-modify-write
	
	func _init(text: String):
		original_text = text

func decode(instruction_text: String) -> MicroOperation:
	instruction_text = instruction_text.strip_edges().to_upper()
	var uop = MicroOperation.new(instruction_text)
	
	if instruction_text == "" or instruction_text.begins_with(";"):
		return uop
		
	# Handle LOCK prefix
	if instruction_text.begins_with("LOCK "):
		uop.is_locked = true
		instruction_text = instruction_text.substr(5).strip_edges()
	
	var parts = instruction_text.split(" ", false, 1)
	if parts.size() == 0:
		return uop
		
	var mnemonic = parts[0]
	var args_str = ""
	if parts.size() > 1:
		args_str = parts[1]
	
	# Detect and remove size directives: QWORD, DWORD, WORD, BYTE (Order matters!)
	var upper_args = args_str.to_upper()
	if "QWORD" in upper_args:
		uop.data_size = 8
		args_str = args_str.replace("QWORD", "")
	elif "DWORD" in upper_args:
		uop.data_size = 4
		args_str = args_str.replace("DWORD", "")
	elif "WORD" in upper_args:
		uop.data_size = 2
		args_str = args_str.replace("WORD", "")
	elif "BYTE" in upper_args:
		uop.data_size = 1
		args_str = args_str.replace("BYTE", "")
	
	# Strip "PTR" keyword commonly used in Intel syntax
	args_str = args_str.replace("PTR", "")
		
	var args = args_str.split(",")
	for i in range(args.size()):
		args[i] = args[i].strip_edges()
		
	# Infer size from register names if not explicitly set
	if uop.data_size == 8: # Only infer if not already overridden by directive
		for arg in args:
			var size = _get_register_size(arg)
			if size != 0:
				uop.data_size = size
				break
				
	var needed_args = 0
	if mnemonic in ["MOV", "MOVZX", "MOVSX", "ADD", "SUB", "CMP", "MUL", "IMUL", "DIV", "IDIV", "AND", "OR", "XOR", "SHL", "SHR", "SAR", "SAL", "LEA", "TEST", "XCHG", "CMOVE", "CMOVNE", "CMOVG", "CMOVL", "CMOVZ", "CMOVNZ", "CMOVNLE", "CMOVNGE", "BT", "BTS", "BTR", "CMPXCHG"]:
		needed_args = 2
	elif mnemonic in ["INC", "DEC", "NEG", "NOT", "PUSH", "POP", "CALL", "JMP", "JE", "JZ", "JNE", "JNZ", "JG", "JNLE", "JL", "JNGE", "JGE", "JNL", "JLE", "JNG", "JA", "JNBE", "JB", "JNAE", "JAE", "JNB", "JBE", "JNA"]:
		needed_args = 1
	elif mnemonic in ["RET", "HALT", "NOP"]:
		needed_args = 0
	else:
		uop.error_message = "Unknown instruction: " + mnemonic
		return uop
		
	var actual_args = 0 if args_str == "" else args.size()
	if actual_args < needed_args:
		uop.error_message = mnemonic + " requires " + str(needed_args) + " operands."
		return uop
	
	match mnemonic:
		"MOV":
			uop.opcode = Opcode.MOV
			uop.src_op1 = _parse_operand(args[1])
			uop.dest_op = _parse_operand(args[0])
		"MOVZX":
			uop.opcode = Opcode.MOVZX
			uop.src_op1 = _parse_operand(args[1])
			uop.dest_op = _parse_operand(args[0])
		"MOVSX":
			uop.opcode = Opcode.MOVSX
			uop.src_op1 = _parse_operand(args[1])
			uop.dest_op = _parse_operand(args[0])
		"ADD":
			uop.opcode = Opcode.ADD
			uop.src_op1 = _parse_operand(args[0])
			uop.src_op2 = _parse_operand(args[1])
			uop.dest_op = _parse_operand(args[0])
		"SUB":
			uop.opcode = Opcode.SUB
			uop.src_op1 = _parse_operand(args[0])
			uop.src_op2 = _parse_operand(args[1])
			uop.dest_op = _parse_operand(args[0])
		"CMP":
			uop.opcode = Opcode.CMP
			uop.src_op1 = _parse_operand(args[0])
			uop.src_op2 = _parse_operand(args[1])
		"MUL":
			uop.opcode = Opcode.MUL
			uop.src_op1 = _parse_operand(args[0])
			uop.src_op2 = _parse_operand(args[1])
			uop.dest_op = _parse_operand(args[0])
		"IMUL":
			uop.opcode = Opcode.IMUL
			uop.src_op1 = _parse_operand(args[0])
			uop.src_op2 = _parse_operand(args[1])
			uop.dest_op = _parse_operand(args[0])
		"DIV":
			uop.opcode = Opcode.DIV
			uop.src_op1 = _parse_operand(args[0])
			uop.src_op2 = _parse_operand(args[1])
			uop.dest_op = _parse_operand(args[0])
		"IDIV":
			uop.opcode = Opcode.IDIV
			uop.src_op1 = _parse_operand(args[0])
			uop.src_op2 = _parse_operand(args[1])
			uop.dest_op = _parse_operand(args[0])
		"AND":
			uop.opcode = Opcode.AND
			uop.src_op1 = _parse_operand(args[0])
			uop.src_op2 = _parse_operand(args[1])
			uop.dest_op = _parse_operand(args[0])
		"OR":
			uop.opcode = Opcode.OR
			uop.src_op1 = _parse_operand(args[0])
			uop.src_op2 = _parse_operand(args[1])
			uop.dest_op = _parse_operand(args[0])
		"XOR":
			uop.opcode = Opcode.XOR
			uop.src_op1 = _parse_operand(args[0])
			uop.src_op2 = _parse_operand(args[1])
			uop.dest_op = _parse_operand(args[0])
		"SHL":
			uop.opcode = Opcode.SHL
			uop.src_op1 = _parse_operand(args[0])
			uop.src_op2 = _parse_operand(args[1])
			uop.dest_op = _parse_operand(args[0])
		"SHR":
			uop.opcode = Opcode.SHR
			uop.src_op1 = _parse_operand(args[0])
			uop.src_op2 = _parse_operand(args[1])
			uop.dest_op = _parse_operand(args[0])
		"SAR":
			uop.opcode = Opcode.SAR
			uop.src_op1 = _parse_operand(args[1])
			uop.src_op2 = _parse_operand(args[0])
			uop.dest_op = _parse_operand(args[0])
		"SAL":
			uop.opcode = Opcode.SAL
			uop.src_op1 = _parse_operand(args[1])
			uop.src_op2 = _parse_operand(args[0])
			uop.dest_op = _parse_operand(args[0])
		"LEA":
			uop.opcode = Opcode.LEA
			uop.src_op1 = _parse_operand(args[1])
			uop.dest_op = _parse_operand(args[0])
		"JMP":
			uop.opcode = Opcode.JMP
			uop.src_op1 = _parse_operand(args[0])
		"JE", "JZ":
			uop.opcode = Opcode.JE
			uop.src_op1 = _parse_operand(args[0])
		"JNE", "JNZ":
			uop.opcode = Opcode.JNE
			uop.src_op1 = _parse_operand(args[0])
		"JG", "JNLE":
			uop.opcode = Opcode.JG
			uop.src_op1 = _parse_operand(args[0])
		"JL", "JNGE":
			uop.opcode = Opcode.JL
			uop.src_op1 = _parse_operand(args[0])
		"JGE", "JNL":
			uop.opcode = Opcode.JGE
			uop.src_op1 = _parse_operand(args[0])
		"JLE", "JNG":
			uop.opcode = Opcode.JLE
			uop.src_op1 = _parse_operand(args[0])
		"JA", "JNBE":
			uop.opcode = Opcode.JA
			uop.src_op1 = _parse_operand(args[0])
		"JB", "JNAE":
			uop.opcode = Opcode.JB
			uop.src_op1 = _parse_operand(args[0])
		"JAE", "JNB":
			uop.opcode = Opcode.JAE
			uop.src_op1 = _parse_operand(args[0])
		"JBE", "JNA":
			uop.opcode = Opcode.JBE
			uop.src_op1 = _parse_operand(args[0])
		"CMOVE", "CMOVZ":
			uop.opcode = Opcode.CMOVE
			uop.src_op1 = _parse_operand(args[1])
			uop.src_op2 = _parse_operand(args[0])
			uop.dest_op = _parse_operand(args[0])
		"CMOVNE", "CMOVNZ":
			uop.opcode = Opcode.CMOVNE
			uop.src_op1 = _parse_operand(args[1])
			uop.src_op2 = _parse_operand(args[0])
			uop.dest_op = _parse_operand(args[0])
		"CMOVG", "CMOVNLE":
			uop.opcode = Opcode.CMOVG
			uop.src_op1 = _parse_operand(args[1])
			uop.src_op2 = _parse_operand(args[0])
			uop.dest_op = _parse_operand(args[0])
		"CMOVL", "CMOVNGE":
			uop.opcode = Opcode.CMOVL
			uop.src_op1 = _parse_operand(args[1])
			uop.src_op2 = _parse_operand(args[0])
			uop.dest_op = _parse_operand(args[0])
		"BT":
			uop.opcode = Opcode.BT
			uop.src_op1 = _parse_operand(args[0])
			uop.src_op2 = _parse_operand(args[1])
		"BTS":
			uop.opcode = Opcode.BTS
			uop.src_op1 = _parse_operand(args[0])
			uop.src_op2 = _parse_operand(args[1])
			uop.dest_op = _parse_operand(args[0])
		"BTR":
			uop.opcode = Opcode.BTR
			uop.src_op1 = _parse_operand(args[0])
			uop.src_op2 = _parse_operand(args[1])
			uop.dest_op = _parse_operand(args[0])
		"INC":
			uop.opcode = Opcode.INC
			uop.src_op1 = _parse_operand(args[0])
			uop.dest_op = _parse_operand(args[0])
		"DEC":
			uop.opcode = Opcode.DEC
			uop.src_op1 = _parse_operand(args[0])
			uop.dest_op = _parse_operand(args[0])
		"NEG":
			uop.opcode = Opcode.NEG
			uop.src_op1 = _parse_operand(args[0])
			uop.dest_op = _parse_operand(args[0])
		"NOT":
			uop.opcode = Opcode.NOT
			uop.src_op1 = _parse_operand(args[0])
			uop.dest_op = _parse_operand(args[0])
		"TEST":
			uop.opcode = Opcode.TEST
			uop.src_op1 = _parse_operand(args[0])
			uop.src_op2 = _parse_operand(args[1])
		"XCHG":
			uop.opcode = Opcode.XCHG
			uop.src_op1 = _parse_operand(args[0])
			uop.src_op2 = _parse_operand(args[1])
			uop.dest_op = _parse_operand(args[0])
			# XCHG with a memory operand always implies LOCK (x86 behavior)
			if uop.src_op1.type in [OperandType.MEMORY_ADDRESS, OperandType.MEMORY_REGISTER_INDIRECT] or \
			   uop.src_op2.type in [OperandType.MEMORY_ADDRESS, OperandType.MEMORY_REGISTER_INDIRECT]:
				uop.is_locked = true
		"CMPXCHG":
			uop.opcode = Opcode.CMPXCHG
			uop.src_op1 = _parse_operand(args[0]) # dest/memory operand
			uop.src_op2 = _parse_operand(args[1]) # source register
			uop.dest_op = _parse_operand(args[0])
		"PUSH":
			uop.opcode = Opcode.PUSH
			uop.src_op1 = _parse_operand(args[0])
		"POP":
			uop.opcode = Opcode.POP
			uop.dest_op = _parse_operand(args[0])
		"CALL":
			uop.opcode = Opcode.CALL
			uop.src_op1 = _parse_operand(args[0])
		"RET":
			uop.opcode = Opcode.RET
		"HALT":
			uop.opcode = Opcode.HALT
		"NOP":
			uop.opcode = Opcode.NOP
		_:
			uop.error_message = "Unknown instruction mnemonic: " + mnemonic
			push_warning("Unknown instruction mnemonic: " + mnemonic)
			
	return uop

func _is_int_str(s: String) -> bool:
	var check = s.strip_edges()
	if check.is_valid_int(): return true
	if check.begins_with("0X") or check.begins_with("-0X"): return true
	if check.begins_with("0B") or check.begins_with("-0B"): return true
	if (check.begins_with("'") and check.ends_with("'")) or (check.begins_with('"') and check.ends_with('"')):
		return true
	return false

func _parse_int_str(s: String) -> int:
	var check = s.strip_edges()
	
	if (check.begins_with("'") and check.ends_with("'")) or (check.begins_with('"') and check.ends_with('"')):
		var inner = check.substr(1, check.length() - 2)
		var val = 0
		var bytes_to_read = min(8, inner.length()) # Fit max 8 chars in 64 bits
		for i in range(bytes_to_read):
			# Pack ASCII values (little endian style, so first char is lowest byte)
			val |= (inner.unicode_at(i) & 0xFF) << (i * 8)
		return val

	var is_neg = false
	if check.begins_with("-"):
		is_neg = true
		check = check.substr(1)
		
	var val = 0
	if check.begins_with("0X"):
		val = check.replace("0X", "0x").hex_to_int()
	elif check.begins_with("0B"):
		var bin_part = check.substr(2)
		for i in range(bin_part.length()):
			val <<= 1
			if bin_part[i] == "1":
				val |= 1
	else:
		val = check.to_int()
		
	return -val if is_neg else val

func _parse_operand(op_str: String) -> MicroOperand:
	op_str = op_str.strip_edges()
	if op_str.contains("[") and op_str.ends_with("]"):
		var open_bracket = op_str.find("[")
		var inner = op_str.substr(open_bracket + 1, op_str.length() - open_bracket - 2).replace(" ", "").strip_edges()
		
		var is_complex = inner.contains("+") or inner.contains("*") or (inner.contains("-") and not inner.begins_with("-"))
		
		if not is_complex and _is_int_str(inner):
			var val = _parse_int_str(inner)
			var op = MicroOperand.new(OperandType.MEMORY_ADDRESS, inner)
			op.int_val = val
			return op
			
		# Complex Mode Parser: [base + index * scale + disp]
		# Support: [RAX], [RAX+8], [RAX+RBX], [RAX+RBX*4+8], etc.
		var op = MicroOperand.new(OperandType.MEMORY_REGISTER_INDIRECT)
		
		# Replace '-' with '+-' to simplify splitting
		var normalized = inner.replace("-", "+-")
		var parts = normalized.split("+")
		
		for part in parts:
			part = part.strip_edges()
			if part == "": continue
			
			if "*" in part:
				# Index * Scale
				var index_parts = part.split("*")
				op.index_reg = index_parts[0].strip_edges()
				op.scale = _parse_int_str(index_parts[1].strip_edges())
			elif _is_int_str(part):
				# Displacement
				var val = _parse_int_str(part)
				op.reg_offset += val
			else:
				# Register (Base or Index with scale=1)
				if op.value == "":
					op.value = part
				else:
					op.index_reg = part
					op.scale = 1
		
		return op

	elif _is_int_str(op_str):
		var val = _parse_int_str(op_str)
		var op = MicroOperand.new(OperandType.IMMEDIATE, op_str)
		op.int_val = val
		return op
	else:
		return MicroOperand.new(OperandType.REGISTER, op_str)

func _get_register_size(reg_name: String) -> int:
	var name = reg_name.to_lower().strip_edges()
	if name in ["rax", "rbx", "rcx", "rdx", "rsi", "rdi", "rbp", "rsp", "r8", "r9", "r10", "r11", "r12", "r13", "r14", "r15"]:
		return 8
	if name in ["eax", "ebx", "ecx", "edx", "esi", "edi", "ebp", "esp", "r8d", "r9d", "r10d", "r11d", "r12d", "r13d", "r14d", "r15d"]:
		return 4
	if name in ["ax", "bx", "cx", "dx", "si", "di", "bp", "sp", "r8w", "r9w", "r10w", "r11w", "r12w", "r13w", "r14w", "r15w"]:
		return 2
	if name in ["al", "ah", "bl", "bh", "cl", "ch", "dl", "dh", "sil", "dil", "bpl", "spl", "r8b", "r9b", "r10b", "r11b", "r12b", "r13b", "r14b", "r15b"]:
		return 1
	return 0 # Not a register or unknown size

func get_decode_latency(uop: MicroOperation) -> int:
	var base_latency = 1
	
	# Complex instructions take longer to decode
	if uop.is_locked:
		base_latency += 1 # LOCK prefix penalty
		
	# Memory addressing complexity
	var mem_ops = []
	if uop.src_op1 and uop.src_op1.type == OperandType.MEMORY_REGISTER_INDIRECT: mem_ops.append(uop.src_op1)
	if uop.src_op2 and uop.src_op2.type == OperandType.MEMORY_REGISTER_INDIRECT: mem_ops.append(uop.src_op2)
	if uop.dest_op and uop.dest_op.type == OperandType.MEMORY_REGISTER_INDIRECT: mem_ops.append(uop.dest_op)
	
	for op in mem_ops:
		if op.index_reg != "" or op.reg_offset != 0 or op.scale > 1:
			base_latency += 1 # Complex SIB / Displacement penalty
			break # Only penalize once per instruction
			
	# Instruction type complexities
	if uop.opcode in [Opcode.IMUL, Opcode.IDIV, Opcode.MUL, Opcode.DIV]:
		base_latency += 1
	elif uop.opcode in [Opcode.CALL, Opcode.RET, Opcode.PUSH, Opcode.POP]:
		base_latency += 1 # Stack operations need micro-ops to modify RSP
		
	return base_latency
