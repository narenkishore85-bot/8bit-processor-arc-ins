# MNX-8 Architecture Notes

## Overview

The current RTL describes an 8-bit datapath with 16-bit instruction words and a byte-wide program counter. The processor core integrates a program counter, instruction memory, decoder, control unit, register file, ALU, flags, data memory, and write-back selection.

This document is an initial code-based architecture inventory. It is **not** a finalized ISA specification: observed implementation inconsistencies are listed at the end and must be resolved before treating the encoding as stable.

## Datapath components

- **PC:** 8-bit register; synchronous reset, load, or increment.
- **Instruction memory:** 256 × 16-bit by default; combinational read; initialized from a hex file using `$readmemh`.
- **Decoder:** opcode = instruction[15:11], destination field = [10:8], source fields = [7:5] and [4:2], immediate = [7:0], jump field = [10:0].
- **Register file:** eight 8-bit registers, two combinational read ports, synchronous reset and write.
- **ALU:** 8-bit arithmetic/logic and shift operations; outputs carry, overflow, zero, and negative indicators.
- **Flags:** synchronous registers for C, Z, N and V.
- **Data memory:** 256 × 8 by default, synchronous write and asynchronous read.

## Instruction format fields

### R-type (as shown in decoder comments)

| Field | Bits |
|---|---|
| Opcode | [15:11] |
| RD | [10:8] |
| RS1 | [7:5] |
| RS2 | [4:2] |
| Reserved | [1:0] |

### I-type (decoder comment / immediate extraction)

| Field | Bits |
|---|---|
| Opcode | [15:11] |
| RD | [10:8] |
| Immediate | [7:0] |

### J-type

| Field | Bits |
|---|---|
| Opcode | [15:11] |
| Target | [10:0] |

> Note: actual field usage differs by instruction. For example, STORE reads its source from the RD field in the current core. The formats and per-instruction semantics need a complete formal table.

## Current RTL opcode set

The following mnemonic names are present in `include/opcodes.vh`:

NOP, ADD, SUB, AND, OR, XOR, NOT, SHL, SHR, LOAD, STORE, LOADI, CMP, JMP, BEQ, BNE, BC, BN, MOV, HALT.

The assembler's `opcode_table.py` should be treated as a separate implementation that currently requires reconciliation with the RTL definitions.

## Known consistency issues to resolve

1. **Assembler branch naming:** the assembler's instruction dispatch and encoder include JZ/JNZ/JC/JNC, but the opcode dictionary currently lists BEQ/BNE/BC/BN instead. Some paths also use branch names that differ from RTL names. This can cause encoding failures.
2. **Branch field/address width:** decoder exposes an 11-bit jump address, while the PC and PC load path are 8 bits. The current core truncates the jump target to 8 bits.
3. **Assembler working directory:** assembler source reads `sample.asm` and writes `../mem/program.mem` relative to the process working directory, rather than paths derived from the script location.
4. **Control-unit testbench wiring:** `tb/control_unit_tb.v` does not connect the zero/carry/negative inputs, so branch-control tests cannot reliably exercise conditions.
5. **Placeholder files:** pipeline, hazard and forwarding-related source files are empty. These are not implemented processor features.

## Next engineering steps

- Establish one authoritative ISA/opcode table shared or cross-checked between RTL and assembler.
- Specify each instruction's fields, semantics, flag behavior, and valid operand ranges.
- Decide whether the PC/jump target is 8-bit or 11-bit and update all relevant components consistently.
- Make the assembler CLI independent of current working directory and add diagnostics.
- Replace display-only testbenches with self-checking tests and clear PASS/FAIL output.
