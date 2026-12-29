#!/usr/bin/env python3
"""
Generate an SVG visualization and pre/post Markdown report for Phase 6.22
OpenROAD Post-CTS Timing Repair (stdlib only — zero GUI/pip dependencies).
"""

import argparse
import html
import json
import os
import re
import sys

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEFAULT_DEF = os.path.join(REPO_ROOT, "asic", "output", "repair_timing", "mnx8_post_cts_repaired.def")
DEFAULT_METRICS = os.path.join(REPO_ROOT, "asic", "reports", "repair_timing", "rt_metrics.json")
DEFAULT_SVG = os.path.join(REPO_ROOT, "asic", "reports", "repair_timing", "mnx8_post_cts_repaired.svg")
DEFAULT_MD = os.path.join(REPO_ROOT, "asic", "reports", "repair_timing", "rt_report.md")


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
    ml, mt, mr, mb = 80, 76, 320, 70
    scale = 560.0 / max(die_w, die_h)
    svg_w = int(ml + die_w * scale + mr)
    svg_h = int(mt + die_h * scale + mb)

    sx = lambda x: ml + (x - x0) * scale
    sy = lambda y: mt + (y1 - y) * scale

    lines = [
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{svg_w}" height="{svg_h}" viewBox="0 0 {svg_w} {svg_h}">',
        '<rect width="100%" height="100%" fill="#0f172a"/>',
        f'<text x="{ml}" y="32" fill="#f8fafc" font-family="monospace" font-size="17" font-weight="bold">MNX-8 SKY130 HD — Post-CTS Repair (Phase 6.22)</text>',
        f'<text x="{ml}" y="52" fill="#94a3b8" font-family="monospace" font-size="11.5">Post-CTS setup/hold repair &amp; legalization (no routing)</text>',
        f'<rect x="{sx(x0):.2f}" y="{sy(y1):.2f}" width="{die_w * scale:.2f}" height="{die_h * scale:.2f}" fill="#1e293b" stroke="#38bdf8" stroke-width="2"/>',
    ]

    for rx, ry, rw in rows:
        lines.append(f'<line x1="{sx(rx):.2f}" y1="{sy(ry):.2f}" x2="{sx(rx + rw):.2f}" y2="{sy(ry):.2f}" stroke="#24354f" stroke-width="0.6"/>')

    dly_cells = []
    clk_cells = []
    for cell, cx, cy in comps:
        if "dlygate" in cell or "dlymetal" in cell or "__buf_" in cell:
            dly_cells.append((cx, cy))
            continue
        if "clkbuf" in cell or "clkinv" in cell:
            clk_cells.append((cx, cy))
            continue
        col = "#f59e0b" if ("df" in cell or "dff" in cell) else "#38bdf8"
        op = "0.50" if col == "#38bdf8" else "0.70"
        lines.append(f'<rect x="{sx(cx):.2f}" y="{sy(cy) - 2.4:.2f}" width="2.5" height="2.4" fill="{col}" fill-opacity="{op}"/>')

    for cx, cy in clk_cells:
        lines.append(f'<rect x="{sx(cx) - 0.6:.2f}" y="{sy(cy) - 3.2:.2f}" width="3.8" height="3.8" fill="#22c55e" stroke="#0f172a" stroke-width="0.4"/>')
    for cx, cy in dly_cells:
        lines.append(f'<rect x="{sx(cx) - 0.8:.2f}" y="{sy(cy) - 3.6:.2f}" width="4.4" height="4.4" fill="#ec4899" stroke="#0f172a" stroke-width="0.4"/>')

    for name, direction, px, py in pins:
        col = "#facc15" if name == "clk" else "#ef4444" if name == "reset" else "#06b6d4" if direction == "INPUT" else "#a78bfa"
        lines.append(f'<circle cx="{sx(px):.2f}" cy="{sy(py):.2f}" r="3.4" fill="{col}"/>')

    ix = ml + die_w * scale + 24
    iy = mt + 14
    closed = bool(metrics.get("timing_closed", False))
    leg_stat = metrics.get("legality_status", "UNKNOWN")
    info = [
        ("Post-Repair Metrics", "#38bdf8", True),
        (f"Closure: {'PASS' if closed else 'FAIL'}", "#22c55e" if closed else "#ef4444", True),
        (f"Legality: {leg_stat}", "#22c55e" if leg_stat == "PASS" else "#ef4444", True),
        (f"Setup: {metrics.get('pre_setup_slack_ns', 'NA')} -> {metrics.get('post_setup_slack_ns', 'NA')} ns", "#e2e8f0", False),
        (f"Hold: {metrics.get('pre_hold_slack_ns', 'NA')} -> {metrics.get('post_hold_slack_ns', 'NA')} ns", "#e2e8f0", False),
        (f"Cells: {metrics.get('post_total_instances', len(comps))} ({metrics.get('added_instances', 0):+d})", "#e2e8f0", False),
        (f"Delay/Buf: {metrics.get('post_delay_buf_count', len(dly_cells))} ({metrics.get('added_delay_buf_count', 0):+d})", "#ec4899", False),
        (f"Area: {metrics.get('post_std_cell_area_um2', 0):.2f} um^2", "#e2e8f0", False),
        (f"Util: {metrics.get('post_utilization_pct', 0):.2f}%", "#e2e8f0", False),
        (f"I/O Pins: {metrics.get('placed_io_pins', len(pins))} / {metrics.get('total_io_pins', len(pins))}", "#e2e8f0", False),
        ("", "#e2e8f0", False),
        ("Legend", "#38bdf8", True),
    ]
    for i, (txt, col, bold) in enumerate(info):
        lines.append(f'<text x="{ix:.2f}" y="{iy + i * 22:.2f}" fill="{col}" font-family="monospace" font-size="11.5" font-weight="{"bold" if bold else "normal"}">{html.escape(txt)}</text>')

    ly0 = iy + len(info) * 22
    for j, (label, col) in enumerate([
        ("Delay / Repair Buffers", "#ec4899"),
        ("CTS Clock Buffers", "#22c55e"),
        ("Sequential Sinks (FF)", "#f59e0b"),
        ("Combinational Logic", "#38bdf8"),
        ("reset / clk Pins", "#ef4444"),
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
    closed = "PASS" if metrics.get("timing_closed") else "FAIL"
    md = f"""# MNX-8 SKY130 HD — Post-CTS Timing Repair Report (Phase 6.22)

> **Scope:** Post-CTS setup & hold repair (`repair_timing -{metrics.get('repair_mode', 'setup+hold')}`), legalization, and pre-route verification with the **unmodified 50 ns SDC**. No global/detailed routing or post-route extraction was executed.

| Metric | Pre-Repair (Phase 6.21 CTS) | Post-Repair (Phase 6.22) |
|---|---:|---:|
| Setup Slack (ns) | {metrics.get('pre_setup_slack_ns', 'NA')} | {metrics.get('post_setup_slack_ns', 'NA')} |
| Hold Slack (ns) | {metrics.get('pre_hold_slack_ns', 'NA')} | {metrics.get('post_hold_slack_ns', 'NA')} |
| Total Standard Cells | {metrics.get('pre_total_instances', 0)} | {metrics.get('post_total_instances', 0)} ({metrics.get('added_instances', 0):+d}) |
| Delay / Buffer Cells | {metrics.get('pre_delay_buf_count', 0)} | {metrics.get('post_delay_buf_count', 0)} ({metrics.get('added_delay_buf_count', 0):+d}) |
| Standard-Cell Area (µm²) | {metrics.get('pre_std_cell_area_um2', 0):.4f} | {metrics.get('post_std_cell_area_um2', 0):.4f} |
| Core Utilization | {metrics.get('pre_utilization_pct', 0):.2f}% | {metrics.get('post_utilization_pct', 0):.2f}% |
| I/O Pins Placed | — | {metrics.get('placed_io_pins', 0)} / {metrics.get('total_io_pins', 0)} (expected {metrics.get('expected_io_pins', 45)}) |
| Legality (`check_placement`) | — | **`{metrics.get('legality_status', 'UNKNOWN')}`** |
| Pre-Route Timing Closure | — | **`{closed}`** |
| Warnings | — | {metrics.get('warning_count', 0)} |

![MNX-8 Post-CTS Repair](mnx8_post_cts_repaired.svg)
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
    print(f"Wrote SVG: {args.svg} ({len(comps)} cells, {len(pins)} pins)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
