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

## Phase 6.30.1 — Physical Verification Repair Flow

Phase 6.30 (run `53329583737`) confirmed two physical-design root causes on the pre-PDN/pre-filler layout:
1. **KLayout DRC (`2271` violations):** `nwell.2a` (`1351`), `hvtp.2` (`308`), `hvtp.1` (`306`), and `nwell.1` (`306`) due to missing well-tap cells (`tapvpwrvgnd_1`) and standard-cell fillers (`fill_1/2/4/8`). Zero metal/via/poly/diff violations occurred.
2. **Netgen LVS (`MISMATCH`):** All `5300` standard-cell devices and `45` signal ports matched, but `VPWR`/`VGND`/`VPB`/`VNB` rails differed because the Phase 6.29 baseline lacked a PDN and `-include_pwr_gnd` LVS netlist export.

The separate Phase 6.30.1 repair flow preserves RTL, SDC, and Phase 6.29 outputs untouched:
- `asic/repair_pv_flow_sky130.tcl` (tapcells, `VDD`/`VSS` PDN, fillers, routing, OpenRCX, 3-corner STA, functional + LVS Verilog)
- `asic/gdsii_pv_repair_sky130.py`, `asic/magic_extract_pv_repair.tcl`, `asic/netgen_lvs_pv_repair.tcl`, `asic/parse_pv_repair.py`
- `.github/workflows/asic_pv_repair_sky130.yml`
