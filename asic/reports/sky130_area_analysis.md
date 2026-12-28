# MNX-8 SKY130 Standard-Cell & Estimated Core Area Analysis

**Target Netlist:** `asic/output/exp_ff_tree/mnx8_sky130_ff_tree.v`  
**Liberty Library:** `sky130_fd_sc_hd__tt_025C_1v80.lib`  

## 1. Standard-Cell Area Breakdown (`mnx8_sky130_ff_tree.v`)

| Category | Cell Count | Count % | Standard-Cell Area ($\mu\text{m}^2$) | Area % |
|---|---:|---:|---:|---:|
| **Sequential** | 2,175 | 41.79% | 64,682.0352 | 75.55% |
| **Combinational** | 2,793 | 53.67% | 18,535.2768 | 21.65% |
| **Buffer** | 229 | 4.40% | 2,376.0288 | 2.78% |
| **Inverter** | 7 | 0.13% | 26.2752 | 0.03% |
| **Total Standard Cells** | **5,204** | **100.00%** | **85,619.6160** | **100.00%** |

## 2. Baseline vs. FF Buffer-Tree Overhead

| Metric | Baseline (`mnx8_sky130_mapped.v`) | FF Buffer-Tree (`mnx8_sky130_ff_tree.v`) | Overhead |
|---|---:|---:|---:|
| **Total Cells** | 4,925 | 5,204 | +279 (+5.66%) |
| **Sequential Cells** | 2,175 | 2,175 | +0 |
| **Buffer Cells** | 0 | 229 | +229 |
| **Inverter Cells** | 8 | 7 | -1 |
| **Other Combinational** | 2,742 | 2,793 | +51 |
| **Standard-Cell Area ($\mu\text{m}^2$)** | 82,241.3760 | 85,619.6160 | +3,378.2400 (+4.11%) |

## 3. Estimated Pre-P&R Core Area by Target Utilization

> **Important Distinction:** **Standard-cell area** (`85,619.6160` $\mu\text{m}^2$) is the exact sum of Liberty cell footprints. **Estimated core area** (`std_cell_area / utilization`) is a pre-placement planning estimate that does **not** represent final routed die area (excludes tap/decap/filler cells, power-grid routing blockage, and I/O pad ring).

| Target Utilization | Estimated Core Area ($\mu\text{m}^2$) | Approx. Square Side ($\mu\text{m}$) |
|---:|---:|---:|
| **50%** | 171,239.23 | 413.81 × 413.81 |
| **60%** | 142,699.36 | 377.76 × 377.76 |
| **70%** | 122,313.74 | 349.73 × 349.73 |
| **80%** | 107,024.52 | 327.15 × 327.15 |
