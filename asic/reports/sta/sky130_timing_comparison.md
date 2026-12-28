# MNX-8 SKY130 Netlist Timing & Electrical Load Comparison

**Target Program:** `mem/test_isa.mem` (all 20 ISA instructions + full 256 × 8 Data RAM).  
**Liberty Library:** `sky130_fd_sc_hd__tt_025C_1v80.lib` (`1.8 V`, `25 °C` typical corner).  
**Timing Engine:** `Yosys 0.72+141` + `ABC stime -p` (`WireLoad = "none"`).

---

## 1. Four-Way Netlist Comparison

| Metric | 1. Baseline (`mnx8_sky130_mapped.v`) | 2. ABC Buffered (`mnx8_sky130_buffered.v`) | 3. FF-Buffered (`mnx8_sky130_ff_buffered.v`) | 4. FF Buffer-Tree (`mnx8_sky130_ff_tree.v`) |
|---|---|---|---|---|
| **Total Cells** | `4,925` (`2,750` comb + `2,175` FF) | `5,295` (`3,120` comb + `2,175` FF) | `5,140` (`2,965` comb + `2,175` FF) | **`5,204`** (`3,029` comb + `2,175` FF) |
| **Standard-Cell Area** | `82,241.38` $\mu\text{m}^2$ | `87,423.85` $\mu\text{m}^2$ | `85,139.16` $\mu\text{m}^2$ | **`85,619.62` $\mu\text{m}^2$** |
| **Comb. Delay (`stime -p`)** | `21,982.65 ps` (`21.98 ns`) | `3,501.37 ps` (`3.50 ns`) | `3,556.25 ps` (`3.56 ns`) | **`3,556.28 ps` (`3.56 ns`)** |
| **Delay vs. Baseline** | `1.00×` | `6.28×` faster (`-18,481.28 ps`) | `6.18×` faster (`-18,426.40 ps`) | **`6.18×` faster (`-18,426.37 ps`)** |
| **`max_capacitance` Violations** | `17` (`8` FF + `9` comb, max `14.88×`) | `8` (`8` FF, max `2.98×`) | `8` (`8` FF, max `2.98×`) | **`0`** (`max 0.38×`) |
| **Gate-Level (`test_isa.mem`)** | **PASS** (`153` cycles) | **PASS** (`153` cycles) | **PASS** (`153` cycles) | **PASS** (`153` cycles) |

---

## 2. Critical Combinational Path (`mnx8_sky130_ff_tree.v`)

- **Worst Combinational Delay:** `3,556.28 ps` (`3.56 ns`, `23` logic levels, `WireLoad = "none"`).
- **Path:** `pi2166` → `nor3b_1` (`391.7 ps`) → ... → `nand4_1` (`3,452.3 ps`) → `a21oi_1` (`3,556.3 ps`) → `po468`.
- **Buffer-Tree Impact:** The `64` inserted `sky130_fd_sc_hd__buf_4` buffers on `\CPU.ALU.A[7:0]` (`dfxtp_1.Q` → `edfxtp_1.D`) added `+0.03 ps` to the worst combinational path because the buffered `reg_a -> DMEM` write-data bus remains shorter than the 23-stage ALU/control critical path.

---

## 3. Verification & Limitations

- **RTL Regression (`python run_tests.py`):** **27 passed, 0 failed**.
- **Gate-Level Equivalence (`python verification/run_sky130_gate_level.py --netlist asic/output/exp_ff_tree/mnx8_sky130_ff_tree.v`):** **PASS** (`HALTED=True`, `CYCLES=153`, `PC=42`, `FLAGS=1100`, `REGS=[77, 1, 13, 7, 13, 13, 0, 6]`).
- **Explicit Limitations:** ABC `stime -p` is a pre-layout combinational Liberty NLDM estimate (`WireLoad = "none"`). It does **not** model FF `t_clk2q`, `t_setup`, `t_hold`, clock skew, routing RC parasitics, or multi-corner signoff STA; actual $F_{\max}$ and setup/hold closure are **not** claimed.
