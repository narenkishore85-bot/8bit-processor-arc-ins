<div align="center">
  <img src="docs/assets/mnx8-logo.svg" alt="MNX-8 8-Bit RISC Processor" width="420"/>
  <p>
    <a href="https://github.com/narenkishore85-bot/8bit-processor-arc-ins/actions/workflows/verify.yml">
      <img src="https://github.com/narenkishore85-bot/8bit-processor-arc-ins/actions/workflows/verify.yml/badge.svg" alt="MNX-8 Verification"/>
    </a>
  </p>
  <p><strong>A verified single-cycle 8-bit Harvard-architecture RISC processor in Verilog RTL, paired with a two-pass Python assembler and self-checking simulation suite.</strong></p>
</div>

---

## Overview

**MNX-8** is an educational 8-bit processor designed from the ground up in Verilog HDL. It implements a clean, deterministic single-cycle datapath capable of fetching, decoding, and executing 16-bit instructions in a single clock cycle, backed by separate instruction and data memories, eight general-purpose registers (`R0`–`R7`), hardware status flags (`C`, `Z`, `N`, `V`), and a two-pass assembler.

---

## Architecture Specifications

| Parameter | Specification |
|---|---|
| **Architecture Class** | Single-cycle 8-bit Harvard RISC |
| **Data Width** | 8 bits |
| **Instruction Width** | 16 bits (fixed-length) |
| **Program Counter** | 8 bits (`0x00`–`0xFF`, 256 instructions) |
| **General-Purpose Registers** | 8 × 8-bit (`R0`–`R7`) |
| **Instruction Set** | 20 instructions (`NOP`, `ADD`–`HALT`) |
| **Status Flags** | Carry (`C`), Zero (`Z`), Negative (`N`), Overflow (`V`) |
| **Instruction Memory** | 256 × 16-bit (`$readmemh` initialized) |
| **Data Memory** | 256 × 8-bit (synchronous write, asynchronous read) |
| **HDL & Toolchain** | Verilog-2001, Icarus Verilog (`iverilog`/`vvp`), Python 3 |

---

## Processor Architecture & Execution Flow

### Datapath Block Diagram

```mermaid
flowchart LR
    PC["PC (8-bit)"] -->|address| IMEM["Instruction Memory (256x16)"]
    IMEM -->|instruction 15:0| DEC["Decoder"]
    DEC -->|opcode 15:11| CTRL["Control Unit"]
    DEC -->|jump_addr 7:0| PC
    DEC -->|rd / rs1 / rs2| RF["Register File (8x8)"]
    DEC -->|immediate 7:0| MUX_B["ALU Src Mux"]
    DEC -->|immediate 7:0| DMEM["Data Memory (256x8)"]

    RF -->|reg_data1| ALU["8-bit ALU"]
    RF -->|reg_data1| DMEM
    RF -->|reg_data2| MUX_B
    MUX_B -->|B| ALU

    ALU -->|alu_result| WB["Write-Back Mux"]
    ALU -->|C Z N V| FLAGS["Flags Register"]
    FLAGS -->|C Z N| CTRL
    CTRL -->|pc_load / pc_enable| PC
    CTRL -->|control signals| WB

    DMEM -->|mem_data| WB
    WB -->|write_back_data| RF
```

### Single-Cycle Execution Flow

```mermaid
flowchart LR
    F["1. Fetch<br/>IMEM[PC] -> instruction"] --> D["2. Decode & Read<br/>Extract fields, read RF[rs1/rs2]"]
    D --> E["3. Execute / Mem<br/>ALU op, DMEM access, or Branch eval"]
    E --> W["4. Commit (posedge clk)<br/>Update RF, DMEM, Flags, and PC"]
```

- **Fetch & Decode:** `PC` indexes `instruction_memory` combinationally; `decoder` splits `instruction[15:0]` into `opcode`, `rd`, `rs1`, `rs2`, `immediate`, and `jump_addr`.
- **Execute & Memory:** `control_unit` drives the ALU, memory, flag-load, and PC-control signals. `STORE` reads its source register from `rd` (`instruction[10:8]`); `MOV` reads `rs1` (`instruction[7:5]`) through `ALU_PASSA`.
- **Commit:** Register writes, data memory writes, flag updates, and `PC` updates (`PC + 1`, `jump_addr[7:0]`, or freeze on `HALT`) occur synchronously on `posedge clk`.

---

## Instruction Set Overview

All 20 instructions use one of three 16-bit formats (**R-Type**, **I-Type**, **J-Type**). See [docs/ISA.md](docs/ISA.md) for bit-level encodings, flag rules, and corner cases.

| Category | Mnemonics | Format | Description |
|---|---|---|---|
| **Arithmetic** | `ADD`, `SUB` | R-Type | 8-bit register addition/subtraction; updates `C, Z, N, V` |
| **Logic** | `AND`, `OR`, `XOR`, `NOT` | R-Type | Bitwise logic operations; updates `Z, N` |
| **Shift** | `SHL`, `SHR` | R-Type | 1-bit logical shift left/right; shifts bit out into `C`, updates `Z, N` |
| **Data Transfer** | `LOAD`, `STORE`, `LOADI` | I-Type | Direct 8-bit data memory load/store and immediate load |
| **Register Move** | `MOV` | R-Type | Copy `RS1` to `RD` without altering flags |
| **Compare** | `CMP` | R-Type | Computes `RS1 - RS2` and updates `C, Z, N, V` without writing `RD` |
| **Control Flow** | `JMP`, `BEQ`, `BNE`, `BC`, `BN` | J-Type | Unconditional jump and conditional branches (`Z=1`, `Z=0`, `C=1`, `N=1`) |
| **System** | `NOP`, `HALT` | — | No-operation (`PC + 1`) and processor halt (freezes `PC`) |

---

## Repository Structure

```text
.
├── .github/workflows/   # Automated CI verification workflow
├── assembler/           # Two-pass Python assembler, unit tests, and sample programs
├── docs/                # ISA specification, architecture notes, FPGA guide, and SVG logo
├── include/             # Shared Verilog headers (opcodes.vh, alu_ops.vh)
├── mem/                 # Assembled .mem hex files for instruction_memory
├── output/              # Simulation artifacts (ignored by Git except .gitkeep)
├── source/              # Synthesizable Verilog RTL (processor_top, processor_core, submodules)
├── tb/                  # Self-checking Verilog unit and integration testbenches
└── run_tests.py         # Root-level verification runner
```

---

## Assembler Usage

The two-pass assembler (`assembler/assembler.py`) is independent of the current working directory, supports labels on `JMP`, `BEQ`, `BNE`, `BC`, and `BN`, validates registers (`R0`–`R7`) and 8-bit ranges (`0`–`255`), and reports line-numbered diagnostics.

```bash
# Assemble default sample program (assembler/sample.asm -> mem/program.mem)
python assembler/assembler.py

# Assemble a custom program to a specified hex file
python assembler/assembler.py path/to/program.asm path/to/output.mem
```

Example assembly program with labels and conditional branching:

```asm
    LOADI R1, 3         ; loop counter
    LOADI R2, 0         ; accumulator
    LOADI R3, 1         ; decrement constant
loop:
    ADD   R2, R2, R1    ; R2 += R1
    SUB   R1, R1, R3    ; R1 -= 1 (updates Z flag)
    BNE   loop          ; repeat while R1 != 0
    STORE R2, 10        ; Mem[10] = 6
    HALT
```

---

## Simulation & Verification

### Prerequisites
- **Icarus Verilog** (`iverilog` and `vvp`, tested with 0.9.7)
- **Python 3** (tested with 3.12.9)

### Run the Full Suite

```bash
python run_tests.py
```

`run_tests.py` executes assembler unit tests, re-assembles `sample.asm` and `test_isa.asm`, compiles all RTL and testbenches with `iverilog -Wall -I include` from clean artifacts, and runs every self-checking testbench.

### Verified Test Results

| Test Suite | Coverage | Status |
|---|---|---|
| `assembler/test_assembler.py` | All 20 instructions, label resolution, error handling, CLI CWD independence | **PASS** |
| `tb/alu_tb.v` | All ALU ops, carry/overflow boundaries, zero/negative flags (28 checks) | **PASS** |
| `tb/register_file_tb.v` | Reset, `R0`–`R7` writes, 3-port reads, `write_enable` gating (17 checks) | **PASS** |
| `tb/decoder_tb.v` | R-type, I-type, J-type, and `HALT` field decoding (4 checks) | **PASS** |
| `tb/control_unit_tb.v` | All 20 opcodes, taken/not-taken branches, reserved opcodes (26 checks) | **PASS** |
| `tb/processor_tb.v` | `sample.asm` end-to-end execution, registers, `PC` freeze at `HALT` | **PASS** |
| `tb/processor_full_tb.v` | 42-cycle integrated program covering all 20 instructions, loops, memory, flags | **PASS** |

---

## Documentation

- [ISA Specification](docs/ISA.md) — Opcode table, instruction formats, flag timing, and design decisions.
- [Architecture Documentation](docs/architecture.md) — Module hierarchy, datapath details, and block diagram.
- [FPGA Integration Guide](docs/fpga.md) — `processor_top` debug interface and board-specific requirements.

---

## Current Limitations & Roadmap

- **Current Scope:** Single-cycle 8-bit CPU verified in RTL simulation; no pipelining, hazard/forwarding units, UART, or peripheral controllers are implemented.
- **FPGA Status:** `processor_top` exposes board-agnostic clock, reset, and debug observability ports (`dbg_pc`, `dbg_instruction`, `dbg_reg_val`, `dbg_flags`, `dbg_halted`). Target board selection, pin constraints (`.xdc`/`.qsf`/`.lpf`), vendor synthesis, and physical hardware validation remain future steps once target hardware is chosen.

---

## Author

**Naren Kishore G D**
