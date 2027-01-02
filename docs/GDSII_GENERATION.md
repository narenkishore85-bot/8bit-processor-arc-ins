# MNX-8 SKY130 HD — Phase 6.29 GDSII Layout Generation

## Objective

Stream out the final Phase 6.28 signoff-validated, repaired, and routed MNX-8 database (`asic/output/signoff/mnx8_signoff.def`) to GDSII (`asic/output/gdsii/mnx8_processor_top.gds`) using KLayout and the SKY130 HD technology files (`sky130hd.lyt`, `sky130_fd_sc_hd.tlef`, `sky130_fd_sc_hd_merged.lef`, and `sky130_fd_sc_hd.gds`).

## Flow & Validation

1. **Stream-Out (`asic/gdsii_streamout_sky130.py`):**
   - Reads `mnx8_signoff.def` with `sky130hd.lyt` and SKY130 HD LEFs.
   - Clears LEF abstract cells (preserving `VIA_*` cells) and merges `sky130_fd_sc_hd.gds`.
   - Extracts the `processor_top` hierarchy, failing immediately on any empty/missing or orphan cell.
   - Copies the matching `mnx8_processor_top.def` and `mnx8_processor_top.v`.
2. **Re-Open Layout Validation:**
   - Re-opens `mnx8_processor_top.gds` in a clean `pya.Layout`.
   - Verifies top cell `processor_top`, bounding box vs. DEF `DIEAREA`, standard-cell instance count (`5300`), and routing layer geometry (`met1`–`met5`, `via`–`via4`).
3. **Visual Previews (`asic/render_gdsii_views.py`):**
   - Renders `mnx8_gds_full_chip.png`, `mnx8_gds_hires.png`, `mnx8_gds_placement.png`, and `mnx8_gds_routing.png` using `sky130hd.lyp` under `xvfb-run`.

## Scope Limitations

- Router-level DRC (`DRT-0199 = 0`) and GDSII structural/hierarchy checks are verified.
- **Foundry-qualified Magic/KLayout DRC, Netgen LVS, and tapeout signoff are not executed in Phase 6.29 and are not claimed.**
