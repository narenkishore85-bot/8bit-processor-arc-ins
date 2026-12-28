# MNX-8 Architecture Specification (Frozen v1.1)

**Architecture Status:** **FROZEN** — Multicycle 8-bit Harvard-architecture RISC CPU.  
**Authoritative ISA:** [ISA.md](ISA.md) (20 instructions, 16-bit fixed instruction width, frozen).

---

## 1. Overview & Design Principles

MNX-8 is a **synchronous multicycle 8-bit Harvard-architecture RISC processor** designed for deterministic RTL simulation, future FPGA synthesis, and discrete/breadboard hardware implementation.

- **Autonomous Execution:** Executes exclusively from the 256 × 16-bit Program ROM (`instruction_memory`) initialized via `$readmemh`. External inputs are strictly `clk` and synchronous active-high `reset` (plus read-only `dbg_*` observability outputs).
- **Clean Control/Datapath Separation:** A 7-state Mealy/Moore hybrid FSM (`control_unit`) generates all register, memory, mux, and PC control enables; no magic state comparisons exist inside the datapath (`processor_core`).
- **Harvard Memory Organization:** Separate 256 × 16-bit Program ROM and 256 × 8-bit Data RAM.

---

## 2. Multicycle Datapath Description

```mermaid
flowchart LR
    PC["PC (8-bit)"] --> IMEM["Program ROM (256x16)"]
    IMEM --> IR["Instruction Register (IR)"]
    IR --> DEC["Decoder"]
    DEC -->|opcode| CU["Multicycle Control FSM"]
    DEC -->|"rs1 / rd (STORE)"| RF["Register File (8x8)"]
    DEC -->|rs2| RF
    RF -->|reg_data1| REGA["Operand Reg A"]
    RF -->|reg_data2| REGB["Operand Reg B"]
    REGA --> ALU["8-bit ALU"]
    REGB --> MUX_B["ALU Src Mux"]
    DEC -->|immediate| MUX_B
    MUX_B --> ALU
    CU -->|alu_sel, alu_src| ALU
    ALU -->|C, Z, N, V| FLAGS["Flags Register"]
    FLAGS -->|C, Z, N| CU
    ALU -->|alu_result| ALUOUT["ALUOut Reg"]
    REGA -->|write_data| DMEM["Data RAM (256x8)"]
    DEC -->|immediate| DMEM
    CU -->|mem_write| DMEM
    DMEM -->|mem_data| MDR["MDR Reg"]
    ALUOUT --> WB["Write-Back Mux"]
    MDR --> WB
    CU -->|mem_to_reg| WB
    WB -->|write_back_data| RF
    CU -->|pc_load, pc_enable| PC
    DEC -->|"jump_addr[7:0]"| PC
```

### Architectural & Microarchitectural State Elements

| Element | Width | Module | Reset Value | Write Condition |
|---|---|---|---|---|
| `PC` | 8-bit | `pc` | `0x00` | `load` (`jump_addr[7:0]`) or `enable` (`PC + 1`) |
| `IR` | 16-bit | `instruction_register` | `0x0000` | `ir_write` (`STATE_FETCH`) |
| `R0`–`R7` | 8 × 8-bit | `register_file` | `0x00` | `reg_write` (`STATE_WRITEBACK`) |
| `C, Z, N, V` | 4-bit | `flags` | `0000` | `flags_load` (`STATE_EXECUTE` for ALU/CMP) |
| `reg_a`, `reg_b` | 2 × 8-bit | `processor_core` | `0x00` | `ab_write` (`STATE_DECODE`) |
| `alu_out` | 8-bit | `processor_core` | `0x00` | `alu_out_write` (`STATE_EXECUTE`) |
| `mdr` | 8-bit | `processor_core` | `0x00` | `mdr_write` (`STATE_MEMORY` on `LOAD`) |
| `state` | 3-bit | `control_unit` | `STATE_RESET (0)` | Every rising `clk` edge |

---

## 3. Control Unit FSM State Transition Diagram

```mermaid
stateDiagram-v2
    [*] --> RESET
    RESET --> FETCH: reset == 0
    FETCH --> DECODE: unconditional
    DECODE --> HALTED: opcode == HALT
    DECODE --> FETCH: opcode == NOP
    DECODE --> EXECUTE: all other opcodes
    EXECUTE --> WRITEBACK: ADD..SHR, LOADI, MOV
    EXECUTE --> MEMORY: LOAD, STORE
    EXECUTE --> FETCH: CMP, JMP, BEQ, BNE, BC, BN
    MEMORY --> WRITEBACK: opcode == LOAD
    MEMORY --> FETCH: opcode == STORE
    WRITEBACK --> FETCH: unconditional
    HALTED --> HALTED: reset == 0
    HALTED --> RESET: reset == 1
```

---

## 4. Cycle-by-Cycle Micro-Operation Sequence

Every instruction begins with `STATE_FETCH` and `STATE_DECODE`:
- **Cycle 1 (`FETCH`):** `IR <= IMEM[PC]` (`ir_write = 1`)
- **Cycle 2 (`DECODE`):** `A <= RF[read_addr1]`, `B <= RF[rs2]` (`ab_write = 1`); `opcode` evaluated for `NOP` / `HALT` early exit.

| Instruction(s) | Cycles | Cycle 1 (`FETCH`) | Cycle 2 (`DECODE`) | Cycle 3 (`EXECUTE`) | Cycle 4 (`MEMORY` / `WB`) | Cycle 5 (`WRITEBACK`) |
|---|---|---|---|---|---|---|
| `NOP` | 2 | `IR <= IMEM[PC]` | `PC <= PC + 1` | — | — | — |
| `HALT` | 2 | `IR <= IMEM[PC]` | Next state -> `HALTED` | *(stays `HALTED`, `PC` frozen)* | — | — |
| `ADD`, `SUB`, `AND`, `OR`, `XOR`, `NOT`, `SHL`, `SHR` | 4 | `IR <= IMEM[PC]` | `A <= RF[rs1]`, `B <= RF[rs2]` | `ALUOut <= A op B`, `Flags <= C,Z,N,V` | `RF[rd] <= ALUOut`, `PC <= PC + 1` | — |
| `LOADI` | 4 | `IR <= IMEM[PC]` | `A <= RF[rs1]`, `B <= RF[rs2]` | `ALUOut <= imm` (`alu_src=1`, `PASSB`) | `RF[rd] <= ALUOut`, `PC <= PC + 1` | — |
| `MOV` | 4 | `IR <= IMEM[PC]` | `A <= RF[rs1]`, `B <= RF[rs2]` | `ALUOut <= A` (`PASSA`) | `RF[rd] <= ALUOut`, `PC <= PC + 1` | — |
| `CMP` | 3 | `IR <= IMEM[PC]` | `A <= RF[rs1]`, `B <= RF[rs2]` | `Flags <= cmp(A, B)`, `PC <= PC + 1` | — | — |
| `JMP` | 3 | `IR <= IMEM[PC]` | `A <= RF[rs1]`, `B <= RF[rs2]` | `PC <= jump_addr[7:0]` | — | — |
| `BEQ`, `BNE`, `BC`, `BN` | 3 | `IR <= IMEM[PC]` | `A <= RF[rs1]`, `B <= RF[rs2]` | If cond: `PC <= jump_addr[7:0]`, else `PC <= PC + 1` | — | — |
| `STORE` | 4 | `IR <= IMEM[PC]` | `A <= RF[rd]`, `B <= RF[rs2]` | *(addr = `immediate`)* | `DMEM[imm] <= A`, `PC <= PC + 1` | — |
| `LOAD` | 5 | `IR <= IMEM[PC]` | `A <= RF[rs1]`, `B <= RF[rs2]` | *(addr = `immediate`)* | `MDR <= DMEM[imm]` | `RF[rd] <= MDR`, `PC <= PC + 1` |

---

## 5. Complete Control-Signal Table

All unspecified signals default to `0` (`alu_sel` defaults to `ALU_ADD` = `4'b0000`).

| State | Condition / Opcode | `ir_write` | `ab_write` | `alu_out_write` | `mdr_write` | `reg_write` | `mem_to_reg` | `mem_read` | `mem_write` | `flags_load` | `pc_load` | `pc_enable` | `alu_src` | `alu_sel` | `halted` | Next State |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| `RESET (0)` | `reset == 0` | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | `ADD` | 0 | `FETCH` |
| `FETCH (1)` | Any | **1** | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | `ADD` | 0 | `DECODE` |
| `DECODE (2)` | `HALT` | 0 | **1** | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | `ADD` | 0 | `HALTED` |
| `DECODE (2)` | `NOP` | 0 | **1** | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | **1** | 0 | `ADD` | 0 | `FETCH` |
| `DECODE (2)` | All others | 0 | **1** | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | `ADD` | 0 | `EXECUTE` |
| `EXECUTE (3)` | `ADD`–`SHR` | 0 | 0 | **1** | 0 | 0 | 0 | 0 | 0 | **1** | 0 | 0 | 0 | `op` | 0 | `WRITEBACK` |
| `EXECUTE (3)` | `LOADI` | 0 | 0 | **1** | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | **1** | `PASSB` | 0 | `WRITEBACK` |
| `EXECUTE (3)` | `MOV` | 0 | 0 | **1** | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | `PASSA` | 0 | `WRITEBACK` |
| `EXECUTE (3)` | `CMP` | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | **1** | 0 | **1** | 0 | `CMP` | 0 | `FETCH` |
| `EXECUTE (3)` | `LOAD`, `STORE` | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | `ADD` | 0 | `MEMORY` |
| `EXECUTE (3)` | `JMP` | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | **1** | 0 | 0 | `ADD` | 0 | `FETCH` |
| `EXECUTE (3)` | `BEQ/BNE/BC/BN` (T) | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | **1** | 0 | 0 | `ADD` | 0 | `FETCH` |
| `EXECUTE (3)` | `BEQ/BNE/BC/BN` (NT) | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | **1** | 0 | `ADD` | 0 | `FETCH` |
| `MEMORY (4)` | `LOAD` | 0 | 0 | 0 | **1** | 0 | 0 | **1** | 0 | 0 | 0 | 0 | 0 | `ADD` | 0 | `WRITEBACK` |
| `MEMORY (4)` | `STORE` | 0 | 0 | 0 | 0 | 0 | 0 | 0 | **1** | 0 | 0 | **1** | 0 | `ADD` | 0 | `FETCH` |
| `WRITEBACK (5)` | `LOAD` | 0 | 0 | 0 | 0 | **1** | **1** | 0 | 0 | 0 | 0 | **1** | 0 | `ADD` | 0 | `FETCH` |
| `WRITEBACK (5)` | `ADD`–`SHR`, `LOADI`, `MOV` | 0 | 0 | 0 | 0 | **1** | 0 | 0 | 0 | 0 | 0 | **1** | 0 | `ADD` | 0 | `FETCH` |
| `HALTED (6)` | Any | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | `ADD` | **1** | `HALTED` |

---

## 6. RTL Module Reference

| Module | File | Responsibility |
|---|---|---|
| `processor_top` | [source/processor_top.v](../source/processor_top.v) | Top-level wrapper exposing `clk`, `reset`, and read-only `dbg_*` observability ports |
| `processor_core` | [source/processor_core.v](../source/processor_core.v) | Integrates datapath, inter-stage registers (`A`, `B`, `ALUOut`, `MDR`), and control FSM |
| `pc` | [source/pc.v](../source/pc.v) | 8-bit synchronous PC (`reset` -> 0, `load` -> target, `enable` -> `pc + 1`) |
| `instruction_memory` | [source/instruction_memory.v](../source/instruction_memory.v) | 256 × 16-bit Program ROM initialized via `$readmemh(MEM_FILE, memory)` |
| `instruction_register` | [source/instruction_register.v](../source/instruction_register.v) | 16-bit synchronous Instruction Register (`IR`) updated when `ir_write` is asserted |
| `decoder` | [source/decoder.v](../source/decoder.v) | Combinational extraction of `opcode`, `rd`, `rs1`, `rs2`, `immediate`, and `jump_addr` |
| `control_unit` | [source/control_unit.v](../source/control_unit.v) | 7-state synchronous multicycle FSM generating all internal datapath/memory control signals |
| `register_file` | [source/register_file.v](../source/register_file.v) | 8 × 8-bit registers with sync reset/write, 2 datapath read ports, 1 debug read port |
| `alu` | [source/alu.v](../source/alu.v) | 8-bit arithmetic, logic, shift, compare, and pass-through operations + `C, V, Z, N` |
| `flags` | [source/flags.v](../source/flags.v) | Synchronous `C, Z, N, V` status register updated when `flags_load` is asserted |
| `data_memory` | [source/data_memory.v](../source/data_memory.v) | 256 × 8-bit Data RAM with synchronous write (`we`) and asynchronous read |
