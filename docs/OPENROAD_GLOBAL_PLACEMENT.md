# MNX-8 SKY130 HD — OpenROAD Timing-Driven Global Placement (Phase 6.19)

Builds directly on the Phase 6.18 floorplan baseline (`asic/output/floorplan/mnx8_floorplan.odb`) to execute **timing-driven global placement only** using OpenROAD. Detailed placement, CTS, routing, and post-route analysis are intentionally deferred.

## Configuration
| Parameter | Env Var | Default |
|---|---|---:|
| Input floorplan ODB | `MNX8_FP_ODB` | `asic/output/floorplan/mnx8_floorplan.odb` |
| Liberty corner | `MNX8_LIB` | `asic/pdk/sky130_fd_sc_hd__tt_025C_1v80.lib` |
| SDC constraints | `MNX8_SDC` | `asic/constraints/mnx8_sky130.sdc` |
| Clock period | `MNX8_CLK_PERIOD` | `50.0 ns` (`20 MHz`) |
| Target core utilization | `MNX8_UTILIZATION` | `60%` |
| Global placement density | `MNX8_GP_DENSITY` | `0.60` |
| Expected I/O pins | `MNX8_EXPECTED_PINS` | `45` |

## Validation & Reports
Written under `asic/reports/global_placement/`:
- `gp_summary.rpt` — Die/core dimensions, utilization, placed cell/pin counts, total HPWL
- `gp_check.rpt` — Verifies all standard cells placed and all 45 I/O pins remain placed
- `gp_area.rpt` — OpenROAD `report_design_area`
- `gp_clocks.rpt` — 20 MHz clock constraint check
- `gp_timing_wns_tns.rpt`, `gp_setup_critical.rpt`, `gp_hold_summary.rpt`, `gp_drv_violators.rpt` — Placement-estimated pre-CTS timing & DRV reports
- `gp_hpwl.rpt` — Total and average Half-Perimeter Wirelength across signal nets
- `gp_congestion.rpt` — Documents honestly that full routing congestion maps require global routing (`global_route`), which is excluded from Phase 6.19
- `gp_metrics.json`, `gp_report.md`, `mnx8_global_placed.svg` — Machine-readable metrics and vector visualization

## Design Exports
- `asic/output/global_placement/mnx8_global_placed.odb`
- `asic/output/global_placement/mnx8_global_placed.def`

## Running on GitHub Actions
1. Commit and push the Phase 6.19 files to GitHub.
2. Open **Actions → MNX-8 SKY130 OpenROAD Global Placement (Phase 6.19) → Run workflow**.
3. Download the `mnx8-sky130-openroad-global-placement` artifact to inspect the DEF/ODB, SVG, timing, HPWL, and validation reports.
