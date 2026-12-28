# MNX-8 Phase 1 RTL Audit Report

**Audit Scope:** All synthesizable RTL in `source/*.v` and `include/*.vh`  
**Audit Standard:** Verilog-2001 synthesizability, latch/loop/driver safety, reset determinism, and breadboard/FPGA readiness.

---

## 1. Module-by-Module Audit Summary

| Module | Latches | Multiple Drivers | Reset Behavior | Comb. Loops | Unsafe Writes | PC Updates | Synthesizable | Status |
|---|---|---|---|---|---|---|---|---|
| `processor_top.v` | None | None | Passes sync `reset` | None | None | N/A | Yes | **PASS** |
| `processor_core.v` | None | None | Sync reset on `A, B, ALUOut, MDR` | None | None | Controlled by FSM | Yes | **PASS** *(fixed)* |
| `control_unit.v` | None | None | Sync reset to `STATE_RESET` | None | None | Mutual-excl. `pc_load`/`pc_enable` | Yes | **PASS** *(fixed)* |
| `alu.v` | None | None | Combinational | None | N/A | N/A | Yes | **PASS** |
| `register_file.v` | None | None | Sync reset `R0`–`R7` to `0` | None | `write_enable` only in `WRITEBACK` | N/A | Yes | **PASS** |
| `pc.v` | None | None | Sync reset to `0x00` | None | N/A | Sync `load` > `enable` | Yes | **PASS** |
| `instruction_register.v` | None | None | Sync reset to `0x0000` | None | `ir_write` only in `FETCH` | N/A | Yes | **PASS** |
| `decoder.v` | None | None | Combinational | None | N/A | N/A | Yes | **PASS** |
| `flags.v` | None | None | Sync reset to `4'b0000` | None | `flags_load` only in `EXECUTE` | N/A | Yes | **PASS** |
| `instruction_memory.v` | None | None | `$readmemh` ROM init | None | Read-only | N/A | Yes (ROM) | **PASS** *(notes below)* |
| `data_memory.v` | None | None | `initial` zeroing | None | `we` only in `MEMORY` (`STORE`) | N/A | Yes (dist. RAM) | **PASS** *(notes below)* |

---

## 2. Issues Discovered & Fixes Implemented

### Issue 1: Hardcoded FSM State Comparison in Datapath (`processor_core.v`)
- **Finding:** `processor_core.v` previously gated `reg_a` and `reg_b` with `if (fsm_state == 3'd2) // STATE_DECODE`, coupling the datapath to a hardcoded state encoding rather than a control signal from `control_unit.v`.
- **Fix:** Added explicit `ab_write` output to `control_unit.v` (asserted exclusively in `STATE_DECODE`) and replaced `if (fsm_state == 3'd2)` in `processor_core.v` with `if (ab_write)`. Updated `control_unit_tb.v` to verify `ab_write` across all instructions.

---

## 3. Observations & Known Limitations (Preserved Intentionally)

1. **`instruction_memory.v` unused `clk` port & combinational read:** `clk` is present on the module interface for future synchronous-read ROM/BRAM migration; current read is combinational (`assign instruction = memory[address]`).
2. **`data_memory.v` combinational read & `initial` block:** `data_memory` uses synchronous write and combinational read (standard for distributed RAM / async-read SRAM). The `initial` zero-fill is valid for simulation and FPGA BRAM/LUTRAM initialization, but discrete SRAM on a breadboard will power up with arbitrary contents until written by software.
3. **`control_unit.v` `mem_read` signal:** `mem_read` is generated in `STATE_MEMORY` for `OP_LOAD` and wired in `processor_core.v`, though `data_memory` does not currently gate reads with it; preserved for future synchronous/bus-mapped RAM.
4. **`alu.v` unused `ALU_INC` / `ALU_DEC` opcodes:** Retained in `include/alu_ops.vh` and `alu.v` because `alu_tb.v` tests them directly; no ISA opcode selects them.
5. **No hardware/FPGA synthesis run yet:** All verification is behavioral RTL simulation via Icarus Verilog (`iverilog -Wall` + `vvp`). Physical FPGA/breadboard timing closure has not been performed.
