# MNX-8 GitHub Actions SKY130 Sequential STA Pilot

**Workflow:** [.github/workflows/asic_sta_sky130.yml](../.github/workflows/asic_sta_sky130.yml)  
**Trigger:** Manual `workflow_dispatch` only (never auto-triggered on push/PR)  
**Runner:** `ubuntu-24.04` (standard GitHub-hosted Linux runner, **\$0** on public repositories)

---

## 1. Pinned Dependencies & Checksums

| Component | Source | Pinned Version / Checksum |
|---|---|---|
| **OpenSTA** | `https://github.com/The-OpenROAD-Project/OpenSTA.git` | Commit `ff625de5abdf33e1e771495e7a44aadcb1c8ba68` (cached via `actions/cache@v4`, `-DBUILD_TESTS=OFF`, `-DCUDD_DIR=/tmp/cudd`) |
| **CUDD BDD** | `https://github.com/oscc-ip/artifact/releases/download/cudd-3.0.0/build.tar.gz` | Pinned `cudd-3.0.0` (upstream OpenSTA CI artifact) |
| **SKY130 HD Liberty** | `The-OpenROAD-Project/OpenROAD-flow-scripts` (`sky130_fd_sc_hd__tt_025C_1v80.lib`) | Commit `b5dceb3c08fd30c9a1c5c0587bc6a57e0392080a`, SHA-256 `ec0e1067a35c8bf20b11e58d1e8ac53326067e4dac84a125cc1b917a3518d0d9` |
| **Yosys + ABC** | `YosysHQ/oss-cad-suite-build` (`oss-cad-suite-linux-x64-20261228.tgz`) | Release `2026-12-28` (`Yosys 0.72+141`, matches Windows; supports `abc -dont_use` and `buffer -p -N 16`) |
| **Verilog Sim** | Ubuntu `apt` package | `iverilog` |
| **SDC & STA Script** | Tracked in repo | [asic/constraints/mnx8_sky130.sdc](../asic/constraints/mnx8_sky130.sdc) & [asic/sta_ff_tree.tcl](../asic/sta_ff_tree.tcl) |

---

## 2. Pipeline Steps & Gates

1. **Checkout & Build:** Checks out the repo, verifies the SKY130 Liberty SHA-256 checksum, and builds/caches pinned OpenSTA with `-DBUILD_TESTS=OFF` (since `GTest` in OpenSTA's `CMakeLists.txt` is only required for unit tests, not the `sta` executable).
2. **Netlist Regeneration:** Runs `yosys -s asic/exp_ff_buffered_sky130.ys` and `python3 asic/insert_ff_buffer_tree.py` to reproduce `mnx8_sky130_ff_tree.v` (`mem/test_isa.mem`).
3. **Pre-STA Verification Gates:**
   - Fails if `audit_ff_load.py` reports any `max_capacitance` violation (`Total max_capacitance violations : 0` required).
   - Validates all 9 SDC ports via `validate_sdc.py`.
   - Runs all `27` RTL tests (`run_tests.py`) and SKY130 gate-level equivalence (`run_sky130_gate_level.py --netlist asic/output/exp_ff_tree/mnx8_sky130_ff_tree.v`).
4. **Pre-Layout Sequential STA:** Executes `sta -exit asic/sta_ff_tree.tcl` and uploads `mnx8-sky130-prelayout-sta` (`retention-days: 7`) containing:
   - `ff_tree_check_setup.rpt` & `ff_tree_clocks.rpt` (clock & constraint coverage)
   - `ff_tree_wns_tns.rpt` (WNS & TNS)
   - `ff_tree_setup_critical.rpt` & `ff_tree_hold_summary.rpt` (full-design setup/hold)
   - `ff_tree_reg2reg_setup.rpt` & `ff_tree_reg2reg_hold.rpt` (internal register-to-register critical paths & pre-layout $F_{\max}$ estimate)
   - `ff_tree_unconstrained.rpt` (unconstrained paths)
   - `ff_tree_load_audit.txt` (electrical load audit)

### Observed Phase 6.13 Pilot Results (`50.0 ns` / `20 MHz` Provisional Clock)
- **Setup WNS / TNS:** `0.00 ns` / `0.00 ns` (worst full-design setup slack `+28.5829 ns` on `dbg_reg_sel -> dbg_reg_val`)
- **Worst Hold Slack:** `+0.387 ns`
- **Electrical Violations:** `0` (`5,204` cells)
- **RTL & Gate-Level Verification:** `27/27` RTL tests + SKY130 gate-level equivalence `PASS`
- **Phase 6.14 Addition:** Removed unsupported `nets` field from `report_checks` and added dedicated `-from [all_registers] -to [all_registers]` reports to isolate the true internal reg-to-reg critical path and pre-layout $F_{\max}$.

---

## 3. How to Launch the Pilot Manually

1. Commit and push `.github/workflows/asic_sta_sky130.yml`, `asic/sta_ff_tree.tcl`, and `docs/remote_sta_pilot.md` to your public GitHub repository.
2. Open the repository on GitHub → **Actions** tab → **MNX-8 SKY130 Pre-Layout Sequential STA Pilot**.
3. Click **Run workflow**, optionally adjust `clk_period_ns` (default `50.0` ns provisional), and click **Run workflow**.
4. Once complete, download the `mnx8-sky130-prelayout-sta` artifact (retained for `7` days).

---

## 4. Expected Resource Usage & Limitations

- **Expected Runner Usage:** ~`2`–`4` minutes on first run (OpenSTA build + cache), ~`1`–`2` minutes on cached runs; well within the `14 GB` SSD and `16 GB` RAM of `ubuntu-24.04`.
- **Pre-Layout Scope Only:** Results represent **pre-layout STA** using `sky130_fd_sc_hd__tt_025C_1v80.lib` (`1.8 V`, `25 °C`) with ideal clocks and **zero extracted routing parasitics (no SPEF)**. Post-layout signoff requires CTS, routing, SPEF extraction, and multi-corner (`ss`/`tt`/`ff`) analysis.
