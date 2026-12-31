# MNX-8 SKY130 HD — Post-Route Static Timing Analysis (Phase 6.26)

**Inputs:** Routed netlist exported from `mnx8_extracted.odb` (`asic/output/post_route_sta/mnx8_post_route.v`), Phase 6.25 SPEF (`asic/output/parasitic_extraction/mnx8_post_route.spef`), `sky130_fd_sc_hd__tt_025C_1v80.lib`, and unmodified `asic/constraints/mnx8_sky130.sdc` (`50.0 ns` / `20 MHz`)  
**Scripts:** [asic/post_route_sta_sky130.tcl](../asic/post_route_sta_sky130.tcl), [asic/parse_post_route_sta.py](../asic/parse_post_route_sta.py)  
**Workflow:** [.github/workflows/asic_post_route_sta_sky130.yml](../.github/workflows/asic_post_route_sta_sky130.yml) (`workflow_dispatch`)

---

## 1. Flow Overview

1. **Routed Netlist & SPEF Alignment:** Exports `mnx8_post_route.v` directly from `mnx8_extracted.odb` so the Verilog netlist and `mnx8_post_route.spef` match 1:1 (including CTS clock buffers and Phase 6.22 timing-repair buffers).
2. **Post-Route STA:** Reads `sky130_fd_sc_hd__tt_025C_1v80.lib` and `asic/output/parasitic_extraction/mnx8_extracted.odb` directly via `read_db` (which embeds the SKY130 technology LEF, standard-cell LEF, and routed design, matching Phases 6.21–6.25), applies `mnx8_sky130.sdc`, sets `set_propagated_clock [all_clocks]`, and loads `mnx8_post_route.spef` via `read_spef`.
3. **Annotation & Timing Reports:** Generates `pr_sta_spef_annotation.rpt` (`report_parasitic_annotation -report_unannotated`), `pr_sta_check_setup.rpt`, `pr_sta_unconstrained.rpt`, `pr_sta_drv.rpt`, `pr_sta_wns_tns.rpt`, `pr_sta_setup_critical.rpt`, `pr_sta_hold_critical.rpt`, `pr_sta_reg2reg_setup.rpt`, `pr_sta_reg2reg_hold.rpt`, `pr_sta_skew_latency.rpt`, `pr_sta_summary.rpt`, `pr_sta_metrics.json`, and `pr_sta_report.md` (comparing against Phase 6.23 global-route timing).

---

## 2. Commands to Reproduce

### GitHub Actions
1. Push changes to `master`.
2. Open **Actions → MNX-8 SKY130 Post-Route STA (Phase 6.26) → Run workflow**.
3. Download artifact `mnx8-sky130-openroad-post-route-sta` (`retention-days: 7`).

---

## 3. Scope & Limitations

- **Single Typical Corner (`tt_025C_1v80`):** Evaluates post-route SPEF timing at `1.8 V`, `25 °C` only; multi-corner (`ss`/`ff`) signoff STA is not performed.
- **No Final ASIC Signoff:** Magic/KLayout foundry DRC, Netgen LVS, and GDSII stream-out are reserved for the physical verification / GDSII phase.
- **No Fabricated Metrics:** Setup/hold slack, WNS/TNS, and SPEF annotation coverage are generated only when the GitHub Actions workflow executes.
