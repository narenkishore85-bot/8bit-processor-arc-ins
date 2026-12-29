# MNX-8 SKY130 HD — OpenROAD Initial Floorplanning (Phase 6.18)

This phase sets up **physical design initialization and floorplanning only** using free, open-source **OpenROAD** on **SkyWater SKY130 HD** (`sky130_fd_sc_hd`). No placement, CTS, or routing is performed yet.

## Inputs
- **Synthesized netlist:** `asic/output/exp_ff_tree/mnx8_sky130_ff_tree.v` (5,204 standard cells, `85,619.6160 µm²` std-cell area)
- **Liberty (typical corner, 1.8 V, 25 °C):** `asic/pdk/sky130_fd_sc_hd__tt_025C_1v80.lib`
- **Technology LEF:** `asic/pdk/sky130_fd_sc_hd.tlef`
- **Standard-cell LEF:** `asic/pdk/sky130_fd_sc_hd_merged.lef`
- **SDC constraints:** `asic/constraints/mnx8_sky130.sdc` (20 MHz / `50.0 ns` provisional clock)

## Default Floorplan Parameters
| Parameter | Env Var | Default |
|---|---|---:|
| Target core utilization | `MNX8_UTILIZATION` | `60`% |
| Core aspect ratio | `MNX8_ASPECT_RATIO` | `1.0` (square) |
| Die-to-core margin | `MNX8_CORE_MARGIN` | `10.0 µm` |
| Standard-cell site | `MNX8_SITE` | `unithd` (`0.46 × 2.72 µm`) |
| Clock period | `MNX8_CLK_PERIOD` | `50.0 ns` (`20 MHz`) |

Based on the validated pre-layout standard-cell area (`85,619.62 µm²`):
- **Estimated core area @ 60% utilization:** `~142,699 µm²` (`~377.76 × 377.76 µm` before `unithd` row snapping)
- **Estimated die size with 10 µm margin:** `~397.76 × 397.76 µm`

## Running Locally (Ubuntu / Linux with OpenROAD)
```bash
openroad -exit asic/floorplan_sky130.tcl | tee asic/reports/floorplan/openroad_floorplan.log
python3 asic/plot_floorplan.py
```

## Running on Free GitHub Actions
Trigger **Actions → MNX-8 SKY130 OpenROAD Floorplan (Phase 6.18) → Run workflow**.

## Outputs & Artifacts
- `asic/output/floorplan/mnx8_floorplan.odb` — OpenDB floorplan database
- `asic/output/floorplan/mnx8_floorplan.def` — Floorplan DEF export
- `asic/reports/floorplan/floorplan_summary.rpt` — Die/core dims, utilization, cell/row/track/pin counts
- `asic/reports/floorplan/floorplan_area.rpt` — OpenROAD `report_design_area`
- `asic/reports/floorplan/floorplan_check.rpt` — Validation checks & warnings
- `asic/reports/floorplan/floorplan_clocks.rpt` — Loaded 20 MHz clock verification
- `asic/reports/floorplan/floorplan_metrics.json` — Machine-readable summary
- `asic/reports/floorplan/mnx8_floorplan.svg` — Vector floorplan visualization
- `asic/reports/floorplan/floorplan_report.md` — Formatted Markdown report
