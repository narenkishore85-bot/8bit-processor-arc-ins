# MNX-8 — 8-Bit Processor Architecture & Instruction Set

> An educational 8-bit processor design written in Verilog, with a custom instruction encoding, modular RTL, simulation testbenches, and a Python assembler.

## Project Overview

MNX-8 is an ongoing processor-design project exploring the fundamentals of a small CPU: instruction decoding, register operations, arithmetic and logic, memory access, control flow, status flags, and assembling programs into machine code.

The repository contains RTL modules, a Python-based assembler, sample assembly, and simulation testbenches. The design is under active development; see **Implementation Status** for current scope and incomplete components.

## Architecture Snapshot

| Property | Current design |
|---|---|
| Data width | 8 bits |
| Instruction width | 16 bits |
| Program counter | 8 bits |
| General-purpose registers | 8 × 8-bit (R0–R7) |
| Opcode field | 5 bits |
| ALU | Arithmetic, logic, shifts, compare and pass operations |
| Instruction memory | Parameterized, default 256 words |
| Data memory | Parameterized, default 256 bytes |
| HDL | Verilog |
| Assembler | Python |

> These are values observed in the current RTL. The ISA and implementation details are still being documented and reconciled.

## Current RTL Modules

| Module | Responsibility |
|---|---|
| `processor_top` | Top-level wrapper |
| `processor_core` | Integrates fetch, decode, control, register file, ALU, flags and memory |
| `pc` | Program-counter reset, increment, and load |
| `instruction_memory` | Instruction storage and program loading via `$readmemh` |
| `decoder` | Extracts opcode, register fields, immediate, and jump address |
| `control_unit` | Generates datapath and control signals |
| `alu` | Arithmetic, logic, shift, compare and operand pass-through |
| `register_file` | Eight general-purpose registers with two combinational read ports |
| `data_memory` | Byte-addressed data storage |
| `flags` | Carry, zero, negative, and overflow status registers |

## Repository Layout

```text
.
├── assembler/       # Python assembler and sample assembly program
├── include/         # Opcode and ALU operation definitions
├── mem/             # Program memory initialization
├── source/          # Processor RTL
├── tb/              # Verilog testbenches
└── output/          # Existing generated simulation outputs (cleanup planned)
```

## Instruction Set

The RTL opcode definitions currently include:

| Instruction | Description |
|---|---|
| NOP | No operation |
| ADD / SUB | Register arithmetic |
| AND / OR / XOR / NOT | Bitwise logic |
| SHL / SHR | One-bit shifts |
| LOAD / STORE | Data-memory access |
| LOADI | Load immediate |
| CMP | Compare and update status flags |
| JMP | Unconditional jump |
| BEQ / BNE | Branch based on zero flag |
| BC / BN | Branch based on carry / negative flag |
| MOV | Register move |
| HALT | Stop advancing the PC |

Instruction encodings and semantics are being formalized. The assembler and RTL currently contain some mismatches; the ISA table should not yet be treated as a fully validated specification.

## Assembler

The Python assembler is located in `assembler/`. It includes tokenization, parsing, instruction encoding, and label collection.

The current example program (`assembler/sample.asm`) loads an immediate value, moves it between registers, and halts.

The assembler workflow and invocation are being improved to be independent of the caller's working directory, provide useful diagnostics, and validate operands and branch targets.

## Verification

Testbench files currently present:

- `tb/alu_tb.v`
- `tb/control_unit_tb.v`
- `tb/decoder_tb.v`
- `tb/register_file_tb.v`
- `tb/processor_tb.v`

Waveform files are available in the existing generated-output directory. Verification is being upgraded from demonstration-style stimulus to self-checking tests, including boundary cases and processor-level program checks.

**Simulation results are not claimed in this README until the test suites are run and their results recorded.**

## Implementation Status

- [x] Modular processor RTL structure
- [x] ALU operations and status outputs
- [x] Register file
- [x] Instruction decoder and control unit
- [x] Program counter
- [x] Instruction and data memory
- [x] Python assembler components
- [x] Basic module testbenches
- [ ] Formal ISA specification and encoding consistency
- [ ] Self-checking testbenches with pass/fail summaries
- [ ] Reliable, documented assembler command-line workflow
- [ ] Clean build/simulation scripts
- [ ] Synthesis results and resource/timing analysis
- [ ] Pipeline implementation (planned; placeholder files are not functional modules)

## Development Tools

The project is intended to be used with a Verilog simulator and waveform viewer. Tool versions, reproducible commands, and synthesis flow will be documented after the simulation setup is standardized.

## Roadmap

1. Formalize and reconcile the instruction-set specification and RTL/assembler encodings.
2. Improve testbenches to check expected values and edge cases automatically.
3. Make the assembler portable, validate input, and provide CLI options.
4. Add clean simulation scripts and keep generated artifacts out of source control.
5. Run synthesis and document logic/resource/timing results.
6. Evaluate future microarchitecture improvements, including pipelining, only after the current core is stable.

## Scope & Limitations

This is an educational processor project, not a commercial CPU or production silicon design. Features represented by empty placeholder files or roadmap items are not implemented. Timing closure, physical design, FPGA deployment, and silicon validation have not been established.

## Author

**Naren Kishore G D**

This project is developed as part of an ongoing learning journey in digital design, computer architecture, Verilog RTL, and VLSI engineering.

---

If you find a bug or have a suggestion, feel free to open an issue.
