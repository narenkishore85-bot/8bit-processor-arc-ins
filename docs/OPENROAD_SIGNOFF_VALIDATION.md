# MNX-8 SKY130 HD — Phase 6.28 ASIC Signoff Validation

## Objective

Perform multi-corner post-route Static Timing Analysis (STA), conditional physical hold/setup repair (if any corner violates or has `< 50 ps` hold margin), electrical DRV verification, post-layout gate-level functional verification, final area/power reporting, and an explicit physical-verification readiness assessment.

## Hold Slack Investigation (Phase 6.27 `2.9 ps` Root Cause)

In Phase 6.27 (`er_post_hold.rpt`), worst hold slack dropped from `+0.3941 ns` (register-to-register `_6008_ -> _6008_`) to **`+0.0029 ns` (`2.9 ps`)** on the synchronous input path:

- **Path:** `reset` (`0.5000 ns` min input delay) -> `fanout1` (`sky130_fd_sc_hd__buf_6`) -> `_3190_` (`sky130_fd_sc_hd__a21oi_1`) -> `_8068_/D` (`sky130_fd_sc_hd__dfxtp_1`)
- **Cause:** `repair_design -slew_margin 30 -cap_margin 30` in Phase 6.27 upsized/rebuffered the `reset` fanout driver (`fanout1`) and nearby cells to meet the 30% slew margin, speeding up the `reset` arrival (`0.9691 ns`) relative to the `_8068_/CLK` capture path (`0.9001 ns` + `0.1000 ns` hold uncertainty - `0.0339 ns` library hold time = `0.9662 ns`).

## Multi-Corner Scope & Limitations

- **Supported PVT Corners:**
  - `tt`: `sky130_fd_sc_hd__tt_025C_1v80.lib` (`25°C, 1.80 V`)
  - `ff`: `sky130_fd_sc_hd__ff_n40C_1v95.lib` (`-40°C, 1.95 V`)
  - `ss`: `sky130_fd_sc_hd__ss_n40C_1v40.lib` (`-40°C, 1.40 V`)
- **Unavailable Corners / Models:** `ss_100C_1v60`, `ff_100C_1v95`, `sf`, `fs`, and multi-corner min/max RC extraction tables (single OpenRCX `rcx_patterns.rules` file is used across all 3 PVT corners).
- **Power Assumptions:** Vectorless OpenSTA `report_power` at `20 MHz` (`50.0 ns`) using `set_power_activity -input -activity 0.1`.
- **Physical Verification Readiness:** OpenROAD `detailed_route` (`DRT-0199 = 0`) checks router-level DRC only. **Foundry-qualified Magic/KLayout DRC, Netgen LVS, antenna/EM/IR-drop, and GDSII stream-out are not executed here; full foundry tapeout readiness is not claimed.**

## Files & Automation

- `asic/signoff_validation_sky130.tcl`
- `asic/parse_signoff_validation.py`
- `asic/fetch_sky130_models.py` (extended with `--verilog` for post-layout netlists)
- `.github/workflows/asic_signoff_validation_sky130.yml`
