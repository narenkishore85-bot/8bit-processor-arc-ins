# MNX-8 Instruction Set Architecture — Authoritative Specification

**Revision:** 1.0  
**Status:** Frozen — do not change encoding or semantics without updating this document and all RTL/assembler simultaneously.

---

## 1. Processor Overview

| Property | Value |
|---|---|
| Data width | 8 bits |
| Instruction width | 16 bits |
| General-purpose registers | 8 (R0–R7) |
| Program counter | 8 bits (addresses 0–255) |
| Instruction count | 20 |
| Architecture class | Single-cycle RISC |

---

## 2. Registers

| Name | Number | Notes |
|---|---|---|
| R0 | 000 | General purpose |
| R1 | 001 | General purpose |
| R2 | 010 | General purpose |
| R3 | 011 | General purpose |
| R4 | 100 | General purpose |
| R5 | 101 | General purpose |
| R6 | 110 | General purpose |
| R7 | 111 | General purpose |

No register is hardwired to zero. All registers are readable and writable.

---

## 3. Flags

Flags are stored in a synchronous register and are updated only when the instruction requests it.

| Flag | Bit | Description |
|---|---|---|
| C (Carry) | — | Set by arithmetic and shift operations (see per-instruction table) |
| Z (Zero) | — | Set when result is 0x00 |
| N (Negative) | — | Set when result[7] = 1 (two's-complement sign bit) |
| V (Overflow) | — | Set on signed arithmetic overflow |

Flags are updated on the cycle following the instruction that generates them (synchronous flag register). Branches therefore check flags set by the **previous** flag-updating instruction.

---

## 4. Instruction Formats

### 4.1 R-Type (Register–Register)

```
15     11 10    8  7     5  4     2  1   0
+--------+-------+--------+--------+-----+
| OPCODE |  RD   |  RS1   |  RS2   | 00  |
+--------+-------+--------+--------+-----+
   5-bit   3-bit   3-bit    3-bit   2-bit
```

Used by: ADD, SUB, AND, OR, XOR, NOT, SHL, SHR, CMP, MOV

**Notes:**
- NOT, SHL, SHR, MOV: RS2 field is unused (set to 000).
- CMP: RD field is unused (set to 000); result discarded, only flags written.
- MOV: copies RS1 → RD (alu_sel = PASSA, reads reg_data1 which is from read_addr1 = RS1 in R-type instructions — **MOV uses rs1 field for source**).

### 4.2 I-Type (Immediate / Memory)

```
15     11 10    8  7                 0
+--------+-------+-------------------+
| OPCODE |  RD   |     IMMEDIATE     |
+--------+-------+-------------------+
   5-bit   3-bit        8-bit
```

Used by: LOADI, LOAD, STORE

**STORE encoding:**
- Bits [10:8] carry the **source register** (RS) that is stored to memory.
- In the RTL, `processor_core` routes `read_addr1 = rd` for STORE, so the bits [10:8] select the register to store.
- Assembler must encode STORE as: `(OP_STORE << 11) | (rs << 8) | addr`.

### 4.3 J-Type (Jump / Branch)

```
15     11 10                       0
+--------+--------------------------+
| OPCODE |   TARGET ADDRESS (11b)   |
+--------+--------------------------+
   5-bit            11-bit
```

Used by: JMP, BEQ, BNE, BC, BN

**Address width decision:** The PC is 8 bits. The J-type field is 11 bits. The processor uses only `jump_addr[7:0]` (the lowest 8 bits) as the PC load value. Assembler must generate valid 8-bit addresses (0–255). Bits [10:8] of the jump field shall always be 0 in assembled code. This is consistent with the existing RTL and is the canonical behavior.

---

## 5. Opcode Table

| Mnemonic | Opcode (5-bit) | Hex | Format | Flags updated |
|---|---|---|---|---|
| NOP   | 00000 | 0x00 | (none) | None |
| ADD   | 00001 | 0x01 | R | C, Z, N, V |
| SUB   | 00010 | 0x02 | R | C, Z, N, V |
| AND   | 00011 | 0x03 | R | Z, N |
| OR    | 00100 | 0x04 | R | Z, N |
| XOR   | 00101 | 0x05 | R | Z, N |
| NOT   | 00110 | 0x06 | R | Z, N |
| SHL   | 00111 | 0x07 | R | C, Z, N |
| SHR   | 01000 | 0x08 | R | C, Z, N |
| LOAD  | 01001 | 0x09 | I | None |
| STORE | 01010 | 0x0A | I | None |
| LOADI | 01011 | 0x0B | I | None |
| CMP   | 01100 | 0x0C | R | C, Z, N, V |
| JMP   | 01101 | 0x0D | J | None |
| BEQ   | 01110 | 0x0E | J | None |
| BNE   | 01111 | 0x0F | J | None |
| BC    | 10000 | 0x10 | J | None |
| BN    | 10001 | 0x11 | J | None |
| MOV   | 10010 | 0x12 | R | None |
| HALT  | 10011 | 0x13 | (none) | None |

Opcodes 0x14–0x1F are **reserved**. The control unit shall treat them as NOP (no register write, no memory write, PC increments normally).

---

## 6. Instruction Semantics

### NOP — No Operation
- PC ← PC + 1
- No side effects.

### ADD — Add Registers
- Syntax: `ADD RD, RS1, RS2`
- Operation: RD ← RS1 + RS2
- Flags: C (unsigned carry), Z, N, V (signed overflow)

### SUB — Subtract Registers
- Syntax: `SUB RD, RS1, RS2`
- Operation: RD ← RS1 − RS2
- Flags: C (set if RS1 ≥ RS2, i.e. no borrow), Z, N, V

### AND — Bitwise AND
- Syntax: `AND RD, RS1, RS2`
- Operation: RD ← RS1 & RS2
- Flags: Z, N (C and V cleared)

### OR — Bitwise OR
- Syntax: `OR RD, RS1, RS2`
- Operation: RD ← RS1 | RS2
- Flags: Z, N

### XOR — Bitwise XOR
- Syntax: `XOR RD, RS1, RS2`
- Operation: RD ← RS1 ^ RS2
- Flags: Z, N

### NOT — Bitwise NOT
- Syntax: `NOT RD, RS1`
- Operation: RD ← ~RS1
- Flags: Z, N

### SHL — Shift Left Logical
- Syntax: `SHL RD, RS1`
- Operation: RD ← RS1 << 1 (LSB filled with 0)
- Flags: C = RS1[7] (bit shifted out), Z, N

### SHR — Shift Right Logical
- Syntax: `SHR RD, RS1`
- Operation: RD ← RS1 >> 1 (MSB filled with 0)
- Flags: C = RS1[0] (bit shifted out), Z, N

### LOAD — Load from Data Memory
- Syntax: `LOAD RD, addr`
- Operation: RD ← Mem[addr]
- addr is an 8-bit immediate address
- Flags: None

### STORE — Store to Data Memory
- Syntax: `STORE RS, addr`
- Operation: Mem[addr] ← RS
- addr is an 8-bit immediate; RS is encoded in bits [10:8]
- Flags: None

### LOADI — Load Immediate
- Syntax: `LOADI RD, imm`
- Operation: RD ← imm (8-bit unsigned immediate)
- Flags: None

### CMP — Compare Registers
- Syntax: `CMP RS1, RS2`
- Operation: RS1 − RS2 (result discarded, flags only)
- Flags: C, Z, N, V (same as SUB)
- Note: RD field = 000, no register written

### JMP — Unconditional Jump
- Syntax: `JMP addr` or `JMP label`
- Operation: PC ← addr[7:0]
- Flags: None

### BEQ — Branch if Equal (Zero flag set)
- Syntax: `BEQ addr` or `BEQ label`
- Operation: if Z=1 then PC ← addr[7:0] else PC ← PC+1
- Flags: None

### BNE — Branch if Not Equal (Zero flag clear)
- Syntax: `BNE addr` or `BNE label`
- Operation: if Z=0 then PC ← addr[7:0] else PC ← PC+1
- Flags: None

### BC — Branch if Carry
- Syntax: `BC addr` or `BC label`
- Operation: if C=1 then PC ← addr[7:0] else PC ← PC+1
- Flags: None

### BN — Branch if Negative
- Syntax: `BN addr` or `BN label`
- Operation: if N=1 then PC ← addr[7:0] else PC ← PC+1
- Flags: None

### MOV — Move Register
- Syntax: `MOV RD, RS`
- Operation: RD ← RS
- In RTL: alu_sel = PASSA, reads RS via rs1 field (instruction[7:5])
- Flags: None

### HALT — Halt Processor
- Syntax: `HALT`
- Operation: PC stops incrementing (pc_enable = 0, pc_load = 0). Processor freezes.
- Flags: None

---

## 7. Assembler Syntax

- Comments begin with `;`
- Labels end with `:` on their own line or same line as instruction
- Register names: R0–R7 (case-insensitive)
- Immediates: decimal integers (0–255 for 8-bit fields)
- Branch targets: decimal address or label name

### Accepted mnemonics
NOP, ADD, SUB, AND, OR, XOR, NOT, SHL, SHR, LOAD, STORE, LOADI, CMP, JMP, BEQ, BNE, BC, BN, MOV, HALT

### Removed/unsupported aliases
JZ, JNZ, JC, JNC — these names are **not** supported. Use BEQ, BNE, BC, BN respectively.

---

## 8. Memory Map

| Region | Address range | Width |
|---|---|---|
| Instruction memory | 0x00–0xFF | 16-bit words |
| Data memory | 0x00–0xFF | 8-bit bytes |

Instruction and data memories are **separate** (Harvard architecture).

---

## 9. ISA Design Decisions (Rationale)

| Decision | Choice | Rationale |
|---|---|---|
| Jump target width | 8 bits (lower 8 of 11-bit J field) | PC is 8 bits; truncation is documented rather than silent |
| STORE source register | Bits [10:8] of instruction | RTL routes read_addr1=rd for STORE; assembler encodes rs into rd field |
| MOV source | RS1 field (bits [7:5]) | RTL reads reg_data1 via read_addr1 = rs1 for non-STORE; ALU passes A |
| CMP result | Discarded (flags only) | No write-back for CMP; reg_write=0 |
| Flags on LOADI/MOV | Not updated | These are data-move instructions |
| Reserved opcodes | Treated as NOP | Safe default for undefined behavior |
| AND/OR/XOR/NOT carry | C=0 (not set) | These are logical ops; carry undefined/cleared |
