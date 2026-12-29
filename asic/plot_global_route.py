#!/usr/bin/env python3
"""
Parse OpenROAD global-routing logs, routing guides, and DEF to generate:
  - Routing & congestion statistics (gr_routing_stats.json)
  - Congestion heatmap SVG visualization (mnx8_global_route.svg)
  - Markdown summary report (gr_report.md)
(stdlib only — zero GUI/pip dependencies).
"""

import argparse
import html
import json
import os
import re
import sys

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEFAULT_DEF = os.path.join(REPO_ROOT, "asic", "output", "global_route", "mnx8_global_route.def")
DEFAULT_GUIDE = os.path.join(REPO_ROOT, "asic", "output", "global_route", "mnx8_route.guide")
DEFAULT_LOG = os.path.join(REPO_ROOT, "asic", "reports", "global_route", "openroad_global_route.log")
DEFAULT_METRICS = os.path.join(REPO_ROOT, "asic", "reports", "global_route", "gr_metrics.json")
DEFAULT_SVG = os.path.join(REPO_ROOT, "asic", "reports", "global_route", "mnx8_global_route.svg")
DEFAULT_MD = os.path.join(REPO_ROOT, "asic", "reports", "global_route", "gr_report.md")
DEFAULT_RSTATS = os.path.join(REPO_ROOT, "asic", "reports", "global_route", "gr_routing_stats.json")


def parse_def(def_path):
    txt = open(def_path, "r", encoding="utf-8", errors="replace").read()
    m_dbu = re.search(r"UNITS\s+DISTANCE\s+MICRONS\s+(\d+)", txt)
    dbu = float(m_dbu.group(1)) if m_dbu else 1000.0

    die = (0.0, 0.0, 400.0, 400.0)
    m_die = re.search(r"DIEAREA\s+\(\s*(-?\d+)\s+(-?\d+)\s*\)\s+\(\s*(-?\d+)\s+(-?\d+)\s*\)", txt)
    if m_die:
        die = tuple(float(m_die.group(i)) / dbu for i in range(1, 5))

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

    return dbu, die, comps, pins


def parse_guide_density(guide_path, dbu, die, nx=24, ny=24):
    """Bin global-routing guide rectangles into an (nx x ny) congestion/density grid."""
    grid = [[0 for _ in range(nx)] for _ in range(ny)]
    if not os.path.isfile(guide_path):
        return grid, 0

    x0, y0, x1, y1 = die
    dw = max(x1 - x0, 1.0)
    dh = max(y1 - y0, 1.0)
    rect_cnt = 0

    rect_re = re.compile(r"^\s*(-?\d+)\s+(-?\d+)\s+(-?\d+)\s+(-?\d+)\s+(met\d+)\s*$")
    with open(guide_path, "r", encoding="utf-8", errors="replace") as fh:
        for line in fh:
            m = rect_re.match(line)
            if not m:
                continue
            rect_cnt += 1
            gx0 = float(m.group(1)) / dbu
            gy0 = float(m.group(2)) / dbu
            gx1 = float(m.group(3)) / dbu
            gy1 = float(m.group(4)) / dbu
            ix0 = max(0, min(nx - 1, int(((gx0 - x0) / dw) * nx)))
            ix1 = max(0, min(nx - 1, int(((gx1 - x0) / dw) * nx)))
            iy0 = max(0, min(ny - 1, int(((gy0 - y0) / dh) * ny)))
            iy1 = max(0, min(ny - 1, int(((gy1 - y0) / dh) * ny)))
            for iy in range(iy0, iy1 + 1):
                for ix in range(ix0, ix1 + 1):
                    grid[iy][ix] += 1
    return grid, rect_cnt


def parse_gr_log(log_path):
    """Extract OpenROAD GRT layer resource, overflow, and wirelength metrics."""
    info = {
        "layers": [],
        "total_wirelength_um": None,
        "total_capacity": 0,
        "total_demand": 0,
        "total_overflow": 0,
        "horiz_capacity": 0,
        "horiz_demand": 0,
        "vert_capacity": 0,
        "vert_demand": 0,
    }
    if not os.path.isfile(log_path):
        return info

    txt = open(log_path, "r", encoding="utf-8", errors="replace").read()
    # Match OpenROAD GRT resource rows: e.g. "met1     Horiz   0   0   0.00%   0 /  0" or similar
    layer_re = re.compile(
        r"^(met\d+)\s+(Horiz|Vert)\s+(\d+)\s+(\d+)\s+([0-9.]+%)\s+(\d+)\s*/\s*(\d+)",
        re.M,
    )
    for m in layer_re.finditer(txt):
        layer, direction, cap, usage, util, ovf, max_ovf = (
            m.group(1), m.group(2), int(m.group(3)), int(m.group(4)),
            m.group(5), int(m.group(6)), int(m.group(7))
        )
        info["layers"].append({
            "layer": layer,
            "direction": direction,
            "capacity": cap,
            "demand": usage,
            "utilization": util,
            "overflow": ovf,
            "max_h_v": max_ovf,
        })
        info["total_capacity"] += cap
        info["total_demand"] += usage
        info["total_overflow"] += ovf
        if direction == "Horiz":
            info["horiz_capacity"] += cap
            info["horiz_demand"] += usage
        else:
            info["vert_capacity"] += cap
            info["vert_demand"] += usage

    m_tot = re.search(r"^Total\s+(\d+)\s+(\d+)\s+([0-9.]+%)\s+(\d+)", txt, re.M)
    if m_tot:
        info["total_capacity"] = int(m_tot.group(1))
        info["total_demand"] = int(m_tot.group(2))
        info["total_utilization"] = m_tot.group(3)
        info["total_overflow"] = int(m_tot.group(4))
    elif info["total_capacity"] > 0:
        info["total_utilization"] = f"{100.0 * info['total_demand'] / info['total_capacity']:.2f}%"
    else:
        info["total_utilization"] = "NA"

    m_wl = re.search(r"Total wirelength:\s*([0-9.]+)\s*um", txt)
    if m_wl:
        info["total_wirelength_um"] = float(m_wl.group(1))

    return info


def heat_color(val, max_val):
    if max_val <= 0 or val <= 0:
        return "#1e293b"
    t = min(1.0, val / float(max_val))
    if t < 0.33:
        return "#0ea5e9"
    if t < 0.66:
        return "#f59e0b"
    return "#ef4444"


def render_svg(die, grid, comps, pins, metrics, rstats, out_svg):
    x0, y0, x1, y1 = die
    die_w, die_h = max(x1 - x0, 1.0), max(y1 - y0, 1.0)
    ml, mt, mr, mb = 80, 76, 330, 70
    scale = 560.0 / max(die_w, die_h)
    svg_w = int(ml + die_w * scale + mr)
    svg_h = int(mt + die_h * scale + mb)

    sx = lambda x: ml + (x - x0) * scale
    sy = lambda y: mt + (y1 - y) * scale

    ny = len(grid)
    nx = len(grid[0]) if ny else 1
    max_g = max((v for row in grid for v in row), default=1)
    cell_w = (die_w * scale) / nx
    cell_h = (die_h * scale) / ny

    lines = [
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{svg_w}" height="{svg_h}" viewBox="0 0 {svg_w} {svg_h}">',
        '<rect width="100%" height="100%" fill="#0f172a"/>',
        f'<text x="{ml}" y="32" fill="#f8fafc" font-family="monospace" font-size="17" font-weight="bold">MNX-8 SKY130 HD — Global Routing &amp; Congestion (Phase 6.23)</text>',
        f'<text x="{ml}" y="52" fill="#94a3b8" font-family="monospace" font-size="11.5">Routing guide density heatmap + post-GR timing (no detailed routing)</text>',
        f'<rect x="{sx(x0):.2f}" y="{sy(y1):.2f}" width="{die_w * scale:.2f}" height="{die_h * scale:.2f}" fill="#1e293b" stroke="#38bdf8" stroke-width="2"/>',
    ]

    for iy in range(ny):
        for ix in range(nx):
            val = grid[iy][ix]
            if val > 0:
                col = heat_color(val, max_g)
                op = 0.25 + 0.55 * min(1.0, val / float(max(max_g, 1)))
                rx = ml + ix * cell_w
                ry = mt + (ny - 1 - iy) * cell_h
                lines.append(f'<rect x="{rx:.2f}" y="{ry:.2f}" width="{cell_w:.2f}" height="{cell_h:.2f}" fill="{col}" fill-opacity="{op:.2f}"/>')

    for name, direction, px, py in pins:
        col = "#facc15" if name == "clk" else "#ef4444" if name == "reset" else "#06b6d4" if direction == "INPUT" else "#a78bfa"
        lines.append(f'<circle cx="{sx(px):.2f}" cy="{sy(py):.2f}" r="3.2" fill="{col}"/>')

    ix = ml + die_w * scale + 24
    iy = mt + 14
    closed = bool(metrics.get("timing_closed", False))
    wl = rstats.get("total_wirelength_um")
    wl_str = f"{wl:.1f} um" if wl is not None else "NA"
    info = [
        ("Global Route Metrics", "#38bdf8", True),
        (f"Post-GR Closure: {'PASS' if closed else 'FAIL'}", "#22c55e" if closed else "#ef4444", True),
        (f"Setup Slack: {metrics.get('post_gr_setup_slack_ns', 'NA')} ns", "#e2e8f0", False),
        (f"Hold Slack : {metrics.get('post_gr_hold_slack_ns', 'NA')} ns", "#e2e8f0", False),
        (f"Total Overflow: {rstats.get('total_overflow', 'NA')}", "#22c55e" if rstats.get("total_overflow", 0) == 0 else "#ef4444", False),
        (f"Resource Util : {rstats.get('total_utilization', 'NA')}", "#e2e8f0", False),
        (f"Est. Wirelen  : {wl_str}", "#e2e8f0", False),
        (f"Guide Nets    : {metrics.get('routed_guide_nets', 0)} / {metrics.get('total_nets', 0)}", "#e2e8f0", False),
        (f"Total Cells   : {metrics.get('total_instances', len(comps))}", "#e2e8f0", False),
        (f"I/O Pins      : {metrics.get('placed_io_pins', len(pins))} / {metrics.get('total_io_pins', len(pins))}", "#e2e8f0", False),
        ("", "#e2e8f0", False),
        ("Guide Density Legend", "#38bdf8", True),
    ]
    for i, (txt, col, bold) in enumerate(info):
        lines.append(f'<text x="{ix:.2f}" y="{iy + i * 22:.2f}" fill="{col}" font-family="monospace" font-size="11.5" font-weight="{"bold" if bold else "normal"}">{html.escape(txt)}</text>')

    ly0 = iy + len(info) * 22
    for j, (label, col) in enumerate([
        ("High Guide Density (>66%)", "#ef4444"),
        ("Medium Guide Density (33-66%)", "#f59e0b"),
        ("Low Guide Density (<33%)", "#0ea5e9"),
        ("clk / reset I/O Pins", "#facc15"),
    ]):
        ly = ly0 + j * 20
        lines.append(f'<rect x="{ix:.2f}" y="{ly - 8:.2f}" width="10" height="8" fill="{col}"/>')
        lines.append(f'<text x="{ix + 16:.2f}" y="{ly:.2f}" fill="#cbd5e1" font-family="monospace" font-size="11">{label}</text>')

    lines.append("</svg>")
    os.makedirs(os.path.dirname(out_svg), exist_ok=True)
    with open(out_svg, "w", encoding="utf-8") as fh:
        fh.write("\n".join(lines) + "\n")


def write_markdown(metrics, rstats, rect_cnt, out_md):
    os.makedirs(os.path.dirname(out_md), exist_ok=True)
    closed = "PASS" if metrics.get("timing_closed") else "FAIL"
    wl = rstats.get("total_wirelength_um")
    wl_str = f"{wl:.2f} µm" if wl is not None else "NA"

    layer_rows = []
    for lr in rstats.get("layers", []):
        layer_rows.append(
            f"| {lr['layer']} | {lr['direction']} | {lr['capacity']} | {lr['demand']} | {lr['utilization']} | {lr['overflow']} |"
        )
    layer_tbl = "\n".join(layer_rows) if layer_rows else "| *(No per-layer GRT table parsed from log)* | — | — | — | — | — |"

    md = f"""# MNX-8 SKY130 HD — Global Routing & Congestion Report (Phase 6.23)

> **Scope:** OpenROAD global routing (`global_route`), `estimate_parasitics -global_routing`, and post-global-route timing/DRV reporting on the Phase 6.22 repaired database (`mnx8_post_cts_repaired.odb`). Detailed routing, DRC/LVS, and final ASIC signoff are not performed here.

## Summary Metrics

| Metric | Value |
|---|---|
| Post-GR Setup Slack | {metrics.get('post_gr_setup_slack_ns', 'NA')} ns (TNS: {metrics.get('post_gr_setup_tns_ns', 'NA')} ns) |
| Post-GR Hold Slack | {metrics.get('post_gr_hold_slack_ns', 'NA')} ns (TNS: {metrics.get('post_gr_hold_tns_ns', 'NA')} ns) |
| Post-GR Timing Closure | **`{closed}`** |
| Horizontal Capacity / Demand | {rstats.get('horiz_capacity', 0)} / {rstats.get('horiz_demand', 0)} |
| Vertical Capacity / Demand | {rstats.get('vert_capacity', 0)} / {rstats.get('vert_demand', 0)} |
| Total Routing Resources / Demand | {rstats.get('total_capacity', 0)} / {rstats.get('total_demand', 0)} ({rstats.get('total_utilization', 'NA')}) |
| Total Routing Overflow | **{rstats.get('total_overflow', 0)}** |
| Estimated Signal Wirelength | {wl_str} |
| Routed Guide Nets / Rectangles | {metrics.get('routed_guide_nets', 0)} / {metrics.get('total_nets', 0)} ({rect_cnt} guide rects) |
| Standard Cells / Utilization | {metrics.get('total_instances', 0)} / {metrics.get('utilization_pct', 0):.2f}% |
| I/O Pins Placed | {metrics.get('placed_io_pins', 0)} / {metrics.get('total_io_pins', 0)} |

## Per-Layer Routing Resource Table

| Layer | Direction | Capacity | Demand | Utilization | Overflow |
|---|---|---:|---:|---:|---:|
{layer_tbl}

![MNX-8 Global Route Congestion Heatmap](mnx8_global_route.svg)
"""
    with open(out_md, "w", encoding="utf-8") as fh:
        fh.write(md)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--def", dest="def_path", default=DEFAULT_DEF)
    parser.add_argument("--guide", default=DEFAULT_GUIDE)
    parser.add_argument("--log", default=DEFAULT_LOG)
    parser.add_argument("--metrics", default=DEFAULT_METRICS)
    parser.add_argument("--rstats", default=DEFAULT_RSTATS)
    parser.add_argument("--svg", default=DEFAULT_SVG)
    parser.add_argument("--md", default=DEFAULT_MD)
    args = parser.parse_args()

    if not os.path.isfile(args.def_path):
        print(f"[ERROR] DEF not found: {args.def_path}", file=sys.stderr)
        return 1
    metrics = json.load(open(args.metrics, "r", encoding="utf-8")) if os.path.isfile(args.metrics) else {}
    dbu, die, comps, pins = parse_def(args.def_path)
    grid, rect_cnt = parse_guide_density(args.guide, dbu, die)
    rstats = parse_gr_log(args.log)
    rstats["guide_rect_count"] = rect_cnt

    os.makedirs(os.path.dirname(args.rstats), exist_ok=True)
    with open(args.rstats, "w", encoding="utf-8") as fh:
        json.dump(rstats, fh, indent=2)

    render_svg(die, grid, comps, pins, metrics, rstats, args.svg)
    write_markdown(metrics, rstats, rect_cnt, args.md)
    print(f"Wrote SVG: {args.svg} ({rect_cnt} guide rects, overflow={rstats.get('total_overflow')})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
