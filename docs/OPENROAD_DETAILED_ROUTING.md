# MNX-8 SKY130 HD — Detailed Routing (Phase 6.24)

**Input Baseline:** Phase 6.23 Global Routing (`asic/output/global_route/mnx8_global_route.odb`, `mnx8_global_route.def`, `mnx8_route.guide`)  
**Scripts:** [asic/detailed_route_sky130.tcl](../asic/detailed_route_sky130.tcl), [asic/parse_detailed_route.py](../asic/parse_detailed_route.py)  
**Workflow:** [.github/workflows/asic_detailed_route_sky130.yml](../.github/workflows/asic_detailed_route_sky130.yml) (`workflow_dispatch`)

---

## 1. Flow Overview

1. **Database & Constraints:** Loads `sky130_fd_sc_hd__tt_025C_1v80.lib`, `asic/output/global_route/mnx8_global_route.odb` (with global-route guides and embedded SKY130 tech/cell LEF), and unmodified `asic/constraints/mnx8_sky130.sdc` (`50.0 ns` / `20 MHz`), then restores `set_propagated_clock [all_clocks]`.
2. **Routing Layers & Pin Access:** Configures `set_routing_layers -signal met1-met5 -clock met3-met5` and executes `pin_access -bottom_routing_layer met1 -top_routing_layer met5`.
3. **Detailed Routing (TritonRoute):** Executes `detailed_route -output_drc asic/reports/detailed_route/dr_drc.rpt -output_maze asic/output/detailed_route/dr_maze.log -bottom_routing_layer met1 -top_routing_layer met5 -verbose 1`.
4. **Validation & Export:** Exports `mnx8_detailed_route.odb` and `mnx8_detailed_route.def`, audits every signal/clock net for `dbWire` completion, parses `DRT-0199` violation count, total wirelength, and total via count from `openroad_detailed_route.log`, and verifies `0` unrouted nets and `0` router DRC violations (without treating an empty `dr_drc.rpt` alone as proof).

---

## 2. Commands to Reproduce

### GitHub Actions
1. Push changes to `master`.
2. Open **Actions → MNX-8 SKY130 OpenROAD Detailed Routing (Phase 6.24) → Run workflow**.
3. Download artifact `mnx8-sky130-openroad-detailed-route` (retained `7` days).

### Direct OpenROAD Execution (Linux / CI Runner)
```bash
openroad -exit asic/detailed_route_sky130.tcl | tee asic/reports/detailed_route/openroad_detailed_route.log
python3 asic/parse_detailed_route.py
```

---

## 3. Scope & Limitations

- **Detailed Routing Only:** Verifies TritonRoute track-level routing and router-internal DRC (`DRT-0199`). Post-route RC/SPEF extraction, post-route STA, Magic/KLayout foundry DRC, Netgen LVS, and GDSII stream-out are reserved for subsequent phases and are not claimed here.
- **No Fabricated Metrics:** Routed net counts, DRC count, wirelength, and via count are generated only when the GitHub Actions workflow executes OpenROAD.
