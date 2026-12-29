# MNX-8 SKY130 HD — OpenROAD Clock Tree Synthesis (Phase 6.21)

Builds the clock tree for `clk` on top of the Phase 6.20 detailed-placed baseline (`asic/output/detailed_placement/mnx8_detailed_placed.odb`), legalizes the inserted clock buffers, and reports pre- vs. post-CTS timing, skew, latency, electrical violations, area, utilization, and placement legality using placement-based parasitics.

> **Scope:** CTS and legalization **only**. Global routing, detailed routing, and post-route analysis are intentionally deferred.

## Inputs
- `asic/output/detailed_placement/mnx8_detailed_placed.odb` (Phase 6.20 baseline)
- `asic/pdk/sky130_fd_sc_hd__tt_025C_1v80.lib` (typical 1.8 V, 25 °C)
- `asic/constraints/mnx8_sky130.sdc` (`50.0 ns` / `20 MHz` clock constraint)

## CTS Parameters
- Clock port: `clk`
- Root buffer: `sky130_fd_sc_hd__clkbuf_8`
- Buffer list: `sky130_fd_sc_hd__clkbuf_{1,2,4,8,16}`
- Sink clustering enabled (with automatic fallback to standard CTS if needed)
- Propagated clock enabled post-CTS (`set_propagated_clock [all_clocks]`)

## Exports & Reports
- `asic/output/cts/mnx8_cts.odb`
- `asic/output/cts/mnx8_cts.def`
- `asic/reports/cts/cts_summary.rpt` — Pre- vs. post-CTS cells, clock buffers, sinks, area, utilization, I/O pins
- `asic/reports/cts/cts_legality.rpt` — `check_placement -verbose`, all-cells check, all-45-pins check
- `asic/reports/cts/cts_skew_latency.rpt` — Setup/hold clock skew & clock properties
- `asic/reports/cts/cts_pre_*.rpt` & `cts_post_*.rpt` — WNS/TNS, setup, hold, and DRV violators
- `asic/reports/cts/cts_metrics.json`, `cts_report.md`, `mnx8_cts.svg`
- `asic/reports/cts/openroad_cts.log`

## Running on GitHub Actions
1. Commit and push the Phase 6.21 files to GitHub.
2. Go to **Actions → MNX-8 SKY130 OpenROAD CTS (Phase 6.21) → Run workflow**.
3. Download the **`mnx8-sky130-openroad-cts`** artifact to inspect all outputs.
