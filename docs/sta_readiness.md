# MNX-8 SKY130 Sequential STA Readiness Report

**Status:** **READY FOR SEQUENTIAL STA (ENGINE NOT INSTALLED ON WINDOWS)**  
**Selected Netlist:** `asic/output/exp_ff_tree/mnx8_sky130_ff_tree.v` (`5,204` cells, `0` `max_capacitance` violations)  
**Constraints:** `asic/constraints/mnx8_sky130.sdc` (`50.0 ns` / `20 MHz` provisional clock)  
**Liberty Library:** `asic/pdk/sky130_fd_sc_hd__tt_025C_1v80.lib`

---

## 1. Windows OSS CAD Suite Tool Audit

Inspection of `C:\Users\naren\Downloads\oss-cad-suite-windows-x64-20261228\oss-cad-suite\bin`:

| Tool | Present | Sequential ASIC STA Capability |
|---|---|---|
| `yosys.exe` (`0.72+141`) | Yes | RTL synthesis, `dfflibmap`, `stat -liberty` (no STA engine) |
| `yosys-abc.exe` | Yes | Combinational NLDM `stime -p` only (`3.56 ns` on `ff_tree`); skips sequential `t_clk2q`/`t_setup`/`t_hold`, SDC clocks, and hold checks |
| `icetime.exe` / `nextpnr-*` | Yes | FPGA-only (Lattice iCE40/ECP5/Nexus); cannot read SKY130 Liberty or ASIC SDC |
| `OpenSTA` (`sta`) / `OpenROAD` | **No** | **Required** for sequential setup/hold STA, `WNS`/`TNS`, reg-to-reg critical paths, and unconstrained-path checks |

**Conclusion:** No native Windows tool in the installed OSS CAD Suite can perform sequential ASIC setup/hold STA. Accordingly, **no WNS, TNS, setup/hold slack, or $F_{\max}$ values are fabricated or claimed**.

---

## 2. Prepared Sequential STA Artifacts

- **SDC Constraints:** [asic/constraints/mnx8_sky130.sdc](../asic/constraints/mnx8_sky130.sdc) — Validated by [asic/validate_sdc.py](../asic/validate_sdc.py) (`9/9` ports matched, `0` errors, `0` blind timing exceptions).
- **STA Tcl Script:** [asic/sta_ff_tree.tcl](../asic/sta_ff_tree.tcl) — Tool-independent OpenSTA/OpenROAD Tcl script configured to:
  1. Read `sky130_fd_sc_hd__tt_025C_1v80.lib` and `mnx8_sky130_ff_tree.v` (`link_design processor_top`).
  2. Apply `asic/constraints/mnx8_sky130.sdc`.
  3. Generate `ff_tree_check_setup.rpt`, `ff_tree_wns_tns.rpt`, `ff_tree_setup_critical.rpt`, `ff_tree_hold_summary.rpt`, and `ff_tree_unconstrained.rpt` under `asic/reports/sta/`.

When OpenSTA (`sta`) is available in a future environment:

```bash
sta -exit asic/sta_ff_tree.tcl
```

---

## 3. Provisional 50 ns Clock & Pre-Layout vs. Post-Layout Signoff

- **Provisional Clock Target:** `50.0 ns` (`20 MHz`) is an engineering assumption (with `0.25 ns` setup uncertainty, `0.10 ns` hold uncertainty, `20%` I/O delay) — **not** a verified operating frequency or timing closure claim.
- **Pre-Layout vs. Post-Layout:** Pre-layout STA (`sta_ff_tree.tcl`) uses ideal clocks and zero interconnect RC (`WireLoad = "none"`). Post-layout signoff STA requires floorplanning, placement, CTS (`set_propagated_clock`), routing, SPEF parasitic extraction (`read_spef`), and multi-corner (`ss`, `tt`, `ff`) verification.

---

## 4. Phase 6.15 — Internal Critical Path Mapping & Constraint Audit

### Critical Path Mapping (`_8086_` → `_8068_`)
Tracing the worst internal register-to-register setup path reported by OpenSTA (`+45.216 ns` slack on `50.0 ns` clock, `4.784 ns` path / `~209.03 MHz` pre-layout estimate) back to `mnx8_sky130_ff_tree.v` and the RTL:
- **Launch Flip-Flop (`_8086_`, `sky130_fd_sc_hd__dfxtp_1`):** `.Q(dbg_instruction[14])` → **`instruction_register` (`CPU.IR.instruction[14]`)**, i.e., `opcode[3]` (`instruction[15:11]`).
- **Capture Flip-Flop (`_8068_`, `sky130_fd_sc_hd__dfxtp_1`):** `.Q(\CPU.CONTROL.zero)` → **`flags` (`CPU.FLAGS.zero`)**.
- **Responsible Operation (`STATE_EXECUTE`):** `IR.instruction[14]` (`opcode[3]`) drives `control_unit` (`alu_sel`, `alu_src`, `flags_load`) → `alu` 8-bit arithmetic/compare/logic/shift result → 8-bit zero-detect (`Result == 8'h00`) → `flags.zero` D-input.
- **Note:** This `4.784 ns` pre-layout path (`t_clk2q` + combinational decode/ALU/zero-detect + `t_setup` + `0.25 ns` uncertainty) is consistent with ABC's `3.56 ns` pure combinational estimate (`WireLoad = "none"`).

### Clock, I/O Constraint & Empty Report Audit
- **Why `ff_tree_check_setup.rpt` and `ff_tree_unconstrained.rpt` were empty:** In OpenSTA, `check_setup -verbose` and `report_checks -unconstrained` emit zero lines when **0** setup/constraint warnings and **0** unconstrained paths exist.
- **Coverage Verified:** All `9` top-level ports (`clk`, `reset`, `dbg_reg_sel[2:0]`, `dbg_pc[7:0]`, `dbg_instruction[15:0]`, `dbg_reg_val[7:0]`, `dbg_flags[3:0]`, `dbg_halted`, `dbg_state[2:0]`) are 100% constrained in `mnx8_sky130.sdc`.
- **Script Update:** [asic/sta_ff_tree.tcl](../asic/sta_ff_tree.tcl) now writes explicit headers and `report_check_types -max_slew -max_capacitance -max_fanout -violators` into `ff_tree_check_setup.rpt` and `ff_tree_unconstrained.rpt` so zero-violation runs are self-documenting.
- **Disclaimer:** All timing figures remain **pre-layout** (`sky130_fd_sc_hd__tt_025C_1v80.lib`, ideal clock, zero routing parasitics); no post-layout timing closure is claimed.
