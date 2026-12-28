#!/usr/bin/env python3
"""SKY130 HD Liberty-based area analysis for MNX-8."""

import argparse
import csv
import math
import os
import re
import sys
from collections import Counter

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEFAULT_LIB = os.path.join(REPO_ROOT, "asic", "pdk", "sky130_fd_sc_hd__tt_025C_1v80.lib")
DEFAULT_BUFFERED = os.path.join(REPO_ROOT, "asic", "output", "exp_ff_tree", "mnx8_sky130_ff_tree.v")
DEFAULT_BASELINE = os.path.join(REPO_ROOT, "asic", "output", "mnx8_sky130_mapped.v")
DEFAULT_CSV = os.path.join(REPO_ROOT, "asic", "reports", "sky130_area_breakdown.csv")
DEFAULT_MD = os.path.join(REPO_ROOT, "asic", "reports", "sky130_area_analysis.md")


def parse_liberty_areas(lib_path):
    areas = {}
    cur_cell = None
    brace_depth = 0
    cell_depth = None
    cell_re = re.compile(r'^\s*cell\s*\(\s*"?([^"\s\)]+)"?\s*\)\s*\{')
    area_re = re.compile(r'^\s*area\s*:\s*([0-9.eE+-]+)\s*;')

    with open(lib_path, "r", encoding="utf-8", errors="ignore") as fh:
        for line in fh:
            if cur_cell is None:
                m = cell_re.match(line)
                if m:
                    cur_cell = m.group(1)
                    cell_depth = brace_depth + line.count("{") - line.count("}")
                    brace_depth = cell_depth
                    continue
            else:
                ma = area_re.match(line)
                if ma and brace_depth == cell_depth:
                    areas[cur_cell] = float(ma.group(1))
            brace_depth += line.count("{") - line.count("}")
            if cur_cell is not None and brace_depth < cell_depth:
                cur_cell = None
                cell_depth = None
    return areas


def classify_cell(ctype):
    short = ctype.replace("sky130_fd_sc_hd__", "")
    if short.startswith(("df", "edf", "dlatch", "sdff")):
        return "sequential"
    if short.startswith(("buf", "clkbuf", "dly", "clkdly")):
        return "buffer"
    if short.startswith(("inv", "clkinv")):
        return "inverter"
    return "combinational"


def analyze_netlist(path, areas):
    txt = open(path, "r", encoding="utf-8").read()
    counts = Counter(re.findall(r"^\s*(sky130_fd_sc_hd__\w+)\s+\S+\s*\(", txt, re.M))
    rows = []
    cat_counts = Counter()
    cat_area = Counter()

    for ctype, cnt in sorted(counts.items()):
        if ctype not in areas:
            raise KeyError(f"Missing Liberty area for {ctype}")
        unit_area = areas[ctype]
        tot_area = unit_area * cnt
        cat = classify_cell(ctype)
        cat_counts[cat] += cnt
        cat_area[cat] += tot_area
        rows.append((ctype, cat, cnt, unit_area, tot_area))

    total_cells = sum(cat_counts.values())
    total_area = sum(cat_area.values())
    return rows, cat_counts, cat_area, total_cells, total_area


def main(argv=None):
    parser = argparse.ArgumentParser(description="SKY130 Liberty area analysis for MNX-8")
    parser.add_argument("--netlist", default=DEFAULT_BUFFERED)
    parser.add_argument("--baseline", default=DEFAULT_BASELINE)
    parser.add_argument("--lib", default=DEFAULT_LIB)
    parser.add_argument("--csv", default=DEFAULT_CSV)
    parser.add_argument("--md", default=DEFAULT_MD)
    args = parser.parse_args(argv)

    areas = parse_liberty_areas(args.lib)
    rows, cat_counts, cat_area, total_cells, total_area = analyze_netlist(args.netlist, areas)

    os.makedirs(os.path.dirname(args.csv), exist_ok=True)
    with open(args.csv, "w", newline="", encoding="utf-8") as fh:
        w = csv.writer(fh)
        w.writerow(["cell_type", "category", "count", "unit_area_um2", "total_area_um2", "area_pct"])
        for ctype, cat, cnt, uarea, tarea in rows:
            w.writerow([ctype, cat, cnt, f"{uarea:.4f}", f"{tarea:.4f}", f"{(100.0 * tarea / total_area):.2f}"])

    base_info = None
    if os.path.isfile(args.baseline):
        _, b_cnts, b_area, b_tot_cells, b_tot_area = analyze_netlist(args.baseline, areas)
        base_info = (b_cnts, b_area, b_tot_cells, b_tot_area)

    md_lines = [
        "# MNX-8 SKY130 Standard-Cell & Estimated Core Area Analysis",
        "",
        f"**Target Netlist:** `{os.path.relpath(args.netlist, REPO_ROOT).replace(os.sep, '/')}`  ",
        f"**Liberty Library:** `sky130_fd_sc_hd__tt_025C_1v80.lib`  ",
        "",
        "## 1. Standard-Cell Area Breakdown (`mnx8_sky130_ff_tree.v`)",
        "",
        "| Category | Cell Count | Count % | Standard-Cell Area ($\\mu\\text{m}^2$) | Area % |",
        "|---|---:|---:|---:|---:|",
    ]
    for cat in ("sequential", "combinational", "buffer", "inverter"):
        c = cat_counts[cat]
        a = cat_area[cat]
        md_lines.append(
            f"| **{cat.capitalize()}** | {c:,} | {100.0*c/total_cells:.2f}% | {a:,.4f} | {100.0*a/total_area:.2f}% |"
        )
    md_lines.append(f"| **Total Standard Cells** | **{total_cells:,}** | **100.00%** | **{total_area:,.4f}** | **100.00%** |")

    if base_info:
        b_cnts, b_area, b_tot_cells, b_tot_area = base_info
        d_cells = total_cells - b_tot_cells
        d_area = total_area - b_tot_area
        md_lines.extend([
            "",
            "## 2. Baseline vs. FF Buffer-Tree Overhead",
            "",
            "| Metric | Baseline (`mnx8_sky130_mapped.v`) | FF Buffer-Tree (`mnx8_sky130_ff_tree.v`) | Overhead |",
            "|---|---:|---:|---:|",
            f"| **Total Cells** | {b_tot_cells:,} | {total_cells:,} | +{d_cells:,} (+{100.0*d_cells/b_tot_cells:.2f}%) |",
            f"| **Sequential Cells** | {b_cnts['sequential']:,} | {cat_counts['sequential']:,} | {cat_counts['sequential']-b_cnts['sequential']:+,} |",
            f"| **Buffer Cells** | {b_cnts['buffer']:,} | {cat_counts['buffer']:,} | +{cat_counts['buffer']-b_cnts['buffer']:,} |",
            f"| **Inverter Cells** | {b_cnts['inverter']:,} | {cat_counts['inverter']:,} | {cat_counts['inverter']-b_cnts['inverter']:+,} |",
            f"| **Other Combinational** | {b_cnts['combinational']:,} | {cat_counts['combinational']:,} | {cat_counts['combinational']-b_cnts['combinational']:+,} |",
            f"| **Standard-Cell Area ($\\mu\\text{{m}}^2$)** | {b_tot_area:,.4f} | {total_area:,.4f} | +{d_area:,.4f} (+{100.0*d_area/b_tot_area:.2f}%) |",
        ])

    md_lines.extend([
        "",
        "## 3. Estimated Pre-P&R Core Area by Target Utilization",
        "",
        "> **Important Distinction:** **Standard-cell area** (`{0:,.4f}` $\\mu\\text{{m}}^2$) is the exact sum of Liberty cell footprints. **Estimated core area** (`std_cell_area / utilization`) is a pre-placement planning estimate that does **not** represent final routed die area (excludes tap/decap/filler cells, power-grid routing blockage, and I/O pad ring).".format(total_area),
        "",
        "| Target Utilization | Estimated Core Area ($\\mu\\text{m}^2$) | Approx. Square Side ($\\mu\\text{m}$) |",
        "|---:|---:|---:|",
    ])
    for util in (0.50, 0.60, 0.70, 0.80):
        core = total_area / util
        side = math.sqrt(core)
        md_lines.append(f"| **{int(util*100)}%** | {core:,.2f} | {side:.2f} × {side:.2f} |")

    with open(args.md, "w", encoding="utf-8") as fh:
        fh.write("\n".join(md_lines) + "\n")

    print(f"Standard-Cell Total : {total_cells} cells | {total_area:.4f} um^2")
    for cat in ("sequential", "combinational", "buffer", "inverter"):
        print(f"  {cat:<14} : {cat_counts[cat]:4d} cells | {cat_area[cat]:10.4f} um^2")
    if base_info:
        print(f"Overhead vs Baseline: +{total_cells - base_info[2]} cells | +{total_area - base_info[3]:.4f} um^2 (+{100.0*(total_area-base_info[3])/base_info[3]:.2f}%)")
    print(f"Wrote CSV: {args.csv}")
    print(f"Wrote MD : {args.md}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
