# MNX-8 SKY130 Pre-Layout Timing Analysis

## 1. Windows-Native Liberty Timing Estimation (Yosys + ABC `stime`)

Because OpenSTA (`sta`) is not installed on Windows (and WSL/Docker are not used), **Windows-native pre-layout combinational timing estimation** is performed using the existing OSS CAD Suite (`Yosys 0.72+141` + `ABC stime -p`) against the official SKY130 HD Liberty library (`sky130_fd_sc_hd__tt_025C_1v80.lib`).

### Reproduction Command

```powershell
python asic/run_sky130_abc_timing.py
```

Outputs are saved to `asic/reports/sta/abc_timing.log` and `asic/reports/sta/abc_timing_summary.txt`.

### Observed Critical Path (`mem/test_isa.mem`, Combinational Cloud)

| Metric | Value |
|---|---|
| **WireLoad Model** | `"none"` (zero interconnect RC) |
| **Combinational Gates** | `2,750` (`Area = 17,559.34` $\mu\text{m}^2$ combinational) |
| **Worst Combinational Delay** | **`21,982.65 ps` (`21.98 ns`)** |
| **Start-Point** | `\CPU.IR.instruction [1]` (Instruction Register bit 1) |
| **End-Point** | `$flatten\CPU.\DMEM.$memory\memory$wren[5][0][0]$y$3945` (`data_memory` write-enable) |

#### Critical Path Stage Breakdown

| Stage | Cell | Fanout | `Cout` / `Cmax` | Cumulative Delay (`Df`) | Slew (`S`) |
|---|---|---|---|---|---|
| 0 | Primary Input (`\CPU.IR.instruction [1]`) | 9 | `19.5 ff` / `0.0 ff` | `0.0 ps` | `0.0 ps` |
| 1 | `sky130_fd_sc_hd__nor2b_1` | **516** | `1,288.1 ff` / `82.4 ff` | `16,690.7 ps` | `22,980.4 ps` |
| 2 | `sky130_fd_sc_hd__nand2_1` | 16 | `39.5 ff` / `166.6 ff` | `21,361.0 ps` | `4,715.2 ps` |
| 3 | `sky130_fd_sc_hd__nor2_1` | 1 | `0.0 ff` / `86.1 ff` | `21,982.7 ps` | `410.9 ps` |

**Key Architectural Insight:** In unconstrained ABC mapping (`WireLoad = "none"`), a single `nor2b_1` gate (`_0422_`) drives `516` inputs (`512` × `sky130_fd_sc_hd__a22oi_1 (A2)` + `4` × `sky130_fd_sc_hd__nand2_1`, totaling `1,288.1 ff` vs. `Cmax = 82.4 ff`) on the `256 × 8` FF-based `data_memory` write-enable decode tree, accounting for `~76%` (`16.69 ns`) of the `21.98 ns` critical path. Three sibling `516`-load nets (`_0425_`, `_0399_`, `_0413_`) also drive `512` `a22oi_1` inputs each, and `\CPU.ALU.A[7..0]` (`dfxtp_1`) each drive `256` `edfxtp_1 (D)` pins (`264`–`267` fanout).

### Experimental Delay-Constrained Buffering (`-D 5000`, Isolated)

Running ABC's delay-constrained buffering/upsizing (`buffer; upsize {D}`) in [asic/exp_buffered_sky130.ys](../asic/exp_buffered_sky130.ys) (preserving the baseline `mnx8_sky130_mapped.v` untouched) eliminates all `516`-fanout combinational nets:

| Metric | Baseline (`mnx8_sky130_mapped.v`) | Experimental Buffered (`-D 5000`, `mnx8_sky130_buffered.v`) | Experimental `buffer -p -N 16` (`mnx8_sky130_ff_buffered.v`) |
|---|---|---|---|
| **Total Cells** | `4,925` (`2,750` comb + `2,175` FF) | `5,295` (`3,120` comb + `2,175` FF) | **`5,140`** (`2,965` comb + `2,175` FF) |
| **Standard-Cell Area** | `82,241.38` $\mu\text{m}^2$ | `87,423.85` $\mu\text{m}^2$ | **`85,139.16` $\mu\text{m}^2$** |
| **Combinational Delay (`stime -p`)** | `21,982.65 ps` (`21.98 ns`) | `3,501.37 ps` (`3.50 ns`) | **`3,556.25 ps` (`3.56 ns`)** |
| **Max Comb. Net Fanout** | `516` (`_0422_`, `_0425_`, `_0399_`, `_0413_`) | Eliminated | Eliminated |
| **Max FF Output Fanout** | `267` (`\CPU.ALU.A[7]`, `dfxtp_1`) | `267` (`\CPU.ALU.A[7]`, `dfxtp_1`) | `267` (`\CPU.ALU.A[7]`, `dfxtp_1`) |
| **Gate-Level Verification (`test_isa.mem`)** | **PASS** (`153` cycles, `PC=42`) | **PASS** (`153` cycles, `PC=42`) | **PASS** (`153` cycles, `PC=42`) |

### Phase 6.7 — FF Output Electrical Load Audit & Buffer Tree (`mnx8_sky130_ff_tree.v`)

Auditing all `5,131` internal driven nets in `mnx8_sky130_ff_buffered.v` against `sky130_fd_sc_hd__tt_025C_1v80.lib` (`0` missing Liberty entries) via [asic/audit_ff_load.py](../asic/audit_ff_load.py) identified **8 `max_capacitance` violations**, all on `\CPU.ALU.A[7:0]` (`sky130_fd_sc_hd__dfxtp_1.Q`, `Cmax = 162.06 fF`):
- `\CPU.ALU.A[7:0]` carried `478.28 fF – 483.58 fF` (`2.95× – 2.98×` over `Cmax = 162.06 fF`) across `264–267` sinks.
- All other `5,123` nets were `<= 0.38×` `Cmax`.

Inserting a balanced 8-way `sky130_fd_sc_hd__buf_4` fanout tree (`64` buffers total) on `\CPU.ALU.A[7:0]` in an isolated netlist ([asic/insert_ff_buffer_tree.py](../asic/insert_ff_buffer_tree.py) → `asic/output/exp_ff_tree/mnx8_sky130_ff_tree.v`):
- **Total Cells:** `5,204` (`+64` `buf_4` over `exp_ff_buffered`)
- **Standard-Cell Area (`stat -liberty`):** **`85,619.62` $\mu\text{m}^2$** (`+480.46` $\mu\text{m}^2$ / `+0.56%`)
- **Remaining `max_capacitance` Violations:** **0** across all `5,195` audited nets (`max load ratio = 0.38×` on `dbg_instruction[4]`)
- **Combinational Delay (`abc stime -p`):** **`3,556.28 ps` (`3.56 ns`)** (`+0.03 ps` vs. `exp_ff_buffered`, `6.18×` faster than baseline `21.98 ns`)
- **Gate-Level Verification (`test_isa.mem`):** **PASS** (`HALTED=True`, `CYCLES=153`, `PC=42`, `FLAGS=1100`, `REGS=[77, 1, 13, 7, 13, 13, 0, 6]`)
- **Full 4-Way Comparison Table:** See [asic/reports/sta/sky130_timing_comparison.md](../asic/reports/sta/sky130_timing_comparison.md).

---

## 2. Explicit Limitations (ABC `stime` vs. Full OpenSTA)

- **Not Full STA:** ABC `stime` evaluates combinational Liberty NLDM gate delays and pin capacitances between flip-flops/ports only. It **does not** include flip-flop `clk-to-Q`, setup time (`t_setup`), hold time (`t_hold`), clock uncertainty/skew, `WNS`/`TNS` across a `100 ns` SDC clock, or hold-time verification.
- **No Wire-Load or Routing Parasitics:** `WireLoad = "none"` assumes zero interconnect resistance and capacitance.
- **Pre-Layout Only:** Post-layout timing requires OpenROAD placement, CTS, routing, SPEF extraction, and multi-corner OpenSTA.

---

## 3. Full OpenSTA Scripts (Ready for Linux / WSL / Docker)

For full SDC-constrained setup/hold STA (`100 ns` / `10 MHz` target), [asic/sta_mnx8.sdc](../asic/sta_mnx8.sdc), [asic/sta_sky130.tcl](../asic/sta_sky130.tcl), and [asic/run_sky130_sta.py](../asic/run_sky130_sta.py) are prepared:

```powershell
python asic/run_sky130_sta.py
```
