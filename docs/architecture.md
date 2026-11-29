# MNX-8 Architecture Documentation

## 1. Overview

MNX-8 is a **single-cycle 8-bit Harvard-architecture RISC processor** with 16-bit instruction words, an 8-bit program counter, eight 8-bit general-purpose registers (`R0`–`R7`), and a 20-instruction ISA.

See [ISA.md](ISA.md) for the authoritative instruction-set specification.

---

## 2. Module Hierarchy

```text
processor_top (FPGA-facing wrapper)
└── processor_core (internal CPU core)
    ├── pc                 (8-bit Program Counter)
    ├── instruction_memory (256 × 16-bit ROM/RAM, $readmemh init)
    ├── decoder            (Combinational instruction field extraction)
    ├── control_unit       (Combinational opcode + flag decode)
    ├── register_file      (8 × 8-bit registers, 2 datapath + 1 debug read port)
    ├── alu                (8-bit ALU + C/V/Z/N generation)
    ├── flags              (Synchronous C/Z/N/V register)
    └── data_memory        (256 × 8-bit synchronous-write, async-read RAM)
```

---

## 3. Datapath Block Diagram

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
    CTRL -->|reg_write / mem_write / mem_read / flags_load / alu_sel / alu_src| WB

    DMEM -->|mem_data| WB
    WB -->|write_back_data| RF
```

---

## 4. Datapath & Control Summary

- **PC (`source/pc.v`):** 8-bit synchronous register. Priority: `reset` → `0x00`, `load` → `jump_addr[7:0]`, `enable` → `pc + 1`. On `HALT`, both `enable` and `load` are `0`, freezing `PC`.
- **Instruction Memory (`source/instruction_memory.v`):** 256 × 16-bit array initialized to `16'h0000` (NOP) and loaded via `$readmemh(MEM_FILE, memory)`. Combinational read (`assign instruction = memory[address]`).
- **Decoder (`source/decoder.v`):** Extracts `opcode` `[15:11]`, `rd` `[10:8]`, `rs1` `[7:5]`, `rs2` `[4:2]`, `immediate` `[7:0]`, and `jump_addr` `[10:0]`.
- **Control Unit (`source/control_unit.v`):** Decodes all 20 ISA opcodes and conditional branch flags (`zero`, `carry`, `negative`). Reserved opcodes (`5'h14`–`5'h1F`) default to safe NOP behavior (`pc_enable = 1`, no register/memory/flag writes).
- **Register File (`source/register_file.v`):** 8 × 8-bit registers with synchronous active-high reset and synchronous write (`write_enable`). Two combinational datapath read ports (`read_addr1`, `read_addr2`) plus one combinational debug read port (`dbg_addr`).
  - For `OP_STORE`, `processor_core` routes `rd` (`instruction[10:8]`) to `read_addr1` so the stored register is read onto `reg_data1`.
  - For `OP_MOV`, `read_addr1` uses `rs1` (`instruction[7:5]`) and the ALU executes `ALU_PASSA`.
- **ALU (`source/alu.v`):** Supports `ADD`, `SUB`, `INC`, `DEC`, `AND`, `OR`, `XOR`, `NOT`, `SHL`, `SHR`, `PASSA`, `PASSB`, and `CMP`. Computes 8-bit `Result` and `Carry`, `Overflow`, `Zero`, `Negative`.
- **Flags (`source/flags.v`):** Synchronous register capturing `carry`, `zero`, `negative`, `overflow` on `posedge clk` when `flags_load` is asserted (`ADD`, `SUB`, `AND`, `OR`, `XOR`, `NOT`, `SHL`, `SHR`, `CMP`). Because flags update on the clock edge, branches evaluate the flags latched by the preceding flag-updating instruction.
- **Data Memory (`source/data_memory.v`):** 256 × 8-bit memory with synchronous write (`we`) and asynchronous read (`read_data = memory[address]`).
- **Write-back Mux (`processor_core.v`):**
  - `mem_read` (`LOAD`) → `mem_data`
  - `alu_src` (`LOADI`) → `immediate`
  - Otherwise (`ADD`–`SHR`, `MOV`) → `alu_result`

---

## 5. Resolved Design Decisions

1. **Branch/Jump Naming:** Standardized on `BEQ`, `BNE`, `BC`, `BN` across RTL, ISA, and assembler; removed legacy `JZ`/`JNZ`/`JC`/`JNC` aliases.
2. **Jump Target Width:** `PC` is 8 bits; `processor_core` uses `jump_addr[7:0]`. The assembler validates that all jump/branch targets are in `0..255`.
3. **Header Path Resolution:** Consolidated opcode/ALU definitions in `include/opcodes.vh` and `include/alu_ops.vh`, included with `-I include`. Removed empty `source/opcodes.vh` and empty pipeline placeholder files.
4. **FPGA Observability:** Separated `processor_core` from `processor_top` and added `dbg_reg_sel`, `dbg_pc`, `dbg_instruction`, `dbg_reg_val`, `dbg_flags`, and `dbg_halted`.
