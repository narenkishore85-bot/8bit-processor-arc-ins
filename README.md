<p align="center">
  <img src="docs/assets/mnx8-logo.svg" alt="MNX-8 8-Bit Single-Cycle RISC Processor" width="640"/>
</p>

<p align="center">
  <a href="https://github.com/narenkishore85-bot/8bit-processor-arc-ins/actions/workflows/verify.yml">
    <img src="https://github.com/narenkishore85-bot/8bit-processor-arc-ins/actions/workflows/verify.yml/badge.svg" alt="MNX-8 Verification"/>
  </a>
</p>

**MNX-8** is a verified single-cycle 8-bit Harvard-architecture RISC processor implemented in synthesizable Verilog RTL, accompanied by an authoritative 20-instruction ISA specification, a two-pass Python assembler, and a self-checking Icarus Verilog verification suite.

The processor fetches 16-bit instructions from a 256-word instruction memory, decodes register/immediate/jump operands, executes arithmetic, logic, shift, compare, and memory operations across eight 8-bit general-purpose registers (`R0`–`R7`), updates synchronous status flags (`C`, `Z`, `N`, `V`), and supports conditional/unconditional branching.

---

## Architecture Specifications

| Property | Specification |
|---|---|
| **Architecture Class** | Single-cycle 8-bit Harvard RISC |
| **Data Width** | 8 bits |
| **Instruction Width** | 16 bits |
| **Instruction Set** | 20 instructions (`NOP` – `HALT`) |
| **General-Purpose Registers** | 8 × 8-bit (`R0`–`R7`) |
| **Program Counter** | 8-bit (0–255 instruction addresses) |
| **Status Flags** | `C` (Carry), `Z` (Zero), `N` (Negative), `V` (Overflow) |
| **Instruction Memory** | 256 × 16-bit (`$readmemh` initialized) |
| **Data Memory** | 256 × 8-bit (synchronous write, asynchronous read) |
| **HDL / Tooling** | Verilog-2001, Python 3, Icarus Verilog |

---

## Processor Datapath & Execution Flow

### Datapath Block Diagram

```mermaid
flowchart LR
    PC["PC (8-bit)"] --> IMEM["Instruction Memory (256x16)"]
    IMEM --> DEC["Decoder"]
    DEC -->|opcode| CU["Control Unit"]
    DEC -->|"rs1 / rd (STORE)"| RF["Register File (8x8)"]
    DEC -->|rs2| RF
    DEC -->|immediate| MUX_B["ALU Src Mux"]
    RF -->|reg_data1| ALU["8-bit ALU"]
    RF -->|reg_data2| MUX_B
    MUX_B --> ALU
    CU -->|alu_sel, alu_src| ALU
    ALU -->|C, Z, N, V| FLAGS["Flags Register"]
    FLAGS -->|C, Z, N| CU
    CU -->|pc_load, pc_enable| PC
    DEC -->|"jump_addr[7:0]"| PC
    RF -->|reg_data1| DMEM["Data Memory (256x8)"]
    DEC -->|immediate| DMEM
    CU -->|mem_write| DMEM
    DMEM -->|mem_data| WB["Write-Back Mux"]
    ALU -->|alu_result| WB
    DEC -->|immediate| WB
    WB -->|write_back_data| RF
```

### Single-Cycle Execution Flow

```mermaid
flowchart LR
    F["1. Fetch\nIMEM[PC]"] --> D["2. Decode & Control\nExtract fields + gen signals"]
    D --> E["3. Execute / Memory\nALU op or DMEM read"]
    E --> W["4. Clock Edge Update\nLatch RD, DMEM, Flags, PC"]
```

---

## Instruction Set Overview

All 20 instructions use a fixed 16-bit encoding with a 5-bit opcode (`[15:11]`):

| Category | Mnemonics | Format | Description |
|---|---|---|---|
| **Control** | `NOP`, `HALT` | — | No-op / freeze PC |
| **Arithmetic** | `ADD`, `SUB` | R-Type | `RD <- RS1 +/- RS2` (updates `C, Z, N, V`) |
| **Logic** | `AND`, `OR`, `XOR`, `NOT` | R-Type | Bitwise operations (updates `Z, N`) |
| **Shift** | `SHL`, `SHR` | R-Type | 1-bit logical shift (updates `C, Z, N`) |
| **Compare** | `CMP` | R-Type | `RS1 - RS2`, discards result, updates `C, Z, N, V` |
| **Data Move** | `LOADI`, `MOV` | I / R-Type | Load 8-bit immediate or copy `RS1 -> RD` |
| **Memory** | `LOAD`, `STORE` | I-Type | Read/write 256-byte data memory |
| **Branch / Jump** | `JMP`, `BEQ`, `BNE`, `BC`, `BN` | J-Type | Unconditional or flag-based 8-bit target jump |

For bit-level encodings, operand conventions, and flag timing rules, see the [Authoritative ISA Specification](docs/ISA.md).

---

## Repository Structure

```text
.
├── .github/workflows/verify.yml # GitHub Actions verification workflow
├── assembler/                 # Two-pass Python assembler, unit tests, and .asm programs
├── docs/
│   ├── assets/mnx8-logo.svg   # Project wordmark
│   ├── ISA.md                 # Authoritative 20-instruction ISA specification
│   ├── architecture.md        # Datapath, module hierarchy, and design decisions
│   └── fpga.md                # FPGA top-level interface & board requirements
├── include/                   # Shared Verilog headers (opcodes.vh, alu_ops.vh)
├── mem/                       # Assembled .mem hex files for instruction_memory
├── output/                    # Simulation build directory (.gitkeep tracked only)
├── source/                    # Synthesizable Verilog RTL
├── tb/                        # Self-checking Verilog unit and integration testbenches
└── run_tests.py               # Root-level automated verification runner
```

---

## Assembler Usage

The two-pass assembler (`assembler/assembler.py`) is independent of the working directory, supports labels for `JMP`, `BEQ`, `BNE`, `BC`, and `BN`, validates registers (`R0`–`R7`) and 8-bit ranges (`0`–`255`), and reports line-numbered errors.

### Assemble the Default Sample Program

```bash
python assembler/assembler.py
```

Given `assembler/sample.asm`:

```asm
    LOADI R1, 42
    MOV   R2, R1
    HALT
```

This generates `mem/program.mem`:

```text
592A
9220
9800
```

### Assemble a Custom Program

```bash
python assembler/assembler.py path/to/program.asm path/to/output.mem
```

---

## Simulation & Verification

### Prerequisites
- **Python 3** (tested on 3.12.9)
- **Icarus Verilog** (`iverilog` and `vvp`, tested on 0.9.7)

### Run the Full Suite

From the repository root:

```bash
python run_tests.py
```

`run_tests.py` runs the assembler unit tests, re-assembles `sample.asm` and `test_isa.asm`, compiles all RTL and testbenches with `iverilog -Wall -I include`, and runs every self-checking testbench.

### Verified Test Results

| Test Suite | Coverage | Result |
|---|---|---|
| `assembler/test_assembler.py` | All 20 instructions, labels, inline comments, error diagnostics, CLI | **PASS** |
| `tb/alu_tb.v` | All ALU ops, carry/overflow boundaries, zero/negative flags (28 checks) | **PASS** |
| `tb/register_file_tb.v` | Reset, R0–R7 writes, 3-port reads, `write_enable` gating (17 checks) | **PASS** |
| `tb/decoder_tb.v` | R-type, I-type, J-type, and HALT field extraction (4 checks) | **PASS** |
| `tb/control_unit_tb.v` | All 20 opcodes, taken/not-taken branches, reserved opcodes (26 checks) | **PASS** |
| `tb/processor_tb.v` | `sample.asm` execution, register values, PC at `HALT`, PC freeze | **PASS** |
| `tb/processor_full_tb.v` | 42-cycle program covering all 20 instructions, branches, loop, memory, flags | **PASS** |

---

## Documentation

- [ISA Specification (`docs/ISA.md`)](docs/ISA.md)
- [Architecture & RTL Reference (`docs/architecture.md`)](docs/architecture.md)
- [FPGA Preparation Guide (`docs/fpga.md`)](docs/fpga.md)

---

## Current Limitations & Roadmap

- **Current Scope:** Single-cycle execution only; no pipelining, forwarding, or peripheral interfaces (UART/FIFO) are implemented.
- **FPGA Status:** `processor_top` separates board-facing clock, reset, and debug observability ports (`dbg_pc`, `dbg_instruction`, `dbg_reg_val`, `dbg_flags`, `dbg_halted`) from `processor_core`. Vendor synthesis, pin constraints (`.xdc`/`.qsf`/`.lpf`), and physical FPGA validation remain pending target board selection (see [docs/fpga.md](docs/fpga.md)).
- **Planned Next Steps:**
  - Target an FPGA development board and add board-specific constraints and timing closure reports.
  - Explore multi-cycle or pipelined microarchitecture extensions on a separate development branch.
