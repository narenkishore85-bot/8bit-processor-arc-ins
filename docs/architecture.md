# MNX-8 Architecture Documentation

## 1. Overview

MNX-8 is a **single-cycle 8-bit Harvard-architecture RISC processor** with 16-bit instruction words, an 8-bit program counter, eight 8-bit general-purpose registers (`R0`–`R7`), and a 20-instruction ISA.

See [ISA.md](ISA.md) for the authoritative instruction-set specification.

---

## 2. Module Hierarchy & Datapath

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

---

## 3. RTL Module Reference

| Module | File | Responsibility |
|---|---|---|
| `processor_top` | [source/processor_top.v](../source/processor_top.v) | FPGA-facing top wrapper exposing `clk`, `reset`, and `dbg_*` observability ports |
| `processor_core` | [source/processor_core.v](../source/processor_core.v) | Integrates all datapath and control submodules |
| `pc` | [source/pc.v](../source/pc.v) | 8-bit synchronous PC (`reset` -> 0, `load` -> target, `enable` -> `pc + 1`) |
| `instruction_memory` | [source/instruction_memory.v](../source/instruction_memory.v) | 256 x 16-bit memory initialized via `$readmemh(MEM_FILE, memory)` with combinational read |
| `decoder` | [source/decoder.v](../source/decoder.v) | Extracts `opcode`, `rd`, `rs1`, `rs2`, `immediate`, and `jump_addr` |
| `control_unit` | [source/control_unit.v](../source/control_unit.v) | Decodes all 20 opcodes and branch flags (`zero`, `carry`, `negative`) |
| `register_file` | [source/register_file.v](../source/register_file.v) | 8 x 8-bit registers with sync reset/write, 2 datapath read ports, 1 debug read port |
| `alu` | [source/alu.v](../source/alu.v) | 8-bit arithmetic, logic, shift, compare, and pass-through operations + C/V/Z/N flags |
| `flags` | [source/flags.v](../source/flags.v) | Synchronous C, Z, N, V status register updated when `flags_load` is asserted |
| `data_memory` | [source/data_memory.v](../source/data_memory.v) | 256 x 8-bit memory with synchronous write (`we`) and asynchronous read |

---

## 4. Key Datapath Details

- **Register-file read addressing:** `read_addr1` is `(opcode == OP_STORE) ? rd : rs1`. This allows `STORE RS, addr` to read its source register from bits `[10:8]` while `MOV RD, RS` reads `RS` from `rs1` (`[7:5]`) via `ALU_PASSA`.
- **Write-back selection:**
  - `mem_read` (`LOAD`) -> `mem_data`
  - `alu_src` (`LOADI`) -> `immediate`
  - Otherwise (`ADD`–`SHR`, `MOV`) -> `alu_result`
- **Flag timing:** Flags are latched on the rising clock edge when `flags_load` is high (`ADD`, `SUB`, `AND`, `OR`, `XOR`, `NOT`, `SHL`, `SHR`, `CMP`). Conditional branches (`BEQ`, `BNE`, `BC`, `BN`) evaluate the latched flags from the preceding flag-updating instruction.

---

## 5. Resolved Design Decisions

1. **Branch/Jump Naming:** Standardized on `BEQ`, `BNE`, `BC`, `BN` across RTL, ISA, and assembler; removed legacy `JZ`/`JNZ`/`JC`/`JNC` aliases.
2. **Jump Target Width:** `PC` is 8 bits; `processor_core` loads `jump_addr[7:0]`. The assembler enforces 8-bit targets (`0`–`255`).
3. **Header Path Resolution:** Consolidated opcode and ALU definitions in `include/opcodes.vh` and `include/alu_ops.vh`, compiled with `-I include`. Removed empty placeholder files.
4. **FPGA Observability:** Separated `processor_core` from `processor_top` and added `dbg_reg_sel`, `dbg_pc`, `dbg_instruction`, `dbg_reg_val`, `dbg_flags`, and `dbg_halted`.
