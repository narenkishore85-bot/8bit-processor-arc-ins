# MNX-8 Gate-Level Verification Report

## 1. Purpose & Flow

Gate-level functional verification validates that the Yosys + ABC synthesized netlist matches the golden RTL (`source/*.v`) in zero-delay functional simulation across the complete 20-instruction ISA.

- **Simulator:** Icarus Verilog (`iverilog 0.9.7` + `vvp`).
- **Cell Models:** Yosys `write_verilog -noattr` emits pure behavioral Verilog-2001 (`assign` logic + `always @(posedge clk)` flip-flops), requiring no external standard-cell library.
- **Baseline Netlist:** `synthesis/output/mnx8_synth.v` (`mem/program.mem`, verified without modifying baseline artifacts).
- **Extended Isolated Netlists:** Because `MEM_FILE` is baked into `instruction_memory` at synthesis time, [verification/run_gate_level.py](../verification/run_gate_level.py) synthesizes isolated per-program netlists under `synthesis/output/ext/<program>/netlist.v` using `chparam -set MEM_FILE "..." processor_top` (without overwriting `mem/program.mem` or `synthesis/output/mnx8_synth.v`).
- **Equivalence Checks:** Compares RTL (`tb/cosim_tb.v`) vs. Gate-Level (`tb/gate_level_tb.v`) across `HALTED`, `CYCLES`, `PC`, `FLAGS`, `R0`–`R7`, HALT stability, and post-HALT reset recovery. Failing netlists, Yosys logs, and `.vcd` waveforms are preserved for debugging.

---

## 2. Extended 20-Instruction Coverage Matrix

| Program | Instructions / Features Covered |
|---|---|
| `baseline_program` (`mem/program.mem`) | `LOADI`, `MOV`, `HALT`, PC, reset |
| `test_isa` (`mem/test_isa.mem`) | All **20 ISA instructions** (`NOP`, `ADD`, `SUB`, `AND`, `OR`, `XOR`, `NOT`, `SHL`, `SHR`, `LOAD`, `STORE`, `LOADI`, `CMP`, `JMP`, `BEQ`, `BNE`, `BC`, `BN`, `MOV`, `HALT`), taken & not-taken branches, loop, RAM read-back |
| `corner_cases` (`mem/corner_cases.mem`) | `0x00`, `0x01`, `0x7F`, `0x80`, `0xFE`, `0xFF`, signed overflow, subtraction underflow, same src/dst register, RAM `[0]`/`[255]` boundaries, back-to-back dependencies |
| `demo_fibonacci` (`mem/demos/demo_fibonacci.mem`) | Iterative loop (`F(10)=55`, `F(9)=34`), `MOV`/`ADD`/`SUB`/`BNE`/`STORE` |
| `demo_factorial` (`mem/demos/demo_factorial.mem`) | Nested loop iterative multiplication (`5!=120`) |
| `demo_branch_loop` (`mem/demos/demo_branch_loop.mem`) | Countdown loop + `BEQ`/`BNE`/`BC`/`BN`/`JMP` |

---

## 3. Commands to Reproduce

Run full baseline + extended 20-instruction gate-level verification (requires `yosys`, `iverilog`, `vvp` on `PATH`):

```bash
python verification/run_gate_level.py
```

Run baseline netlist check only:

```bash
python verification/run_gate_level.py --baseline-only
```

---

## 4. Root Cause & Fix (Phase 4.1)

- **Root Cause:** In `source/instruction_memory.v`, a `for`-loop zeroing `memory[0..255]` before `$readmemh(MEM_FILE, memory)` in the same `initial` block created 256 procedural `$memwr` entries in Yosys, causing `MEMORY_MAP` + `OPT_EXPR` to collapse `instruction_memory` to `0` cells (`assign dbg_instruction = 16'h0000;`).
- **Fix:** Guarded the `for`-loop zero-initialization with `` `ifndef SYNTHESIS `` in [source/instruction_memory.v](../source/instruction_memory.v) and added a collapsed-ROM guard in [synthesis/run_synthesis.py](../synthesis/run_synthesis.py).

---

## 5. Limitations

1. **Zero-Delay Functional Simulation:** No physical cell delays, SDF back-annotation, or setup/hold timing checks are performed.
2. **Flattened RAM Visibility:** In flattened gate-level netlists, `data_memory` is flattened into individual flip-flops; RAM correctness is verified architecturally via `STORE` -> `LOAD` read-backs into `R0`–`R7` (`test_isa`, `corner_cases`) rather than hierarchical `DMEM.memory[addr]` backdoor reads.
3. **Host Tooling Dependency:** Extended per-program synthesis requires `yosys` on `PATH`.
