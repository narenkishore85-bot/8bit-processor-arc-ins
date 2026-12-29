#!/usr/bin/env python3
"""
Generate a clean SVG global-placement visualization and Markdown summary from
OpenROAD DEF output and gp_metrics.json (stdlib only — zero GUI/pip deps).
"""

import argparse
import html
import json
import os
import re
import sys

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEFAULT_DEF = os.path.join(REPO_ROOT, "asic", "output", "global_placement", "mnx8_global_placed.def")
DEFAULT_METRICS = os.path.join(REPO_ROOT, "asic", "reports", "global_placement", "gp_metrics.json")
DEFAULT_SVG = os.path.join(REPO_ROOT, "asic", "reports", "global_placement", "mnx8_global_placed.svg")
DEFAULT_MD = os.path.join(REPO_ROOT, "asic", "reports", "global_placement", "gp_report.md")


def parse_def(def_path):
    txt = open(def_path, "r", encoding="utf-8", errors="replace").read()
    m_dbu = re.search(r"UNITS\s+DISTANCE\s+MICRONS\s+(\d+)", txt)
    dbu = float(m_dbu.group(1)) if m_dbu else 1000.0

    die = (0.0, 0.0, 400.0, 400.0)
    m_die = re.search(r"DIEAREA\s+\(\s*(-?\d+)\s+(-?\d+)\s*\)\s+\(\s*(-?\d+)\s+(-?\d+)\s*\)", txt)
    if m_die:
        die = tuple(float(m_die.group(i)) / dbu for i in range(1, 5))

    rows = []
    for m_row in re.finditer(r"^\s*ROW\s+\S+\s+\S+\s+(-?\d+)\s+(-?\d+)\s+\S+\s+DO\s+(\d+)\s+BY\s+\d+\s+STEP\s+(\d+)", txt, re.M):
        rows.append((float(m_row.group(1)) / dbu, float(m_row.group(2)) / dbu, int(m_row.group(3)) * float(m_row.group(4)) / dbu))

    comps = []
    m_comp = re.search(r"COMPONENTS\s+\d+\s*;(.*?)END\s+COMPONENTS", txt, re.S)
    if m_comp:
        for entry in m_comp.group(1).split(";"):
            m_cell = re.search(r"-\s+\S+\s+(\S+)", entry)
            m_pl = re.search(r"\+\s+(?:PLACED|FIXED|COVER)\s+\(\s*(-?\d+)\s+(-?\d+)\s*\)", entry)
            if m_cell and m_pl:
                comps.append((m_cell.group(1), float(m_pl.group(1)) / dbu, float(m_pl.group(2)) / dbu))

    pins = []
    m_pins = re.search(r"PINS\s+\d+\s*;(.*?)END\s+PINS", txt, re.S)
    if m_pins:
        for entry in m_pins.group(1).split(";"):
            m_name = re.search(r"-\s+(\S+)\s+\+\s+NET", entry)
            m_dir = re.search(r"\+\s+DIRECTION\s+(\S+)", entry)
            m_pl = re.search(r"\+\s+(?:PLACED|FIXED)\s+\(\s*(-?\d+)\s+(-?\d+)\s*\)", entry)
            if m_name and m_pl:
                pins.append((m_name.group(1), m_dir.group(1) if m_dir else "INOUT", float(m_pl.group(1)) / dbu, float(m_pl.group(2)) / dbu))

    return die, rows, comps, pins


def render_svg(die, rows, comps, pins, metrics, out_svg):
    x0, y0, x1, y1 = die
    die_w, die_h = max(x1 - x0, 1.0), max(y1 - y0, 1.0)
    ml, mt, mr, mb = 80, 76, 280, 70
    scale = 560.0 / max(die_w, die_h)
    svg_w = int(ml + die_w * scale + mr)
    svg_h = int(mt + die_h * scale + mb)

    sx = lambda x: ml + (x - x0) * scale
    sy = lambda y: mt + (y1 - y) * scale

    lines = [
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{svg_w}" height="{svg_h}" viewBox="0 0 {svg_w} {svg_h}">',
        '<rect width="100%" height="100%" fill="#0f172a"/>',
        f'<text x="{ml}" y="32" fill="#f8fafc" font-family="monospace" font-size="17" font-weight="bold">MNX-8 SKY130 HD — Global Placement (Phase 6.19)</text>',
        f'<text x="{ml}" y="52" fill="#94a3b8" font-family="monospace" font-size="11.5">Timing-driven global placement only (no detailed placement, CTS, or routing)</text>',
        f'<rect x="{sx(x0):.2f}" y="{sy(y1):.2f}" width="{die_w * scale:.2f}" height="{die_h * scale:.2f}" fill="#1e293b" stroke="#38bdf8" stroke-width="2"/>',
    ]

    for rx, ry, rw in rows:
        lines.append(f'<line x1="{sx(rx):.2f}" y1="{sy(ry):.2f}" x2="{sx(rx + rw):.2f}" y2="{sy(ry):.2f}" stroke="#24354f" stroke-width="0.6"/>')

    for cell, cx, cy in comps:
        if "df" in cell or "dff" in cell:
            col = "#f59e0b"
        elif "buf" in cell or "clkbuf" in cell or "inv" in cell:
            col = "#22c55e"
        else:
            col = "#38bdf8"
        lines.append(f'<rect x="{sx(cx):.2f}" y="{sy(cy) - 2.2:.2f}" width="2.8" height="2.2" fill="{col}" fill-opacity="0.72"/>')

    for name, direction, px, py in pins:
        col = "#f59e0b" if name == "clk" else "#ef4444" if name == "reset" else "#06b6d4" if direction == "INPUT" else "#a78bfa"
        lines.append(f'<circle cx="{sx(px):.2f}" cy="{sy(py):.2f}" r="3.2" fill="{col}"/>')

    ix = ml + die_w * scale + 24
    iy = mt + 14
    info = [
        ("Placement Metrics", "#38bdf8", True),
        (f"Die: {die_w:.2f} x {die_h:.2f} um", "#e2e8f0", False),
        (f"Core: {metrics.get('core_width_um', 0):.2f} x {metrics.get('core_height_um', 0):.2f} um", "#e2e8f0", False),
        (f"Std-Cell Area: {metrics.get('std_cell_area_um2', 0):.2f} um^2", "#e2e8f0", False),
        (f"Target Util: {metrics.get('target_utilization_pct', 60):.1f}%", "#e2e8f0", False),
        (f"Actual Util: {metrics.get('actual_utilization_pct', 0):.2f}%", "#22c55e", False),
        (f"Cells: {metrics.get('placed_instances', len(comps))} / {metrics.get('total_instances', len(comps))}", "#e2e8f0", False),
        (f"I/O Pins: {metrics.get('placed_io_pins', len(pins))} / {metrics.get('total_io_pins', len(pins))}", "#e2e8f0", False),
        (f"HPWL: {metrics.get('total_hpwl_um', 0):.1f} um", "#f59e0b", False),
        (f"Clock: {metrics.get('clock_mhz', 20):.2f} MHz", "#e2e8f0", False),
        ("", "#e2e8f0", False),
        ("Cell Legend", "#38bdf8", True),
    ]
    for i, (txt, col, bold) in enumerate(info):
        lines.append(f'<text x="{ix:.2f}" y="{iy + i * 22:.2f}" fill="{col}" font-family="monospace" font-size="11.5" font-weight="{"bold" if bold else "normal"}">{html.escape(txt)}</text>')

    ly0 = iy + len(info) * 22
    for j, (label, col) in enumerate([
        ("Sequential (FF)", "#f59e0b"),
        ("Buffer / Inverter", "#22c55e"),
        ("Combinational", "#38bdf8"),
    ]):
        ly = ly0 + j * 20
        lines.append(f'<rect x="{ix:.2f}" y="{ly - 8:.2f}" width="10" height="8" fill="{col}"/>')
        lines.append(f'<text x="{ix + 16:.2f}" y="{ly:.2f}" fill="#cbd5e1" font-family="monospace" font-size="11">{label}</text>')

    lines.append("</svg>")
    os.makedirs(os.path.dirname(out_svg), exist_ok=True)
    with open(out_svg, "w", encoding="utf-8") as fh:
        fh.write("\n".join(lines) + "\n")


def write_markdown(metrics, out_md):
    os.makedirs(os.path.dirname(out_md), exist_ok=True)
    md = f"""# MNX-8 SKY130 HD — Global Placement Report (Phase 6.19)

> **Scope:** Timing-driven global placement only (`global_placement -density {metrics.get('gp_density', 0.60)} -timing_driven`). No detailed placement, CTS, routing, or post-route STA was executed.

| Metric | Value |
|---|---:|
| Top Module | `{metrics.get('top_module', 'processor_top')}` |
| Die Dimensions | {metrics.get('die_width_um', 0):.2f} × {metrics.get('die_height_um', 0):.2f} µm |
| Core Dimensions | {metrics.get('core_width_um', 0):.2f} × {metrics.get('core_height_um', 0):.2f} µm |
| Standard-Cell Area | {metrics.get('std_cell_area_um2', 0):.4f} µm² |
| Target / Actual Utilization | {metrics.get('target_utilization_pct', 60):.2f}% / {metrics.get('actual_utilization_pct', 0):.2f}% |
| Placed / Total Standard Cells | {metrics.get('placed_instances', 0)} / {metrics.get('total_instances', 0)} |
| Placed / Total I/O Pins | {metrics.get('placed_io_pins', 0)} / {metrics.get('total_io_pins', 0)} (expected {metrics.get('expected_io_pins', 45)}) |
| Total HPWL | {metrics.get('total_hpwl_um', 0):.2f} µm ({metrics.get('signal_nets_evaluated', 0)} signal nets) |
| Clock Constraint | {metrics.get('clock_period_ns', 50.0):.2f} ns ({metrics.get('clock_mhz', 20.0):.2f} MHz) |
| Warnings | {metrics.get('warning_count', 0)} |

![MNX-8 Global Placement](mnx8_global_placed.svg)
"""
    with open(out_md, "w", encoding="utf-8") as fh:
        fh.write(md)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--def", dest="def_path", default=DEFAULT_DEF)
    parser.add_argument("--metrics", default=DEFAULT_METRICS)
    parser.add_argument("--svg", default=DEFAULT_SVG)
    parser.add_argument("--md", default=DEFAULT_MD)
    args = parser.parse_args()

    if not os.path.isfile(args.def_path):
        print(f"[ERROR] DEF not found: {args.def_path}", file=sys.stderr)
        return 1
    metrics = json.load(open(args.metrics, "r", encoding="utf-8")) if os.path.isfile(args.metrics) else {}
    die, rows, comps, pins = parse_def(args.def_path)
    render_svg(die, rows, comps, pins, metrics, args.svg)
    write_markdown(metrics, args.md)
    print(f"Wrote SVG: {args.svg} ({len(comps)} placed cells, {len(pins)} pins)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
