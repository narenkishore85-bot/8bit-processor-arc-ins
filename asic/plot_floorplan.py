#!/usr/bin/env python3
"""
Generate a clean SVG floorplan visualization and Markdown summary from
OpenROAD DEF output and floorplan_metrics.json (stdlib only — zero GUI/deps).
"""

import argparse
import html
import json
import os
import re
import sys

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEFAULT_DEF = os.path.join(REPO_ROOT, "asic", "output", "floorplan", "mnx8_floorplan.def")
DEFAULT_METRICS = os.path.join(REPO_ROOT, "asic", "reports", "floorplan", "floorplan_metrics.json")
DEFAULT_SVG = os.path.join(REPO_ROOT, "asic", "reports", "floorplan", "mnx8_floorplan.svg")
DEFAULT_MD = os.path.join(REPO_ROOT, "asic", "reports", "floorplan", "floorplan_report.md")


def parse_def(def_path):
    txt = open(def_path, "r", encoding="utf-8", errors="replace").read()

    m_dbu = re.search(r"UNITS\s+DISTANCE\s+MICRONS\s+(\d+)", txt)
    dbu = float(m_dbu.group(1)) if m_dbu else 1000.0

    die = (0.0, 0.0, 400.0, 400.0)
    m_die = re.search(r"DIEAREA\s+\(\s*(-?\d+)\s+(-?\d+)\s*\)\s+\(\s*(-?\d+)\s+(-?\d+)\s*\)", txt)
    if m_die:
        die = tuple(float(m_die.group(i)) / dbu for i in range(1, 5))

    rows = []
    for m_row in re.finditer(r"^\s*ROW\s+\S+\s+\S+\s+(-?\d+)\s+(-?\d+)\s+(\S+)\s+DO\s+(\d+)\s+BY\s+(\d+)\s+STEP\s+(\d+)\s+(\d+)", txt, re.M):
        x0 = float(m_row.group(1)) / dbu
        y0 = float(m_row.group(2)) / dbu
        orient = m_row.group(3)
        do_cnt = int(m_row.group(4))
        step_x = float(m_row.group(6)) / dbu
        rows.append((x0, y0, do_cnt * step_x, orient))

    pins = []
    m_pins_block = re.search(r"PINS\s+\d+\s*;(.*?)END\s+PINS", txt, re.S)
    if m_pins_block:
        for entry in m_pins_block.group(1).split(";"):
            m_name = re.search(r"-\s+(\S+)\s+\+\s+NET", entry)
            m_dir = re.search(r"\+\s+DIRECTION\s+(\S+)", entry)
            m_pl = re.search(r"\+\s+(?:PLACED|FIXED)\s+\(\s*(-?\d+)\s+(-?\d+)\s*\)", entry)
            if m_name and m_pl:
                pins.append({
                    "name": m_name.group(1),
                    "dir": m_dir.group(1) if m_dir else "INOUT",
                    "x": float(m_pl.group(1)) / dbu,
                    "y": float(m_pl.group(2)) / dbu,
                })

    return dbu, die, rows, pins


def render_svg(die, rows, pins, metrics, out_svg):
    x0, y0, x1, y1 = die
    die_w = max(x1 - x0, 1.0)
    die_h = max(y1 - y0, 1.0)

    margin_left = 90
    margin_top = 80
    margin_right = 270
    margin_bottom = 80
    plot_size = 560.0
    scale = plot_size / max(die_w, die_h)

    svg_w = int(margin_left + die_w * scale + margin_right)
    svg_h = int(margin_top + die_h * scale + margin_bottom)

    def sx(x):
        return margin_left + (x - x0) * scale

    def sy(y):
        return margin_top + (y1 - y) * scale

    # Estimate core box from metrics or rows
    if metrics and "core_margin_um" in metrics:
        cm = float(metrics["core_margin_um"])
        cx0, cy0, cx1, cy1 = x0 + cm, y0 + cm, x1 - cm, y1 - cm
    elif rows:
        cx0 = min(r[0] for r in rows)
        cy0 = min(r[1] for r in rows)
        cx1 = max(r[0] + r[2] for r in rows)
        cy1 = max(r[1] for r in rows) + float(metrics.get("site_height_um", 2.72))
    else:
        cx0, cy0, cx1, cy1 = x0 + 10, y0 + 10, x1 - 10, y1 - 10

    row_h = float(metrics.get("site_height_um", 2.72)) if metrics else 2.72

    lines = [
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{svg_w}" height="{svg_h}" viewBox="0 0 {svg_w} {svg_h}">',
        '<rect width="100%" height="100%" fill="#0f172a"/>',
        f'<text x="{margin_left}" y="34" fill="#f8fafc" font-family="monospace" font-size="18" font-weight="bold">MNX-8 SKY130 HD — Initial Floorplan (Phase 6.18)</text>',
        f'<text x="{margin_left}" y="54" fill="#94a3b8" font-family="monospace" font-size="12">Floorplan only: die/core, unithd rows, tracks, and initial I/O pins (no placement/CTS/routing)</text>',
        # Die outline
        f'<rect x="{sx(x0):.2f}" y="{sy(y1):.2f}" width="{die_w * scale:.2f}" height="{die_h * scale:.2f}" fill="#1e293b" stroke="#38bdf8" stroke-width="2"/>',
        # Standard-cell rows
    ]

    for idx, (rx, ry, rw, _orient) in enumerate(rows):
        fill = "#16263f" if idx % 2 == 0 else "#1a304f"
        lines.append(
            f'<rect x="{sx(rx):.2f}" y="{sy(ry + row_h):.2f}" width="{rw * scale:.2f}" height="{max(row_h * scale, 0.8):.2f}" fill="{fill}" stroke="none"/>'
        )

    # Core outline
    lines.append(
        f'<rect x="{sx(cx0):.2f}" y="{sy(cy1):.2f}" width="{(cx1 - cx0) * scale:.2f}" height="{(cy1 - cy0) * scale:.2f}" fill="none" stroke="#22c55e" stroke-width="1.5" stroke-dasharray="6,4"/>'
    )

    # Pins
    for p in pins:
        px, py = sx(p["x"]), sy(p["y"])
        if p["name"] == "clk":
            color = "#f59e0b"
        elif p["name"] == "reset":
            color = "#ef4444"
        elif p["dir"] == "INPUT":
            color = "#06b6d4"
        else:
            color = "#a78bfa"
        lines.append(f'<circle cx="{px:.2f}" cy="{py:.2f}" r="3.5" fill="{color}" stroke="#0f172a" stroke-width="0.8"><title>{html.escape(p["name"])} ({html.escape(p["dir"])})</title></circle>')

    # Dimension callouts
    lines.append(
        f'<text x="{sx((x0 + x1) / 2):.2f}" y="{sy(y0) + 26:.2f}" text-anchor="middle" fill="#38bdf8" font-family="monospace" font-size="12">Die Width: {die_w:.2f} um</text>'
    )
    lines.append(
        f'<text x="36" y="{sy((y0 + y1) / 2):.2f}" text-anchor="middle" fill="#38bdf8" font-family="monospace" font-size="12" transform="rotate(-90 36 {sy((y0 + y1) / 2):.2f})">Die Height: {die_h:.2f} um</text>'
    )

    # Info panel on right
    info_x = margin_left + die_w * scale + 24
    info_y = margin_top + 16
    info_items = [
        ("Summary Metrics", "#38bdf8", True),
        (f"Die: {die_w:.2f} x {die_h:.2f} um", "#e2e8f0", False),
        (f"Core: {metrics.get('core_width_um', cx1 - cx0):.2f} x {metrics.get('core_height_um', cy1 - cy0):.2f} um", "#e2e8f0", False),
        (f"Margin: {metrics.get('core_margin_um', 0):.2f} um", "#e2e8f0", False),
        (f"Std-Cell Area: {metrics.get('std_cell_area_um2', 0):.2f} um^2", "#e2e8f0", False),
        (f"Target Util: {metrics.get('target_utilization_pct', 0):.1f}%", "#e2e8f0", False),
        (f"Actual Util: {metrics.get('actual_utilization_pct', 0):.2f}%", "#22c55e", False),
        (f"Instances: {metrics.get('instance_count', 0)}", "#e2e8f0", False),
        (f"Rows: {metrics.get('row_count', len(rows))}", "#e2e8f0", False),
        (f"Track Grids: {metrics.get('track_grid_count', 0)}", "#e2e8f0", False),
        (f"I/O Pins: {len(pins)}", "#e2e8f0", False),
        (f"Clock: {metrics.get('clock_mhz', 20.0):.2f} MHz", "#f59e0b", False),
        ("", "#e2e8f0", False),
        ("Legend", "#38bdf8", True),
    ]
    for i, (text, color, bold) in enumerate(info_items):
        weight = "bold" if bold else "normal"
        lines.append(
            f'<text x="{info_x:.2f}" y="{info_y + i * 22:.2f}" fill="{color}" font-family="monospace" font-size="12" font-weight="{weight}">{html.escape(text)}</text>'
        )

    legend_y = info_y + len(info_items) * 22
    for j, (label, color) in enumerate([
        ("Clock pin (clk)", "#f59e0b"),
        ("Reset pin", "#ef4444"),
        ("Input pins", "#06b6d4"),
        ("Output pins", "#a78bfa"),
    ]):
        ly = legend_y + j * 20
        lines.append(f'<circle cx="{info_x + 6:.2f}" cy="{ly - 4:.2f}" r="4" fill="{color}"/>')
        lines.append(f'<text x="{info_x + 18:.2f}" y="{ly:.2f}" fill="#cbd5e1" font-family="monospace" font-size="11">{html.escape(label)}</text>')

    lines.append("</svg>")
    os.makedirs(os.path.dirname(out_svg), exist_ok=True)
    with open(out_svg, "w", encoding="utf-8") as fh:
        fh.write("\n".join(lines) + "\n")


def write_markdown(metrics, out_md):
    os.makedirs(os.path.dirname(out_md), exist_ok=True)
    md = f"""# MNX-8 SKY130 HD — Initial Floorplan Report (Phase 6.18)

> **Scope:** OpenROAD floorplanning **only** (`read_lef`, `read_liberty`, `read_verilog`, `read_sdc`, `initialize_floorplan`, `make_tracks`, initial `place_pins`, `write_db`, `write_def`). No placement, CTS, or routing was executed.

| Metric | Value |
|---|---:|
| Top Module | `{metrics.get('top_module', 'processor_top')}` |
| Standard-Cell Site | `{metrics.get('site', 'unithd')}` ({metrics.get('site_width_um', 0):.3f} × {metrics.get('site_height_um', 0):.3f} µm) |
| Die Dimensions | {metrics.get('die_width_um', 0):.2f} × {metrics.get('die_height_um', 0):.2f} µm ({metrics.get('die_area_um2', 0):.2f} µm²) |
| Core Dimensions | {metrics.get('core_width_um', 0):.2f} × {metrics.get('core_height_um', 0):.2f} µm ({metrics.get('core_area_um2', 0):.2f} µm²) |
| Core Margin | {metrics.get('core_margin_um', 0):.2f} µm |
| Standard-Cell Area | {metrics.get('std_cell_area_um2', 0):.4f} µm² |
| Target Utilization | {metrics.get('target_utilization_pct', 0):.2f}% |
| Actual Utilization | {metrics.get('actual_utilization_pct', 0):.2f}% |
| Aspect Ratio | {metrics.get('aspect_ratio', 1.0):.2f} |
| Instance Count | {metrics.get('instance_count', 0)} |
| Standard-Cell Rows | {metrics.get('row_count', 0)} |
| Track Grids | {metrics.get('track_grid_count', 0)} |
| I/O Pins (placed / total) | {metrics.get('placed_pin_count', 0)} / {metrics.get('io_pin_count', 0)} |
| Clock Constraint | {metrics.get('clock_period_ns', 50.0):.2f} ns ({metrics.get('clock_mhz', 20.0):.2f} MHz) |
| Pin Placement Status | `{metrics.get('pin_placement_status', 'unknown')}` |
| Warnings | {metrics.get('warning_count', 0)} |

![MNX-8 Floorplan](mnx8_floorplan.svg)
"""
    with open(out_md, "w", encoding="utf-8") as fh:
        fh.write(md)


def main():
    parser = argparse.ArgumentParser(description="Generate SVG floorplan visualization from OpenROAD DEF.")
    parser.add_argument("--def", dest="def_path", default=DEFAULT_DEF)
    parser.add_argument("--metrics", default=DEFAULT_METRICS)
    parser.add_argument("--svg", default=DEFAULT_SVG)
    parser.add_argument("--md", default=DEFAULT_MD)
    args = parser.parse_args()

    if not os.path.isfile(args.def_path):
        print(f"[ERROR] DEF file not found: {args.def_path}", file=sys.stderr)
        return 1

    metrics = {}
    if os.path.isfile(args.metrics):
        metrics = json.load(open(args.metrics, "r", encoding="utf-8"))

    _dbu, die, rows, pins = parse_def(args.def_path)
    render_svg(die, rows, pins, metrics, args.svg)
    write_markdown(metrics, args.md)
    print(f"Wrote SVG visualization: {args.svg} ({len(rows)} rows, {len(pins)} pins)")
    print(f"Wrote Markdown report  : {args.md}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
