# MNX-8 SKY130 HD — Post-Route Electrical Repair (Phase 6.27)

**Inputs:** Phase 6.25 Extracted ODB (`asic/output/parasitic_extraction/mnx8_extracted.odb`) and SPEF (`mnx8_post_route.spef`)  
**Scripts:** [asic/electrical_repair_sky130.tcl](../asic/electrical_repair_sky130.tcl), [asic/parse_electrical_repair.py](../asic/parse_electrical_repair.py)  
**Workflow:** [.github/workflows/asic_electrical_repair_sky130.yml](../.github/workflows/asic_electrical_repair_sky130.yml) (`workflow_dispatch`)

---

## 1. Flow Overview

1. **Baseline Reproduction & Net Inspection:** Loads `mnx8_extracted.odb` + `mnx8_post_route.spef`, reproduces `er_pre_drv.rpt` (`4` `max_slew`, `2` `max_capacitance`) and `er_pre_wns_tns.rpt`, and dumps exact driver/net/load details for `_4852_` and `_5816_` to `er_violating_nets.rpt`.
2. **Targeted Electrical Repair & Legalization:** Runs `repair_design -slew_margin 10 -cap_margin 10` (with fallback to default `repair_design`), followed by `detailed_placement` and `check_placement -verbose`.
3. **Re-Route & Re-Extract:** Runs `global_route` + `detailed_route` (`DRT-0199` DRC check), then OpenRCX `extract_parasitics` + `write_spef` (`mnx8_post_repair.spef`).
4. **Post-Repair STA & Audit:** Re-loads `mnx8_post_repair.spef` and verifies setup/hold slack, `max_slew`/`max_capacitance`/`max_fanout` (`er_post_drv.rpt`), routing DRC, and before/after cell/area overhead (`er_report.md`).

---

## 2. Commands to Reproduce

1. Push changes to `master`.
2. Open **Actions → MNX-8 SKY130 Post-Route Electrical Repair (Phase 6.27) → Run workflow**.
3. Download artifact `mnx8-sky130-openroad-electrical-repair` (`retention-days: 7`).

---

## 3. Scope & Limitations

- **Single Typical Corner (`tt_025C_1v80`):** Post-repair STA evaluates `1.8 V`, `25 °C` only; multi-corner (`ss`/`ff`) signoff and Magic/KLayout DRC/LVS are reserved for subsequent phases.
- **No Fabricated Metrics:** Before/after DRV counts, slack, area, and DRC results are generated only when the GitHub Actions workflow executes.
