# MNX-8 Zero-Cost Remote ASIC Flow Feasibility (GitHub Actions)

**Repository:** `narenkishore85-bot/8bit-processor-arc-ins`  
**Current CI Workflow:** [.github/workflows/verify.yml](../.github/workflows/verify.yml) (`ubuntu-latest`, Python 3.12, `iverilog`, `python run_tests.py`)  
**Target Design:** `processor_top` (`5,204` SKY130 HD cells in `mnx8_sky130_ff_tree.v`, `asic/constraints/mnx8_sky130.sdc`)

---

## 1. GitHub Actions Runner Specs, Free Tier & Retention

Per official GitHub Actions documentation (`docs.github.com`):

| Property | Standard `ubuntu-latest` Runner |
|---|---|
| **CPU / RAM / Disk** | **4-core** CPU, **16 GB** RAM, **14 GB** SSD (partially used by preinstalled runner tools) |
| **Public Repo Cost** | **\$0 / Unlimited minutes** on standard GitHub-hosted runners |
| **Private Repo Cost** | Monthly free allotment (approx. **2,000** Linux minutes on GitHub Free, **3,000** on Pro/Team); overage requires billing (`$0.006/min` Linux) |
| **Artifact Retention** | Default **90 days** (configurable `1`–`90` days on public repos; `1`–`400` days on private repos) |

**Disk-Space Consideration:** With `14 GB` total SSD on `ubuntu-latest` (after base OS/tool cleanup if needed), a lightweight **LibreLane / OpenLane 2 (Nix or Python + Volare `sky130A`)** or **OpenROAD + OpenSTA + Volare `sky130A`** setup (~`3–6 GB` for `sky130_fd_sc_hd` + binaries) fits comfortably without exceeding runner storage, whereas pulling a full monolithic multi-PDK Docker image can approach the `14 GB` limit unless unused preinstalled tools (e.g., `.NET`, `Android`, `CodeQL`) are pruned or `sky130A` is fetched selectively via `volare`.

---

## 2. Transferring Existing Netlist & SDC Without Modifying RTL/ISA

- **Current Limitation:** `asic/output/exp_ff_tree/mnx8_sky130_ff_tree.v` is gitignored (`asic/output/*`), so a fresh `ubuntu-latest` runner only checks out tracked files (`source/*.v`, `mem/test_isa.mem`, `asic/run_sky130_synth.py`, `asic/insert_ff_buffer_tree.py`, `asic/constraints/mnx8_sky130.sdc`, `asic/sta_ff_tree.tcl`).
- **Reproducible Transfer Options (Zero RTL/ISA Changes):**
  1. **Re-run deterministic mapping in CI (Recommended):** Run `yosys` + `asic/run_sky130_synth.py --mem mem/test_isa.mem` + `asic/insert_ff_buffer_tree.py` on the runner to regenerate `mnx8_sky130_ff_tree.v` identically without tracking large generated netlists in Git.
  2. **Or feed `source/*.v` + `asic/constraints/mnx8_sky130.sdc`** directly into OpenLane 2 / LibreLane (`SYNTH_PARAMETERS: "MEM_FILE=mem/test_isa.mem"`), letting OpenROAD's built-in `repair_design` handle both combinational and FF-to-FF buffering natively.

### Netlist & SDC Compatibility Checks
- **SDC (`asic/constraints/mnx8_sky130.sdc`):** Uses standard `create_clock`, `set_clock_uncertainty`, `set_clock_transition`, `set_input_delay`, `set_output_delay`, `set_driving_cell`, `set_load`, and `get_ports`—100% compatible with OpenSTA and OpenROAD.
- **Netlist (`mnx8_sky130_ff_tree.v`):**
  - Uses pure `sky130_fd_sc_hd__*` instances, `wire`s, and `assign` statements (`check -assert` clean).
  - **Known conversion note:** Contains Yosys escaped hierarchical net names (e.g., `\CPU.ALU.A [7]`) and vector port bit-slices (`assign dbg_flags = { ... }`). OpenSTA/OpenROAD read Yosys-emitted escaped identifiers natively; if a downstream tool requires flat unescaped names, Yosys `rename -enumerate` or `write_verilog -noexpr` can be applied during CI netlist generation without touching RTL.

---

## 3. Proposed Staged Remote ASIC Workflow (Future Phase 7)

1. **Stage 1 — Environment & PDK Setup:** `ubuntu-latest` + `volare enable sky130A` (cached via `actions/cache@v4`, `sky130_fd_sc_hd` Liberty/LEF/GDS/tech files) + OpenROAD/OpenSTA/Magic/Netgen/KLayout (via LibreLane/Nix or prebuilt OSS releases).
2. **Stage 2 — Pre-Layout Sequential STA:** Run `sta -exit asic/sta_ff_tree.tcl` using `mnx8_sky130_ff_tree.v` + `asic/constraints/mnx8_sky130.sdc` (`50.0 ns` provisional clock) to obtain real `t_clk2q`/`t_setup`/`t_hold` `WNS`, `TNS`, and reg-to-reg critical paths.
3. **Stage 3 — Floorplanning:** Initialize die/core area, utilization, I/O pin placement (`clk`, `reset`, `dbg_*`), PDN rings/straps, tapcells, and endcaps.
4. **Stage 4 — Standard-Cell Placement & `repair_design`:** Global + detailed placement and physical buffer/repeater insertion.
5. **Stage 5 — Clock Tree Synthesis (CTS):** Build balanced `clk` tree (`sky130_fd_sc_hd__clkbuf_*`), switch to `set_propagated_clock`, and check post-CTS setup/hold.
6. **Stage 6 — Global & Detailed Routing + SPEF Extraction:** Route all nets (`TritonRoute`/`DRT`), extract RC parasitics (`.spef`), and run multi-corner (`ss`, `tt`, `ff`) post-layout signoff STA.
7. **Stage 7 — GDSII Generation & Physical Verification:** Stream out `processor_top.gds` (Magic/KLayout), run sign-off DRC (Magic + KLayout) and LVS (Netgen against mapped Verilog), and upload GDSII + DEF + SPEF + STA/DRC/LVS reports via `actions/upload-artifact@v4` (`retention-days: 30`–`90`).

---

## 4. Verified Facts vs. Assumptions, Costs & Limitations

- **Verified:** `.github/workflows/verify.yml` already runs on `ubuntu-latest`; `mnx8_sky130.sdc` passes `validate_sdc.py` (`9/9` ports); `docs.github.com` confirms `ubuntu-latest` has `4` cores / `16 GB` RAM / `14 GB` SSD, free unlimited minutes on public repositories, and `90`-day default artifact retention.
- **Assumptions (Not Yet Executed):** Exact runtime of OpenLane/OpenROAD on `processor_top` (`5,204` cells, estimated ~`5`–`15` min), whether `ubuntu-latest` requires disk cleanup (`jlumbroso/free-disk-space`) depending on the chosen container vs. Nix install method, and actual post-layout `WNS`/`TNS`/DRC/LVS results.
- **Recommended Path:** Keep Windows native for RTL/verification/Yosys mapping; when ready for Phase 7, add a manual `workflow_dispatch` GitHub Actions job (`.github/workflows/asic_sky130.yml`) on a **public** repository using **LibreLane/OpenLane 2 + Volare `sky130A`** with `actions/cache` so the entire STA → P&R → GDSII → DRC/LVS flow runs at **\$0** with zero local OS/VM/Docker changes.
