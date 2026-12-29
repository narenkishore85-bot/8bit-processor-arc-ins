# MNX-8 SKY130 HD — OpenROAD Detailed Placement (Phase 6.20)

Builds directly on the Phase 6.19 globally placed database (`asic/output/global_placement/mnx8_global_placed.odb`) to legalize standard cells onto `unithd` rows and verify placement legality using OpenROAD.

> **Scope:** Detailed placement and legalization checks **only**. CTS, global routing, detailed routing, and post-route analysis are intentionally deferred.

## Inputs
- `asic/output/global_placement/mnx8_global_placed.odb` (Phase 6.19 baseline)
- `asic/pdk/sky130_fd_sc_hd__tt_025C_1v80.lib` (typical 1.8 V, 25 °C)
- `asic/constraints/mnx8_sky130.sdc` (`50.0 ns` / `20 MHz` clock constraint)

## Checks & Exports
- `asic/output/detailed_placement/mnx8_detailed_placed.odb`
- `asic/output/detailed_placement/mnx8_detailed_placed.def`
- `asic/reports/detailed_placement/dp_legality.rpt` — `check_placement -verbose`, unplaced cell check, all 45 I/O pins check
- `asic/reports/detailed_placement/dp_summary.rpt` — Before-vs-after comparison (cells, area, utilization, HPWL, I/O pins, legality)
- `asic/reports/detailed_placement/dp_timing_wns_tns.rpt`, `dp_setup_critical.rpt`, `dp_hold_summary.rpt`, `dp_drv_violators.rpt`
- `asic/reports/detailed_placement/dp_metrics.json`, `dp_report.md`, `mnx8_detailed_placed.svg`
- `asic/reports/detailed_placement/openroad_detailed_placement.log`

## Running on GitHub Actions
1. Commit and push the Phase 6.20 files to GitHub.
2. Go to **Actions → MNX-8 SKY130 OpenROAD Detailed Placement (Phase 6.20) → Run workflow**.
3. Download the `mnx8-sky130-openroad-detailed-placement` artifact to inspect the legalized ODB/DEF, legality report, SVG visualization, timing/DRV reports, and execution log.
