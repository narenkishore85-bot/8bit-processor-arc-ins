# MNX-8 SKY130 HD — Global Routing & Congestion Analysis (Phase 6.23)

**Input Baseline:** Phase 6.22 repaired database `asic/output/repair_timing/mnx8_post_cts_repaired.odb`  
**Scripts:** [asic/global_route_sky130.tcl](../asic/global_route_sky130.tcl), [asic/plot_global_route.py](../asic/plot_global_route.py)  
**Workflow:** [.github/workflows/asic_global_route_sky130.yml](../.github/workflows/asic_global_route_sky130.yml) (`workflow_dispatch`)

---

## 1. Flow Overview

1. **Database & Constraints:** Loads `sky130_fd_sc_hd__tt_025C_1v80.lib`, `asic/output/repair_timing/mnx8_post_cts_repaired.odb` (which carries the embedded SKY130 tech/cell LEF), and unmodified `asic/constraints/mnx8_sky130.sdc` (`50.0 ns` / `20 MHz`), then restores `set_propagated_clock [all_clocks]` and `set_wire_rc` (`met2` signal, `met3` clock).
2. **Routing Layer Configuration:** Configures `set_routing_layers -signal met1-met5 -clock met3-met5` and per-layer global routing adjustments (`met1` `0.50`, `met2` `0.30`, `met3` `0.25`, `met4`/`met5` `0.20`).
3. **Global Routing & Parasitics:** Executes `global_route -guide_file asic/output/global_route/mnx8_route.guide -congestion_report_file asic/reports/global_route/gr_congestion.rpt -verbose`, followed by `estimate_parasitics -global_routing`. (Note: OpenROAD `-congestion_report_file` emits GCell markers only when congestion exists; the CI validation step accepts an empty `gr_congestion.rpt` **only** when `gr_routing_stats.json` confirms `total_overflow == 0` across all routing layers.)
4. **Post-GR Reporting & Export:** Exports `mnx8_global_route.odb`, `mnx8_global_route.def`, `gr_post_wns_tns.rpt`, `gr_post_setup.rpt`, `gr_post_hold.rpt`, `gr_post_drv.rpt`, `gr_skew_latency.rpt`, `gr_summary.rpt`, `gr_metrics.json`, `gr_routing_stats.json`, `gr_report.md`, and `mnx8_global_route.svg` (guide-density congestion heatmap).

---

## 2. Commands to Reproduce

### GitHub Actions (Recommended Zero-Local-Install Path)
1. Push changes to `master`.
2. Open **Actions → MNX-8 SKY130 OpenROAD Global Routing (Phase 6.23) → Run workflow**.
3. Download artifact `mnx8-sky130-openroad-global-route` (retained `7` days).

### Direct OpenROAD Execution (Linux / CI Runner)
```bash
openroad -exit asic/global_route_sky130.tcl | tee asic/reports/global_route/openroad_global_route.log
python3 asic/plot_global_route.py
```

---

## 3. Scope & Limitations

- **Global Routing Only:** Generates 3D global routing guides and congestion estimates; **detailed routing**, track-level DRC/LVS, SPEF extraction, and final ASIC signoff are not performed in Phase 6.23.
- **No Fabricated Metrics:** Congestion, wirelength, and post-GR setup/hold slack numbers are generated only when the GitHub Actions workflow executes OpenROAD.
