# MNX-8 Native Windows ASIC Physical Design Toolchain Feasibility Audit

**Target Design:** `asic/output/exp_ff_tree/mnx8_sky130_ff_tree.v` (`processor_top`, SKY130 HD, `5,204` cells)  
**Target Host:** Windows 11 (x64), native-only assessment (no WSL, Linux OS, Docker, or VMs).

---

## 1. Executive Summary

A **complete RTL-to-GDSII ASIC physical design flow** (sequential STA, floorplanning, placement, CTS, routing, SPEF extraction, and LVS) **cannot** be executed natively on Windows 11 using official open-source EDA releases:
- **OpenROAD** (`https://github.com/The-OpenROAD-Project/OpenROAD`, `https://openroad.readthedocs.io/`) and **OpenSTA** (`https://github.com/The-OpenROAD-Project/OpenSTA`) officially target **Linux** (and macOS) and do **not** provide official native Windows binaries.
- **Magic VLSI** (`http://opencircuitdesign.com/magic/`) and **Netgen** (`http://opencircuitdesign.com/netgen/`) target Unix/Linux (requiring WSL2 or Cygwin on Windows).
- **KLayout** (`https://www.klayout.de/`) is the only major physical-layout/DRC tool with an official native Windows installer (`.msi`/`.exe`), supporting GDSII viewing and sign-off DRC—but it does not perform P&R, CTS, or STA.

---

## 2. Stage-by-Stage Native Windows Feasibility Matrix

| ASIC Flow Stage | Required Formats | Installed on Host? | Native Windows Official Support |
|---|---|---|---|
| **RTL Synthesis & Tech Mapping** | Verilog, `.lib` | **Yes** (`Yosys 0.72+141` + `ABC`) | **Supported** (OSS CAD Suite) |
| **Gate-Level Functional Sim** | Verilog, SKY130 models | **Yes** (`iverilog 0.9.7` + `vvp`) | **Supported** |
| **Combinational Delay Est.** | `.lib`, Verilog | **Yes** (`ABC stime -p`) | **Supported** (no sequential arcs/SDC) |
| **Sequential Setup/Hold STA** | `.lib`, Verilog, `.sdc`, `.spef` | **No** | **Not Supported** (OpenSTA has no official Win32 release) |
| **Floorplan / Placement / CTS / Routing** | `.lib`, `.lef`, `.def`, `.sdc`, `.spef` | **No** (`nextpnr-*` is FPGA-only) | **Not Supported** (OpenROAD has no Win32 build) |
| **GDSII Viewing & DRC** | `.gds`, DRC deck | **No** | **Supported** via **KLayout** (`klayout.de` Win64 installer) |
| **LVS (Layout vs. Schematic)** | `.spice`, `.gds`/`.mag`, setup Tcl | **No** | **Not Supported** natively (Magic/Netgen require Linux/WSL2) |

---

## 3. SKY130 HD Format & Disk-Space Requirements

### Required PDK Artifacts (Beyond Current Liberty + Verilog)
- **Currently Present (~13 MB):** `sky130_fd_sc_hd__tt_025C_1v80.lib` (`12.8 MB`) + consolidated functional Verilog (`137 KB`).
- **Missing for Physical Design:**
  - **Technology & Cell LEF** (`sky130_fd_sc_hd.tlef`, `sky130_fd_sc_hd.lef`)
  - **Multi-Corner Liberty** (`ss_100C_1v60.lib`, `ff_n40C_1v95.lib` for setup/hold corners)
  - **GDSII Standard Cells** (`sky130_fd_sc_hd.gds`)
  - **RC Extraction / OpenROAD Config & Magic/Netgen Tech Files** (`sky130A.tech`, `sky130A_setup.tcl`)
- **Approximate Disk-Space Requirements:**
  - Minimal `sky130A` (`sky130_fd_sc_hd` + tech files via Volare/Ciel): **~1.5 – 3 GB**
  - Full OpenROAD + OpenSTA + Magic + Netgen + KLayout toolchain (in a future Linux/WSL2/Docker environment): **~4 – 8 GB** (or ~6–10 GB for an OpenLane container image).

---

## 4. Recommended Zero-Cost Implementation Path

1. **Under Current Strict Native-Windows Constraints (Zero New OS/VM/Containers):**
   - Keep **Phase 6** complete at: Yosys + ABC SKY130 HD technology mapping → `max_capacitance` electrical load audit & balanced `buf_4` tree → Icarus Verilog post-mapping gate-level equivalence (`PASS`) → validated SDC (`mnx8_sky130.sdc`) + ready-to-run OpenSTA script (`sta_ff_tree.tcl`).
   - Optionally install **KLayout** (`https://www.klayout.de/build.html`, ~150 MB) natively on Windows for GDSII inspection if a GDSII is generated externally.
2. **To Execute Full Phase 7 (OpenSTA + OpenROAD P&R → GDSII → DRC/LVS) at Zero Cost:**
   - Enable **WSL2 (Ubuntu)** (`wsl --install -d Ubuntu`) or **Docker** with **OpenLane 2 / LibreLane** (`https://github.com/efabless/openlane2`) or **OpenROAD-flow-scripts** (`https://github.com/The-OpenROAD-Project/OpenROAD-flow-scripts`) + **Volare/Ciel** SKY130A PDK, and run `sta -exit asic/sta_ff_tree.tcl` followed by full P&R.
   - *(Alternative zero-local-install cloud option: GitHub Actions Linux runner with OpenLane/OpenSTA CI workflow.)*
