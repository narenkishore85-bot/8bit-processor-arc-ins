# MNX-8 SKY130 HD — Phase 6.30 Physical Verification (DRC & LVS)

## Objective

Run open-source PDK Design Rule Checking (KLayout `sky130A`) and Layout vs. Schematic (Magic SPICE extraction + Netgen LVS) on the final Phase 6.29 GDSII (`asic/output/gdsii/mnx8_processor_top.gds`) and matching Verilog netlist (`asic/output/gdsii/mnx8_processor_top.v`).

## Verification Hierarchy Distinction

1. **Router DRC (`DRT-0199`):** Checked during OpenROAD `detailed_route` (metal spacing, min-area, and short rules on routed tracks).
2. **Open-Source PDK DRC (KLayout `sky130A`):** Checks the merged GDSII against `open_pdks` (`fa87f8f4bbcc7255b6f0c0fb506960f531ae2392`) SKY130 DRC rules (`sky130A_mr.drc` / `sky130A.lydrc`).
3. **Open-Source LVS (Magic + Netgen):** Extracts layout SPICE (`mnx8_magic_extracted.spice`) from `mnx8_processor_top.gds` and compares against `mnx8_processor_top.v` + `sky130_fd_sc_hd.spice` using `sky130A_setup.tcl`.
4. **Foundry-Qualified Signoff:** Requires foundry-approved DRC/LVS decks, seal-ring/dummy-fill/tap-cell/PDN signoff, antenna/EM/IR-drop checks, and foundry tapeout review — **not claimed here**.

## Scripts & Workflow

- `asic/magic_extract_lvs.tcl`
- `asic/netgen_lvs.tcl`
- `asic/parse_physical_verification.py`
- `.github/workflows/asic_physical_verification_sky130.yml`
