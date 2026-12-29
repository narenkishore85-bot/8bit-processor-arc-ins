# MNX-8 SKY130 HD — OpenRCX Parasitic Extraction (Phase 6.25)

**Input Baseline:** Phase 6.24 Detailed-Routed ODB (`asic/output/detailed_route/mnx8_detailed_route.odb`)  
**Extraction Rules:** ORFS `sky130hd/rcx_patterns.rules` (`sky130hs/rcx_patterns.rules`, SHA-256 `d5bd9b1077ceac9929416abca272a6d52e51cd9a575453a31d129817bb286476`), Corner `X` (`ext_model_index 0`)  
**Scripts:** [asic/extract_parasitics_sky130.tcl](../asic/extract_parasitics_sky130.tcl), [asic/parse_spef.py](../asic/parse_spef.py)  
**Workflow:** [.github/workflows/asic_extract_parasitics_sky130.yml](../.github/workflows/asic_extract_parasitics_sky130.yml) (`workflow_dispatch`)

---

## 1. Flow Overview

1. **Database & Rules:** Loads `sky130_fd_sc_hd__tt_025C_1v80.lib`, `asic/output/detailed_route/mnx8_detailed_route.odb`, and unmodified `asic/constraints/mnx8_sky130.sdc` (`50.0 ns` / `20 MHz`).
2. **OpenRCX Extraction:** Executes `define_process_corner -ext_model_index 0 X`, `extract_parasitics -ext_model_file asic/pdk/rcx_patterns.rules`, and `write_spef asic/output/parasitic_extraction/mnx8_post_route.spef`, plus exports `mnx8_extracted.odb`.
3. **SPEF Validation & RC Summary:** `asic/parse_spef.py` validates IEEE 1481 SPEF headers (`*SPEF`, `*DESIGN`, `*T_UNIT`, `*C_UNIT`, `*R_UNIT`, `*NAME_MAP`, `*D_NET`), counts extracted `*D_NET`s vs. design nets, and computes total/min/avg/max net capacitance and total wire resistance.

---

## 2. Commands to Reproduce

### GitHub Actions
1. Push changes to `master`.
2. Open **Actions → MNX-8 SKY130 OpenRCX Parasitic Extraction (Phase 6.25) → Run workflow**.
3. Download artifact `mnx8-sky130-openroad-parasitic-extraction` (`retention-days: 7`).

### Direct OpenROAD Execution (Linux / CI Runner)
```bash
openroad -exit asic/extract_parasitics_sky130.tcl 2>&1 | tee asic/reports/parasitic_extraction/openroad_extract_parasitics.log
python3 asic/parse_spef.py
```

---

## 3. Scope & Limitations

- **Single Typical Corner (`X`):** ORFS `rcx_patterns.rules` provides a single OpenRCX extraction model (`ext_model_index 0`); multi-corner (`min`/`max`) extraction is not configured.
- **No Post-Route Signoff STA Yet:** Post-route STA using `mnx8_post_route.spef` is reserved for the next phase.
- **No Fabricated Metrics:** SPEF size, extracted net count, and RC totals are generated only when the GitHub Actions workflow executes OpenROAD.
