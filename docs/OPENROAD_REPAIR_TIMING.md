# MNX-8 SKY130 HD — OpenROAD Post-CTS Timing Repair (Phase 6.22)

Builds directly on the Phase 6.21 CTS database (`asic/output/cts/mnx8_cts.odb`) to repair post-CTS setup/hold violations — specifically targeting the **`-0.0855 ns` reset-to-flip-flop hold violation** — **without relaxing the 50 ns SDC**.

> **Scope:** Post-CTS `repair_timing`, cell legalization, and pre-route verification **only**. No global routing, detailed routing, or post-route extraction is executed.

## Baseline (Phase 6.21 CTS)
- Clock: `20 MHz` (`50.0 ns`)
- Setup slack: `+28.4937 ns`
- Hold slack: `-0.0855 ns` (critical path: `reset` → flip-flop)
- Total instances: `5,306` | Clock sinks: `2,175` | Core utilization: `62.1580%`

## Reset-to-FF Hold Path Audit
`asic/constraints/mnx8_sky130.sdc` intentionally keeps `reset` constrained as a normal synchronous active-high input (`set_input_delay -min 0.50`, `set_driving_cell sky130_fd_sc_hd__buf_2`). Phase 6.22 audits this exact path before and after repair via `rt_pre_reset_hold.rpt` and `rt_post_reset_hold.rpt`.

## Exports & Reports
- `asic/output/repair_timing/mnx8_post_cts_repaired.odb`
- `asic/output/repair_timing/mnx8_post_cts_repaired.def`
- `asic/reports/repair_timing/rt_summary.rpt`, `rt_legality.rpt`, `rt_skew_latency.rpt`, `rt_area.rpt`
- `asic/reports/repair_timing/rt_pre_*.rpt` & `rt_post_*.rpt` (WNS/TNS, setup, hold, reset-hold, DRV)
- `asic/reports/repair_timing/rt_metrics.json`, `rt_report.md`, `mnx8_post_cts_repaired.svg`
- `asic/reports/repair_timing/openroad_repair_timing.log`

## Explicit Failure Handling
If residual setup or hold violations remain (`slack < 0.0 ns`), `repair_timing_sky130.tcl` writes all reports and exits with code `2`. The workflow still uploads all artifacts (`if: always()`), then fails the job explicitly so timing violations are never hidden.

## Running on GitHub Actions
1. Commit and push the Phase 6.22 files to GitHub.
2. Go to **Actions → MNX-8 SKY130 OpenROAD Post-CTS Timing Repair (Phase 6.22) → Run workflow**.
3. Download the **`mnx8-sky130-openroad-repair-timing`** artifact to inspect all reports, SVG, and repaired ODB/DEF.
