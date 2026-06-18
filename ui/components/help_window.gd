extends Window

@onready var instructions_label: RichTextLabel = $Panel/Margin/TabContainer/Instructions/ScrollContainer/RichTextLabel
@onready var example_list: ItemList = $Panel/Margin/TabContainer/Examples/HSplitContainer/ExampleList
@onready var code_edit: TextEdit = $Panel/Margin/TabContainer/Examples/HSplitContainer/CodeView/CodeEdit
@onready var copy_btn: Button = $Panel/Margin/TabContainer/Examples/HSplitContainer/CodeView/HBox/CopyBtn
@onready var use_btn: Button = $Panel/Margin/TabContainer/Examples/HSplitContainer/CodeView/HBox/UseBtn

signal use_example_requested(code: String)

var examples_data: Array[Dictionary] = []

func _ready() -> void:
	close_requested.connect(hide)
	copy_btn.pressed.connect(_on_copy_pressed)
	use_btn.pressed.connect(_on_use_pressed)
	example_list.item_selected.connect(_on_example_selected)
	
	_load_cheat_sheet()
	_load_examples()

func _load_cheat_sheet() -> void:
	var bbcode = """[b]Supported Architecture[/b]
64-bit Word Size
16 General Purpose Registers: RAX, RBX, RCX, RDX, RSI, RDI, RBP, RSP, R8-R15

[b]Data Movement[/b]
• MOV dest, src : Move data between registers, immediates, and memory.
• MOVZX dest, src : Move with Zero-Extension (e.g. byte to qword).
• MOVSX dest, src : Move with Sign-Extension (e.g. byte to qword).
• XCHG dest, src : Swap contents of two registers.

[b]Sized Memory Access[/b]
• BYTE [ptr] : 1-byte access.
• WORD [ptr] : 2-byte access.
• DWORD [ptr] : 4-byte access.
• QWORD [ptr] : 8-byte access (Default).
Example: MOV BYTE [RAX], CL

[b]Complex Addressing Modes[/b]
Supports: [b][base + index * scale + displacement][/b]
• scale can be 1, 2, 4, or 8.
Example: MOV RAX, [RBX + RCX * 8 + 16]

[b]Arithmetic & Logic[/b]
• ADD / SUB / CMP : Standard arithmetic (sets flags).
• INC / DEC / NEG : Unary operations.
• IMUL / IDIV : Signed multiply/divide.
• AND / OR / XOR / NOT : Bitwise logic.
• SHL / SHR / SAL / SAR : Bit shifts.
• TEST : Logical compare (sets flags).

[b]Bit Manipulation[/b]
• BT val, bit : Bit Test (saves bit to Carry Flag).
• BTS val, bit : Bit Test and Set (Carry Flag = bit, then bit = 1).
• BTR val, bit : Bit Test and Reset (Carry Flag = bit, then bit = 0).

[b]Control Flow (Branching)[/b]
• JMP target : Unconditional jump.
• JE / JNE : Jump if Equal / Not Equal.
• JG / JL / JGE / JLE : Signed comparisons.
• JA / JB / JAE / JBE : Ununsigned comparisons.
• CMOVE / CMOVNE / CMOVG / CMOVL : Conditional Moves.

[b]Stack Operations[/b]
• PUSH / POP : Stack push/pop (64-bit only).
• CALL / RET : Procedure call/return.

[b]Atomic Operations (LOCK Prefix)[/b]
The [b]LOCK[/b] prefix ensures an instruction performs an [b]atomic read-modify-write[/b] on memory. While LOCK is active, no other core can access the locked memory address — the bus is exclusively held.

[b]Usage:[/b] Place LOCK before a memory-destination instruction:
    LOCK ADD [mem], reg/imm
    LOCK SUB [mem], reg/imm
    LOCK INC QWORD [mem]
    LOCK DEC QWORD [mem]
    LOCK AND/OR/XOR [mem], reg
    LOCK BTS/BTR [mem], bit
    LOCK NEG/NOT QWORD [mem]

[b]Special Atomic Instructions:[/b]
• XCHG reg, [mem] : Swap register ↔ memory (implicitly locked).
• LOCK CMPXCHG [mem], reg : Compare-And-Swap.
   ◦ If [mem] == RAX → [mem] = reg, ZF = 1
   ◦ If [mem] ≠ RAX → RAX = [mem], ZF = 0
   ◦ This is the basis of spinlocks and lock-free algorithms!
"""
	instructions_label.text = bbcode

func _load_examples() -> void:
	examples_data = [
		{
			"title": "Ping-Pong (Hazard Mitigated)",
			"code": """[CPU0]
main:
MOV RAX, 0x2000    ; Core 0 targets first byte
MOV RBX, 100
loop:
CMP RBX, 0
NOP                ; Prevent grouping with JE
JE done
MOVZX RCX, BYTE [RAX]
NOP                ; Load-to-Use hazard
ADD RCX, 1
MOV BYTE [RAX], CL
DEC RBX
JMP loop
done:
HALT
            
[CPU1]
main:
MOV RAX, 0x2001    ; Core 1 targets adjacent byte, same cache line!
MOV RBX, 100
loop:
CMP RBX, 0
NOP                ; Prevent grouping with JE
JE done
MOVZX RCX, BYTE [RAX]
NOP                ; Load-to-Use hazard
ADD RCX, 1
MOV BYTE [RAX], CL
DEC RBX
JMP loop
done:
HALT"""
		},
		{
			"title": "Bubble Sort (RAW Mitigated)",
			"code": """[CPU0]
; Sets up a small array in memory and sorts it
init:
MOV RSP, 0x1000
MOV [0x2000], 5
MOV [0x2004], 3
MOV [0x2008], 8
MOV [0x200C], 1
MOV [0x2010], 9
MOV R8, 5          ; Array length

outer_loop:
MOV RDX, 0         ; Swapped flag = false
MOV RCX, 0         ; i = 0

inner_loop:
MOV RAX, RCX
ADD RAX, 1         ; i+1
CMP RAX, R8        
NOP
JGE check_swap

MOV RSI, RCX
IMUL RSI, 4       
ADD RSI, 0x2000    
MOV RDI, RAX
IMUL RDI, 4
ADD RDI, 0x2000    

MOV R10, [RSI]
MOV R11, [RDI]
NOP                ; Critical Load-to-Use NOP
CMP R10, R11
JLE next_i         

MOV [RSI], R11
MOV [RDI], R10
MOV RDX, 1         

next_i:
INC RCX
JMP inner_loop

check_swap:
CMP RDX, 1         
NOP
JE outer_loop      

done:
HALT"""
		},
		{
			"title": "Atomic Accumulator (LOCK)",
			"code": """[CPU0]
main:
; Initialize values in memory
MOV [0x2000], 10
MOV [0x2008], 20
MOV [0x2010], 30

; Thread safe addition!
MOV RAX, [0x2008]
LOCK ADD [0x2000], RAX
MOV RAX, [0x2010]
LOCK ADD [0x2000], RAX

HALT"""
		},
		{
			"title": "Spinlock & Busy Wait",
			"code": """[CPU0]
; Core 0 spins until it acquires the lock at 0x2000
main:
MOV RSP, 0x1000

acquire_lock:
MOV RAX, 0        ; Expected value (0 = unlocked)
MOV RBX, 1        ; New value (1 = locked)
LOCK CMPXCHG [0x2000], RBX
JE critical_section
JMP acquire_lock

critical_section:
; Lock acquired! Safe to modify shared resource
MOV RCX, [0x2008]
NOP
INC RCX
MOV [0x2008], RCX

; Release the lock
MOV [0x2000], 0
HALT

[CPU1]
; Core 1 tries to grab the same lock
main:
MOV RSP, 0x3000

acquire_lock:
MOV RAX, 0
MOV RBX, 1
LOCK CMPXCHG [0x2000], RBX
JE critical_section
JMP acquire_lock

critical_section:
MOV RCX, [0x2008]
NOP
INC RCX
MOV [0x2008], RCX

MOV [0x2000], 0
HALT"""
		},
		{
			"title": "Recursive Factorial (Fixed)",
			"code": """[CPU0]
main:
MOV RSP, 0x3000
MOV RAX, 5         ; Calculate 5!
PUSH RAX
CALL factorial
MOV R15, RAX       ; Store 120 in R15
POP RAX            ; Clean up stack
HALT

factorial:
PUSH RBP
MOV RBP, RSP
MOV RAX, [RBP+16]  ; Get argument safely

CMP RAX, 1
NOP
JLE fact_base

MOV RBX, RAX
DEC RBX
PUSH RBX
CALL factorial
POP RBX            ; Clean up recursive arg

MOV RCX, [RBP+16]  ; Original n
NOP
IMUL RAX, RCX      ; RAX = fact(n-1) * n

fact_done:
POP RBP
RET

fact_base:
MOV RAX, 1
JMP fact_done"""
		},
		{
			"title": "Deep Stack & Nested Calls",
			"code": """[CPU0]
; Showcases the Return Address logic and RSP protection
main:
MOV RSP, 0x1000
MOV RAX, 0
MOV RBX, 5
MOV R9, 0          ; Loop counter
loop:
CMP R9, RBX
NOP
JE done
PUSH RAX
CALL increment_val
POP RAX
NOP
INC R9
JMP loop
done:
HALT

increment_val:
MOV RCX, [RSP + 8] ; Look past Return Address
NOP
ADD RCX, 100
MOV [RSP + 8], RCX
CALL secondary_math ; Nested call depth
RET

secondary_math:
PUSH R8
MOV R8, 0xDEAD
POP R8
RET"""
		},
		{
			"title": "OoO Memory Bottleneck",
			"code": """[CPU0]
; Showcases the power of speculative execution!
; Both loads will sit in RS while cache miss penalties 
; resolve in parallel.
main:
MOV RAX, 0x3000
MOV [0x3000], 10
MOV [0x3040], 20   ; Line 1 and Line 2

; Parallel Memory Access
MOV RCX, [0x3000]  ; Miss 1 (latency)
MOV RDX, [0x3040]  ; Miss 2 (Parallel miss in Tomasulo!)

ADD RCX, RDX       ; Executed only after both loads finish
HALT"""
		},
		{
			"title": "Complex Addressing (Array Sum)",
			"code": """[CPU0]
main:
; Setup 3 QWORD nodes
MOV [0x2000], 10
MOV [0x2008], 20
MOV [0x2010], 30

MOV RBX, 0x2000    ; Base address
MOV RCX, 0         ; Index
MOV RDX, 0         ; Running Sum

loop:
CMP RCX, 3
JE done
; Sum = Sum + Array[RCX] using complex addressing
ADD RDX, [RBX + RCX * 8]
INC RCX
JMP loop

done:
MOV RAX, RDX       ; Final result (60) in RAX
HALT"""
		},
		{
			"title": "Conditional Moves",
			"code": """[CPU0]
main:
MOV RAX, 10
MOV RBX, 20
CMP RAX, RBX       ; 10 < 20, so condition 'Less' is true

; Conditional Moves (avoids branch penalties!)
MOV RCX, 100
MOV RDX, 200

CMOVL RCX, RDX     ; Expected: RCX becomes 200 (RAX < RBX is true)
CMOVG R8, RDX      ; Expected: R8 remains 0 (RAX > RBX is false)

; Example with equality
MOV RAX, 5
CMP RAX, 5
CMOVE R9, RAX      ; Expected: R9 becomes 5 (RAX == 5 is true)

HALT"""
		},
		{
			"title": "Bitwise & Shifts",
			"code": """[CPU0]
main:
; Bitwise Logic
MOV RAX, 0b1100    ; 12 in decimal
MOV RBX, 0b1010    ; 10 in decimal

AND RAX, RBX       ; Expected: RAX = 0b1000 (8)
MOV RCX, 0b1100
OR RCX, RBX        ; Expected: RCX = 0b1110 (14)
MOV RDX, 0b1100
XOR RDX, RBX       ; Expected: RDX = 0b0110 (6)

; Bit Shifts
MOV R8, 1
SHL R8, 3          ; Expected: R8 = 8 (1 << 3)
MOV R9, 16
SHR R9, 2          ; Expected: R9 = 4 (16 >> 2)

HALT"""
		},
		{
			"title": "String Literals (ASCII Packing)",
			"code": """[CPU0]
main:
; Strings up to 8 characters are packed into 64-bit registers
; First character is in the lowest byte (Little Endian style)
MOV RAX, 'A'       ; RAX = 65 (0x41)
MOV RBX, 'HELLO'   ; Packed ASCII values for H, E, L, L, O
MOV RCX, "12345678"; 8 bytes exactly fills a 64-bit register

; You can write strings to memory 8 bytes at a time
MOV RSP, 0x1000
MOV [RSP], "HELLO "
MOV [RSP+6], "WORLD!"

HALT"""
		},
		{
			"title": "Byte-Level Ping Pong",
			"code": """[CPU0]
; Increments byte at 0x2000
main:
MOV RAX, 0x2000
MOV RBX, 50
loop:
MOVZX RCX, BYTE [RAX]
ADD RCX, 1
MOV BYTE [RAX], CL
DEC RBX
JNZ loop
HALT

[CPU1]
; Increments adjacent byte at 0x2001
main:
MOV RAX, 0x2001
MOV RBX, 50
loop:
MOVZX RCX, BYTE [RAX]
ADD RCX, 1
MOV BYTE [RAX], CL
DEC RBX
JNZ loop
HALT"""
		}
	]
	
	example_list.clear()
	for ex in examples_data:
		example_list.add_item(ex["title"])
		
	# Select first by default
	if example_list.item_count > 0:
		example_list.select(0)
		_on_example_selected(0)

func _on_example_selected(index: int) -> void:
	if index >= 0 and index < examples_data.size():
		code_edit.text = examples_data[index]["code"]

func _on_copy_pressed() -> void:
	DisplayServer.clipboard_set(code_edit.text)

func _on_use_pressed() -> void:
	use_example_requested.emit(code_edit.text)
	hide()
