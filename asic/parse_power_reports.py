#!/usr/bin/env python3
"""Parse OpenSTA report_power outputs into CSV and Markdown summaries."""

import csv
import os
import re
import sys

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
STA_DIR = os.path.join(REPO_ROOT, "asic", "reports", "sta")
CSV_OUT = os.path.join(REPO_ROOT, "asic", "reports", "sky130_power_summary.csv")
MD_OUT = os.path.join(REPO_ROOT, "asic", "reports", "sky130_power_analysis.md")

RUNS = [
    ("vectorless_0.10", "Vectorless (alpha=0.10, duty=0.50)", "ff_tree_power_vec_010.rpt"),
    ("vectorless_0.20", "Vectorless (alpha=0.20, duty=0.50)", "ff_tree_power_vec_020.rpt"),
    ("vectorless_0.50", "Vectorless (alpha=0.50, duty=0.50)", "ff_tree_power_vec_050.rpt"),
    ("vcd_test_isa", "VCD-Annotated (test_isa.mem, 153 cycles)", "ff_tree_power_vcd.rpt"),
]


def parse_power_rpt(path):
    if not os.path.isfile(path):
        return None
    txt = open(path, "r", encoding="utf-8", errors="ignore").read()
    rows = {}
    pat = re.compile(
        r"^(Sequential|Combinational|Macro|Pad|Total)\s+"
        r"([0-9.eE+-]+)\s+([0-9.eE+-]+)\s+([0-9.eE+-]+)\s+([0-9.eE+-]+)",
        re.M,
    )
    for grp, internal, switching, leakage, total in pat.findall(txt):
        rows[grp] = (float(internal), float(switching), float(leakage), float(total))
    return rows if "Total" in rows else None


def main():
    csv_rows = []
    md_rows = []

    for key, label, fname in RUNS:
        parsed = parse_power_rpt(os.path.join(STA_DIR, fname))
        if not parsed:
            continue
        for grp in ("Sequential", "Combinational", "Total"):
            if grp in parsed:
                i_w, s_w, l_w, t_w = parsed[grp]
                csv_rows.append([key, grp, f"{i_w:.6e}", f"{s_w:.6e}", f"{l_w:.6e}", f"{t_w:.6e}"])
        i_w, s_w, l_w, t_w = parsed["Total"]
        md_rows.append((label, i_w * 1e3, s_w * 1e3, l_w * 1e3, t_w * 1e3))

    if not csv_rows:
        print("[WARN] No OpenSTA power reports found in asic/reports/sta/.", file=sys.stderr)
        return 1

    with open(CSV_OUT, "w", newline="", encoding="utf-8") as fh:
        w = csv.writer(fh)
        w.writerow(["mode", "group", "internal_W", "switching_W", "leakage_W", "total_W"])
        w.writerows(csv_rows)

    ann_path = os.path.join(STA_DIR, "ff_tree_power_vcd_annotation.rpt")
    ann_txt = open(ann_path, "r", encoding="utf-8").read().strip() if os.path.isfile(ann_path) else "VCD annotation report not generated."

    md = [
        "# MNX-8 SKY130 Pre-Layout Power Analysis (20 MHz / 50.0 ns)",
        "",
        "**Target Netlist:** `asic/output/exp_ff_tree/mnx8_sky130_ff_tree.v` (`5,204` cells)  ",
        "**Liberty Library:** `sky130_fd_sc_hd__tt_025C_1v80.lib` (`1.8 V`, `25 °C` typical corner)  ",
        "**Units:** Watts (`W`) in CSV; milliwatts (`mW`) in table below (`1 mW = 1e-3 W`).",
        "",
        "| Mode / Activity Assumption | Internal (mW) | Switching (mW) | Leakage (mW) | Total (mW) |",
        "|---|---:|---:|---:|---:|",
    ]
    for label, i_mw, s_mw, l_mw, t_mw in md_rows:
        md.append(f"| {label} | {i_mw:.4f} | {s_mw:.4f} | {l_mw:.6f} | **{t_mw:.4f}** |")

    md.extend([
        "",
        "## VCD Activity Annotation Coverage",
        "",
        "```text",
        ann_txt,
        "```",
        "",
        "## Pre-Layout Limitations",
        "",
        "- Ideal clock tree (`clk` buffer power and CTS skew not modeled).",
        "- Zero extracted routing RC parasitics (`WireLoad = none`; switching power reflects Liberty pin capacitance only).",
        "- Typical corner (`tt_025C_1v80`) only; leakage power scales strongly at `ff` high-temperature corners.",
    ])

    with open(MD_OUT, "w", encoding="utf-8") as fh:
        fh.write("\n".join(md) + "\n")

    print(f"Wrote {CSV_OUT} and {MD_OUT}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
