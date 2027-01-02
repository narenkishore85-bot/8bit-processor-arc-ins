<p align="center">
  <img src="docs/assets/mnx8-logo.svg" alt="MNX-8 8-Bit Single-Cycle RISC Processor" width="640"/>
</p>

<p align="center">
  <a href="https://github.com/narenkishore85-bot/8bit-processor-arc-ins/actions/workflows/verify.yml">
    <img src="https://github.com/narenkishore85-bot/8bit-processor-arc-ins/actions/workflows/verify.yml/badge.svg" alt="MNX-8 Verification"/>
  </a>
</p>

**MNX-8** is a verified **synchronous multicycle 8-bit Harvard-architecture RISC processor** implemented in synthesizable Verilog RTL, accompanied by an authoritative 20-instruction ISA specification, a two-pass Python assembler, and a self-checking Icarus Verilog verification suite.

The processor fetches 16-bit instructions from a 256-word program ROM into an Instruction Register (`IR`), decodes register/immediate/jump operands, sequences operations through a 7-state control FSM (`RESET`, `FETCH`, `DECODE`, `EXECUTE`, `MEMORY`, `WRITEBACK`, `HALTED`) across eight 8-bit general-purpose registers (`R0`–`R7`), updates synchronous status flags (`C`, `Z`, `N`, `V`), and supports conditional/unconditional branching.

---

## Architecture Specifications

| Property | Specification |
|---|---|
| **Architecture Class** | Synchronous multicycle 8-bit Harvard RISC (2–5 cycles/instruction) |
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

### Multicycle Execution Flow

```mermaid
flowchart LR
    R["RESET"] --> F["FETCH\nIR <= IMEM[PC]"]
    F --> D["DECODE\nDecode IR, latch A/B"]
    D -->|HALT| H["HALTED\nFreeze state"]
    D -->|NOP| F
    D -->|Other| E["EXECUTE\nALU / Branch / Addr"]
    E -->|CMP, Branch| F
    E -->|LOAD, STORE| M["MEMORY\nMDR <= DMEM / Write"]
    E -->|ALU, LDI, MOV| W["WRITEBACK\nRD <= ALUOut"]
    M -->|STORE| F
    M -->|LOAD| W
    W --> F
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

### Demonstration Programs (`assembler/demos/`)

Six self-contained machine-code demonstration programs are included and automatically assembled into `mem/demos/`:

| Program | Assembly Source | Machine Code | Description & Expected Result |
|---|---|---|---|
| **Addition** | [demo_add.asm](assembler/demos/demo_add.asm) | `mem/demos/demo_add.mem` | `15 + 27 = 42` (`R2`, `Mem[0]`) and `200 + 100 = 44` (`R5`, `Mem[1]`, `C=1`) |
| **Subtraction** | [demo_sub.asm](assembler/demos/demo_sub.asm) | `mem/demos/demo_sub.mem` | `50 - 18 = 32` (`R2`, `Mem[0]`) and `10 - 15 = 251` (`R5`, `Mem[1]`, `N=1`) |
| **Array Summation** | [demo_array_sum.asm](assembler/demos/demo_array_sum.asm) | `mem/demos/demo_array_sum.mem` | Stores `[10, 20, 30, 40, 50]` to `Mem[0..4]`, loads & sums to `150` (`R2`, `Mem[5]`) |
| **Fibonacci** | [demo_fibonacci.asm](assembler/demos/demo_fibonacci.asm) | `mem/demos/demo_fibonacci.mem` | Iterative loop computing `F(10) = 55` (`R1`, `Mem[0]`) and `F(9) = 34` (`R0`, `Mem[1]`) |
| **Factorial** | [demo_factorial.asm](assembler/demos/demo_factorial.asm) | `mem/demos/demo_factorial.mem` | Nested iterative multiplication computing `5! = 120` (`R0`, `Mem[0]`) |
| **Branch & Loop** | [demo_branch_loop.asm](assembler/demos/demo_branch_loop.asm) | `mem/demos/demo_branch_loop.mem` | Countdown sum `1..5 = 15` (`R2`, `Mem[0]`) and `BEQ`/`BNE`/`BC`/`BN`/`JMP` checks (`R7=1`) |

---

## Interactive Program Execution

To run your own assembly programs on the MNX-8 RTL independently of the automated verification suite:

1. Edit `assembler/sample.asm`.
2. Assemble it into `mem/program.mem`:
   ```bash
   python assembler/assembler.py
   ```
3. Run the program on the processor RTL:
   ```bash
   python run_program.py
   ```

`run_program.py` compiles `tb/run_program_tb.v` with the processor RTL, executes `mem/program.mem` until `HALT` (or `--max-cycles`, default `1000`), and prints the execution status, executed cycles, `PC`, flags (`C`, `Z`, `N`, `V`), and registers `R0`–`R7`.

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
| `tb/control_unit_tb.v` | 7-state multicycle FSM, all 20 opcodes, taken/not-taken branches, HALT, reset (196 checks) | **PASS** |
| `tb/processor_tb.v` | `sample.asm` execution, register values, PC at `HALT`, PC freeze | **PASS** |
| `tb/processor_full_tb.v` | 153-cycle program covering all 20 instructions, branches, loop, memory, flags, reset | **PASS** |
| `tb/demo_programs_tb.v` | All 6 demonstration programs (add, sub, array sum, Fibonacci, factorial, branch/loop) + reset | **PASS** |
| `tb/corner_case_tb.v` | Boundary values, overflow/underflow, same src/dst, RAM `[0]`/`[255]`, cycle-level FSM protocol (20 checks) | **PASS** |
| `cosim_tb` (directed + random) | Bit-for-bit RTL vs. Python reference model (`test_isa`, `corner_cases`, `fibonacci`, `factorial`, seeds `101, 202, 303, 404, 505`) | **PASS** |

Waveforms are exported to `output/processor_full_tb.vcd` and `output/demo_programs_tb.vcd` for inspection in GTKWave.

---

## Documentation

- [ISA Specification (`docs/ISA.md`)](docs/ISA.md)
- [Architecture & RTL Reference (`docs/architecture.md`)](docs/architecture.md)
- [Phase 1 RTL Audit Report (`docs/rtl_audit.md`)](docs/rtl_audit.md)
- [Verification Plan & Coverage Report (`docs/verification_plan.md`)](docs/verification_plan.md)
- [Generic Synthesis Report (`docs/synthesis_report.md`)](docs/synthesis_report.md)
- [Gate-Level Verification Report (`docs/gate_level_verification.md`)](docs/gate_level_verification.md)
- [SKY130 ASIC Technology Mapping Guide (`docs/asic_sky130.md`)](docs/asic_sky130.md)
- [SKY130 Pre-Layout STA Guide (`docs/sta_sky130.md`)](docs/sta_sky130.md)
- [SKY130 ASIC Constraints Specification (`docs/asic_constraints.md`)](docs/asic_constraints.md)
- [SKY130 Sequential STA Readiness (`docs/sta_readiness.md`)](docs/sta_readiness.md)
- [Native Windows Physical Design Toolchain Audit (`docs/physical_design_toolchain_audit.md`)](docs/physical_design_toolchain_audit.md)
- [Zero-Cost Remote ASIC Flow Feasibility (`docs/remote_asic_flow_feasibility.md`)](docs/remote_asic_flow_feasibility.md)
- [GitHub Actions SKY130 STA Pilot (`docs/remote_sta_pilot.md`)](docs/remote_sta_pilot.md)
- [SKY130 Pre-Layout Power Estimation (`docs/power_sky130.md`)](docs/power_sky130.md)
- [OpenROAD Global Routing & Congestion (`docs/OPENROAD_GLOBAL_ROUTING.md`)](docs/OPENROAD_GLOBAL_ROUTING.md)
- [OpenROAD Detailed Routing (`docs/OPENROAD_DETAILED_ROUTING.md`)](docs/OPENROAD_DETAILED_ROUTING.md)
- [OpenROAD OpenRCX Parasitic Extraction (`docs/OPENROAD_PARASITIC_EXTRACTION.md`)](docs/OPENROAD_PARASITIC_EXTRACTION.md)
- [OpenROAD Post-Route STA (`docs/OPENROAD_POST_ROUTE_STA.md`)](docs/OPENROAD_POST_ROUTE_STA.md)
- [OpenROAD Post-Route Electrical Repair (`docs/OPENROAD_ELECTRICAL_REPAIR.md`)](docs/OPENROAD_ELECTRICAL_REPAIR.md)
- [OpenROAD ASIC Signoff Validation (`docs/OPENROAD_SIGNOFF_VALIDATION.md`)](docs/OPENROAD_SIGNOFF_VALIDATION.md)
- [SKY130 HD GDSII Layout Generation (`docs/GDSII_GENERATION.md`)](docs/GDSII_GENERATION.md)
- [SKY130 HD Physical Verification — DRC & LVS (`docs/PHYSICAL_VERIFICATION.md`)](docs/PHYSICAL_VERIFICATION.md)
- [FPGA Preparation Guide (`docs/fpga.md`)](docs/fpga.md)

---

## Generic Synthesis (Yosys + ABC)

Reproducible generic gate-level synthesis targeting `processor_top` (`Yosys 0.72+141` + `ABC`, `cmos2` generic cells) is configured in [synthesis/synth_mnx8.ys](synthesis/synth_mnx8.ys) and [synthesis/run_synthesis.py](synthesis/run_synthesis.py):

```bash
python synthesis/run_synthesis.py
```

- **Pre-Flatten Hierarchical Total:** `10,788` generic cells (`8,613` combinational, `2,175` sequential FFs across `data_memory`, `register_file`, `alu`, `control_unit`, `processor_core`, `pc`, `instruction_register`, `instruction_memory`, and `flags`).
- **Flattened Cross-Program Range:** `1,619` cells (`157` FFs) for `program.mem` (RAM pruned) up to `11,050`–`11,081` cells (`2,175` FFs) for full-ISA / RAM-exercising programs (`test_isa`, `corner_cases`).
- **Gate-Level Equivalence:**
  ```bash
  python verification/run_gate_level.py
  ```
- **SKY130 HD ASIC Mapping & Gate-Level Verification (`mem/test_isa.mem`):** `4,925` mapped `sky130_fd_sc_hd__*` cells (`2,750` combinational, `2,175` sequential FFs, `0` unmapped, `0` `lpflow_*` via `asic/dont_use.txt`), `82,241.38` $\mu\text{m}^2$ pre-P&R standard-cell area, and **PASS** on post-mapping gate-level vs. RTL verification (`python verification/run_sky130_gate_level.py`).
- **SKY130 Pre-Layout Timing (`abc stime -p`):** Worst combinational path delay **`21.98 ns`** (`21,982.65 ps`, `WireLoad = "none"`, dominated by `516`-fanout `nor2b_1` on FF-based `data_memory` write-enable decode) via `python asic/run_sky130_abc_timing.py`. Full OpenSTA setup/hold scripts (`100 ns` SDC) are prepared in `asic/sta_sky130.tcl`.
  See [docs/synthesis_report.md](docs/synthesis_report.md), [docs/gate_level_verification.md](docs/gate_level_verification.md), [docs/asic_sky130.md](docs/asic_sky130.md), and [docs/sta_sky130.md](docs/sta_sky130.md) for full details and limitations.

---

## Current Limitations & Roadmap

- **Current Scope:** Synchronous multicycle execution (2–5 cycles/instruction); no pipelining, interrupts, forwarding, or peripheral interfaces (UART/FIFO) are implemented.
- **FPGA Status:** `processor_top` separates board-facing clock, reset, and read-only debug observability ports (`dbg_pc`, `dbg_instruction`, `dbg_reg_val`, `dbg_flags`, `dbg_halted`, `dbg_state`) from `processor_core`. Vendor synthesis, pin constraints (`.xdc`/`.qsf`/`.lpf`), and physical FPGA validation remain pending target board selection (see [docs/fpga.md](docs/fpga.md)).
- **Planned Next Steps:**
  - Target an FPGA development board and add board-specific constraints and timing closure reports.
  - Evaluate synchronous-read BRAM inference for `instruction_memory` and `data_memory`, or explore pipelined microarchitecture extensions on a separate development branch.
