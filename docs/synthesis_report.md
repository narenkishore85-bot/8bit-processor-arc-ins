# MNX-8 Generic Synthesis Analysis Report (Yosys + ABC)

**Tooling Version:** `Yosys 0.72+141` (`git sha1 af1f8ac0d`, Release, `x86_64-w64-mingw32-g++ 15.2.1`) with bundled `ABC` (`abc -g cmos2`).  
**Synthesis Top Module:** `processor_top` (`source/processor_top.v`).  
**Status:** **PASS** — Verified across baseline and 5 isolated per-program netlists (`check -assert` clean, 0 non-generic cells).

---

## 1. Synthesis Settings & Reproduction Commands

- **Script:** [synthesis/synth_mnx8.ys](../synthesis/synth_mnx8.ys)
- **Settings:** `read_verilog -Iinclude` → `hierarchy -check -top processor_top` → `proc; opt; fsm; opt; memory; opt; techmap; opt` → `abc -g cmos2; opt_clean -purge` (hierarchical stats) → `flatten; opt -full; abc -g cmos2; opt_clean -purge` → `check -assert` → `stat -json` / `write_verilog -noattr`
- **Reproduce Baseline Synthesis:**
  ```bash
  python synthesis/run_synthesis.py
  ```
- **Reproduce Extended 6-Program Synthesis & Gate-Level Equivalence:**
  ```bash
  python verification/run_gate_level.py
  ```

---

## 2. Baseline Cell Counts (`mem/program.mem`)

### 2.1 Flattened Top-Level (`processor_top`, `synthesis/output/synth_stats.json`)

| Category | Cell Type | Count |
|---|---|---|
| **Combinational** | `$_NAND_` | 674 |
| **Combinational** | `$_NOR_` | 426 |
| **Combinational** | `$_NOT_` | 362 |
| **Sequential (FF)** | `$_DFFE_PP_` | 104 |
| **Sequential (FF)** | `$_SDFFE_PP0P_` | 50 |
| **Sequential (FF)** | `$_SDFF_PP0_` | 3 |
| **Subtotal Combinational** | — | **1,462** |
| **Subtotal Sequential** | — | **157** |
| **Total Generic Cells** | — | **1,619** |

### 2.2 Pre-Flatten Hierarchical Module Breakdown (`synthesis/reports/yosys_stat_hier.txt`)

Before `flatten; opt -full` optimizes across module boundaries, Yosys reports exact per-module generic cell counts (**10,788** total cells: **8,613** combinational, **2,175** sequential):

| Module | Total Cells | Combinational | Sequential (FF) | Notes |
|---|---|---|---|---|
| `data_memory` | 9,180 | 7,132 | 2,048 (`$_DFFE_PP_`) | 256 × 8-bit RAM flattened to FFs + 255-level read/write mux trees |
| `register_file` | 804 | 740 | 64 (`$_DFFE_PP_`) | 8 × 8-bit registers + 3 read ports (`read_data1`, `read_data2`, `dbg_data`) |
| `alu` | 450 | 450 | 0 | 8-bit arithmetic, logic, shift, compare, pass-through + flags |
| `control_unit` | 152 | 149 | 3 (`$_SDFF_PP0_`) | 7-state FSM (`3` FFs) + combinational control decode |
| `processor_core` *(local)* | 101 | 69 | 32 (`$_SDFFE_PP0P_`) | `reg_a`, `reg_b`, `alu_out`, `mdr` (4 × 8-bit) + muxes |
| `pc` | 66 | 58 | 8 (`$_SDFFE_PP0P_`) | 8-bit synchronous Program Counter + incrementer |
| `instruction_register` | 16 | 0 | 16 (`$_SDFFE_PP0P_`) | 16-bit synchronous Instruction Register (`IR`) |
| `instruction_memory` | 15 | 15 | 0 | 3-instruction `program.mem` ROM specialized to combinational gates |
| `flags` | 4 | 0 | 4 (`$_SDFFE_PP0P_`) | `C, Z, N, V` status register |
| `decoder` | 0 | 0 | 0 | Pure wire bit-slicing (no logic cells) |
| **Total (Pre-Flatten)** | **10,788** | **8,613** | **2,175** | — |

---

## 3. Cross-Boundary Optimization & Block Merging

During `flatten; opt -full; abc -g cmos2; opt_clean -purge`, Yosys optimizes across module boundaries using the fixed ROM contents (`MEM_FILE`) baked into `instruction_memory`:
- **`decoder`** has 0 cells in both views (pure wire slicing).
- **ROM Specialization:** Because `instruction_memory` is a fixed ROM at synthesis time, unused opcodes, unused ALU operations, and unreachable RAM ports for a given program are constant-propagated and pruned.
- **`data_memory` Pruning:** On `baseline (program.mem)` (`LOADI R1, 42; MOV R2, R1; HALT`), no `LOAD` or `STORE` exists, so `DMEM` (`2,048` FFs + `7,132` mux gates) is completely pruned after flattening, reducing the netlist from `10,788` cells (`2,175` FFs) to `1,619` cells (`157` FFs).
- Per-block counts are **not** extracted from the flattened netlists because cross-boundary ABC optimization merges combinational cones across `alu`, `control_unit`, `register_file`, and `processor_core`.

---

## 4. Cross-Program Comparison (Isolated Flattened Netlists)

| Program | Total Cells | Combinational | `$_NAND_` | `$_NOR_` | `$_NOT_` | Sequential (FF) | Architectural Drivers |
|---|---|---|---|---|---|---|---|
| `baseline` (`mem/program.mem`) | **1,619** | 1,462 | 674 | 426 | 362 | **157** | 3 instructions, no `LOAD`/`STORE` (RAM pruned) |
| `demo_fibonacci` (`mem/demos/demo_fibonacci.mem`) | **3,722** | 3,085 | 1,829 | 778 | 478 | **637** | Loop + `STORE` to `Mem[0..1]` (partial RAM retained) |
| `demo_factorial` (`mem/demos/demo_factorial.mem`) | **3,902** | 3,265 | 1,608 | 1,052 | 605 | **637** | Nested loops + `STORE` to `Mem[0]` (partial RAM retained) |
| `demo_branch_loop` (`mem/demos/demo_branch_loop.mem`) | **10,985** | 8,810 | 6,314 | 1,512 | 984 | **2,175** | Branches/loops + `STORE` (full `2,048`-FF RAM retained) |
| `test_isa` (`mem/test_isa.mem`) | **11,050** | 8,875 | 6,366 | 1,528 | 981 | **2,175** | All 20 ISA instructions + `STORE`/`LOAD` (full RAM retained) |
| `corner_cases` (`mem/corner_cases.mem`) | **11,081** | 8,906 | 6,222 | 1,660 | 1,024 | **2,175** | Full datapath + RAM `[0]`/`[255]` boundary accesses |

---

## 5. Limitations of Generic Synthesis

1. **ROM Specialization Bias:** Because `instruction_memory` is initialized at synthesis time, flattened cell counts vary significantly with the compiled program (`1,619` to `11,081` cells). The `test_isa` (`11,050` cells) and `corner_cases` (`11,081` cells) builds represent full-datapath + full-RAM utilization.
2. **Generic `cmos2` Cells Only:** `$_NAND_`, `$_NOR_`, `$_NOT_`, `$_DFFE_PP_`, `$_SDFFE_PP0P_`, and `$_SDFF_PP0_` are technology-independent Yosys/ABC primitives—not a physical PDK standard-cell library.
3. **No Physical Area, Timing, Power, or Transistor Counts:** Generic synthesis does not model wire load, cell drive strength, setup/hold timing, $f_{\max}$, $\mu\text{m}^2$ silicon area, or dynamic/leakage power. Those require a physical ASIC (e.g., OpenLane + Sky130) or FPGA place-and-route flow.
