# MNX-8 SKY130 ASIC Design Constraints (SDC) Specification

**SDC File:** [asic/constraints/mnx8_sky130.sdc](../asic/constraints/mnx8_sky130.sdc)  
**Target Netlist:** `asic/output/exp_ff_tree/mnx8_sky130_ff_tree.v` (`processor_top`)  
**Liberty Units:** Time in **ns**, Capacitance in **pF** (`sky130_fd_sc_hd__tt_025C_1v80.lib`).

---

## 1. Port Interface Summary (`processor_top`)

| Port | Direction | Width | Constraint Group |
|---|---|---|---|
| `clk` | `input` | 1-bit | Primary clock (`create_clock`) |
| `reset` | `input` | 1-bit | Synchronous input (`set_input_delay`, `set_driving_cell`) |
| `dbg_reg_sel[2:0]` | `input` | 3-bit | Synchronous input (`set_input_delay`, `set_driving_cell`) |
| `dbg_pc[7:0]` | `output` | 8-bit | Debug output (`set_output_delay`, `set_load`) |
| `dbg_instruction[15:0]` | `output` | 16-bit | Debug output (`set_output_delay`, `set_load`) |
| `dbg_reg_val[7:0]` | `output` | 8-bit | Debug output (`set_output_delay`, `set_load`) |
| `dbg_flags[3:0]` | `output` | 4-bit | Debug output (`set_output_delay`, `set_load`) |
| `dbg_halted` | `output` | 1-bit | Debug output (`set_output_delay`, `set_load`) |
| `dbg_state[2:0]` | `output` | 3-bit | Debug output (`set_output_delay`, `set_load`) |

---

## 2. Constraint Details, Assumptions & Justifications

| Constraint | Value / Units | Assumption & Justification |
|---|---|---|
| `CLK_PERIOD` (`create_clock`) | **`50.0 ns`** (`20 MHz`, overridable via `MNX8_CLK_PERIOD`) | **Provisional conservative engineering assumption** (not a verified $F_{\max}$ or sign-off frequency), chosen with large margin above the `3.56 ns` ABC combinational estimate. |
| `set_clock_uncertainty` | Setup **`0.25 ns`**, Hold **`0.10 ns`** | Pre-CTS margin accounting for assumed clock jitter and pre-layout skew before Clock Tree Synthesis (CTS). |
| `set_clock_transition` | **`0.15 ns`** | Assumed pre-CTS clock slew at `clk` root (`150 ps`). |
| `set_input_delay` | Max **`20% × CLK_PERIOD`** (`10.0 ns`), Min **`0.50 ns`** | Reserves 20% of the cycle for external launching logic; `0.50 ns` min prevents unrealistic zero-delay hold assumptions. |
| `set_input_transition` / `set_driving_cell` | **`0.15 ns`** / `sky130_fd_sc_hd__buf_2 (X)` | Models realistic external driver strength and input slew on `reset` and `dbg_reg_sel[*]`. |
| `set_output_delay` | Max **`20% × CLK_PERIOD`** (`10.0 ns`), Min **`0.50 ns`** | Reserves 20% of the cycle for external capture/ILA logic on `dbg_*` ports. |
| `set_load` | **`0.0334 pF`** (`33.4 fF`) | Standard SKY130 HD output load assumption (~`15`–`20`× unit gate input capacitance). |

### Reset Handling & No Blind Timing Exceptions
- **Synchronous Reset:** In `pc`, `flags`, `register_file`, `instruction_register`, `control_unit`, and `processor_core`, `reset` is **synchronous active-high** (`always @(posedge clk) if (reset) ...`). It is therefore constrained as a normal synchronous input path rather than marked `set_false_path`.
- **No `set_multicycle_path` / `set_false_path`:** Although MNX-8 is a multicycle FSM CPU, every inter-stage register (`IR`, `reg_a`, `reg_b`, `alu_out`, `mdr`, `PC`, `FLAGS`) and the FSM state register evaluate on **every** rising `clk` edge. Applying blind multicycle exceptions would mask real single-cycle paths between consecutive FSM states.

---

## 3. Port & Constraint Validation

Run [asic/validate_sdc.py](../asic/validate_sdc.py) to verify that all 9 netlist ports match `mnx8_sky130.sdc` (widths, directions, 100% port coverage, and zero forbidden blind exceptions):

```powershell
python asic/validate_sdc.py
```

---

## 4. Requirements for Future Sequential STA & Sign-Off

When OpenSTA and physical P&R tools are available in a future phase, full sequential STA requires:
1. **Sequential Cell Timing Arcs:** Flip-flop `t_clk2q`, `t_setup`, and `t_hold` from `sky130_fd_sc_hd__tt_025C_1v80.lib` (and slow/fast corners `ss`/`ff`).
2. **Real Clock Tree & Skew:** Post-CTS propagated clock (`set_propagated_clock [get_clocks clk]`) replacing ideal `set_clock_uncertainty` skew estimates.
3. **Parasitic Extraction:** Routed SPEF (`read_spef`) replacing zero-wire-load assumptions so setup (`WNS >= 0`) and hold (`WNS >= 0`) can be evaluated across all PVT corners.
