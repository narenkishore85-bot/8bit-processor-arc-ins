# MNX-8 SKY130 HD ASIC Technology Mapping & Gate-Level Verification Report

**Status:** **PASS** — Technology mapping (zero unmapped cells, zero `lpflow_*` cells) and post-mapping gate-level functional verification (`test_isa.mem`, all 20 ISA instructions) both pass.  
**Tooling:** `Yosys 0.72+141` (`git sha1 af1f8ac0d`) + bundled `ABC` (`OSS CAD Suite 2026-12-28`), `iverilog 0.9.7` + `vvp`.  
**Liberty Library:** `sky130_fd_sc_hd__tt_025C_1v80.lib` (1.8 V, 25 °C typical corner, `The-OpenROAD-Project/OpenROAD-flow-scripts`).  
**Verilog Simulation Models:** Official `google/skywater-pdk-libs-sky130_fd_sc_hd` functional cell & UDP models (`-DFUNCTIONAL -DUNIT_DELAY=#1`).

---

## 1. Mapped Results (`mem/test_isa.mem`, Full 20-Instruction ISA)

| Metric | Unconstrained (Preserved) | Constrained (`-dont_use sky130_fd_sc_hd__lpflow_*`) |
|---|---|---|
| **Report File** | `asic/reports/sky130_stat_unconstrained.txt` | `asic/reports/sky130_stat.txt` |
| **Total Mapped Cells** | 4,925 | **4,925** |
| **Combinational Cells** | 2,750 | **2,750** |
| **Sequential Cells (FF)** | 2,175 (`2,112` `edfxtp_1` + `63` `dfxtp_1`) | **2,175** (`2,112` `edfxtp_1` + `63` `dfxtp_1`) |
| **`lpflow_*` Cells** | 31 (`11` `lpflow_inputiso1p_1` + `20` `lpflow_isobufsrc_1`) | **0** *(excluded via [asic/dont_use.txt](../asic/dont_use.txt))* |
| **Unmapped Cells** | 0 | **0** |
| **Standard-Cell Area** | `82,205.091200` $\mu\text{m}^2$ | **`82,241.376000` $\mu\text{m}^2$** |

### Investigation of `lpflow_*` Cells
- `sky130_fd_sc_hd__lpflow_inputiso1p_1` and `sky130_fd_sc_hd__lpflow_isobufsrc_1` are multi-voltage power-gating isolation cells (`SLEEP`/`SLEEP_B` pins) intended for power-domain boundaries, not general single-rail combinational logic.
- Excluding `sky130_fd_sc_hd__lpflow_*` via [asic/dont_use.txt](../asic/dont_use.txt) (`-dont_use sky130_fd_sc_hd__lpflow_*`) replaced those 31 cells with standard combinational cells (`+36.28` $\mu\text{m}^2$ delta) while keeping the unconstrained report preserved in `asic/reports/sky130_stat_unconstrained.txt`.

---

## 2. Post-Mapping Gate-Level Verification (`test_isa.mem`)

Executed via [verification/run_sky130_gate_level.py](../verification/run_sky130_gate_level.py) using `iverilog -DFUNCTIONAL -DUNIT_DELAY=#1`:

- **RTL (`mem/test_isa.mem`):** `HALTED=True`, `CYCLES=153`, `PC=42`, `FLAGS=1100`, `REGS=[77, 1, 13, 7, 13, 13, 0, 6]`
- **SKY130 Gate-Level (`mnx8_sky130_mapped.v`):** `HALTED=True`, `CYCLES=153`, `PC=42`, `FLAGS=1100`, `REGS=[77, 1, 13, 7, 13, 13, 0, 6]`
- **Compile Warnings:** 0
- **Functional Mismatches:** 0 (includes HALT stability and post-HALT reset recovery)
- **Result:** **PASS**

---

## 3. Reproduction Commands

```powershell
# 1. Technology mapping (with asic/dont_use.txt)
python asic/run_sky130_synth.py

# 2. Fetch official SKY130 HD functional Verilog models (cached after first run)
python asic/fetch_sky130_models.py

# 3. Run SKY130 post-mapping gate-level vs. RTL verification
python verification/run_sky130_gate_level.py
```

---

## 4. Remaining Limitations

1. **ROM Specialization:** `asic/output/mnx8_sky130_mapped.v` is specialized for `mem/test_isa.mem` at synthesis time; other programs require re-running `run_sky130_synth.py --mem <file>`.
2. **FF-Based Data RAM:** `data_memory` (`256 × 8-bit`) accounts for `2,048` of `2,175` flip-flops (`~78.68%` sequential area share).
3. **Functional Simulation & Pre-P&R Area Only:** Simulation uses `-DFUNCTIONAL -DUNIT_DELAY=#1` (no SDF timing, no STA, no OpenROAD/OpenLane placement, CTS, routing, decap/tap/filler cells, or power analysis).
