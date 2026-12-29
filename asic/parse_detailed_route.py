#!/usr/bin/env python3
"""
Parse OpenROAD detailed-routing logs, DRC report, and DEF to generate:
  - Detailed-routing statistics (dr_routing_stats.json)
  - Markdown summary report (dr_report.md)
(stdlib only — zero GUI/pip dependencies).
"""

import argparse
import json
import os
import re
import sys

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEFAULT_LOG = os.path.join(REPO_ROOT, "asic", "reports", "detailed_route", "openroad_detailed_route.log")
DEFAULT_DRC = os.path.join(REPO_ROOT, "asic", "reports", "detailed_route", "dr_drc.rpt")
DEFAULT_METRICS = os.path.join(REPO_ROOT, "asic", "reports", "detailed_route", "dr_metrics.json")
DEFAULT_OUT_JSON = os.path.join(REPO_ROOT, "asic", "reports", "detailed_route", "dr_routing_stats.json")
DEFAULT_OUT_MD = os.path.join(REPO_ROOT, "asic", "reports", "detailed_route", "dr_report.md")


def parse_dr_log_text(txt):
    """Extract TritonRoute final DRC count, wirelength, and via count from OpenROAD log."""
    info = {
        "drt_completed": False,
        "drc_violations": None,
        "total_wirelength_um": None,
        "total_vias": None,
    }

    # Final violation count: "[INFO DRT-0199] Number of violations = 0."
    m_drc = re.findall(r"Number of violations\s*=\s*(\d+)", txt)
    if m_drc:
        info["drc_violations"] = int(m_drc[-1])
        info["drt_completed"] = True

    # Wirelength: "Total wire length = 345678 um." or "Total wire length on LAYER = ..."
    m_wl = re.findall(r"Total wire length\s*=\s*([0-9.]+)\s*um", txt)
    if m_wl:
        info["total_wirelength_um"] = float(m_wl[-1])

    # Vias: "Total number of vias = 12345."
    m_via = re.findall(r"Total number of vias\s*=\s*(\d+)", txt)
    if m_via:
        info["total_vias"] = int(m_via[-1])

    return info


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--log", default=DEFAULT_LOG)
    parser.add_argument("--drc", default=DEFAULT_DRC)
    parser.add_argument("--metrics", default=DEFAULT_METRICS)
    parser.add_argument("--out-json", default=DEFAULT_OUT_JSON)
    parser.add_argument("--out-md", default=DEFAULT_OUT_MD)
    args = parser.parse_args()

    if not os.path.isfile(args.log):
        print(f"[ERROR] Detailed-route log not found: {args.log}", file=sys.stderr)
        return 1

    log_txt = open(args.log, "r", encoding="utf-8", errors="replace").read()
    dr_stats = parse_dr_log_text(log_txt)
    metrics = json.load(open(args.metrics, "r", encoding="utf-8")) if os.path.isfile(args.metrics) else {}

    drc_file_exists = os.path.isfile(args.drc)
    drc_file_size = os.path.getsize(args.drc) if drc_file_exists else 0
    dr_stats["drc_report_exists"] = drc_file_exists
    dr_stats["drc_report_bytes"] = drc_file_size

    os.makedirs(os.path.dirname(args.out_json), exist_ok=True)
    with open(args.out_json, "w", encoding="utf-8") as fh:
        json.dump(dr_stats, fh, indent=2)

    wl_str = f"{dr_stats['total_wirelength_um']:.2f} µm" if dr_stats["total_wirelength_um"] is not None else "NA"
    via_str = str(dr_stats["total_vias"]) if dr_stats["total_vias"] is not None else "NA"
    drc_str = str(dr_stats["drc_violations"]) if dr_stats["drc_violations"] is not None else "NA"

    md = f"""# MNX-8 SKY130 HD — Detailed Routing Report (Phase 6.24)

> **Scope:** OpenROAD `pin_access` + `detailed_route` (TritonRoute) on the Phase 6.23 global-route database (`mnx8_global_route.odb`). Magic/KLayout signoff DRC/LVS and post-route SPEF STA are not performed in this phase.

| Metric | Value |
|---|---|
| Detailed Routing Completed | **`{dr_stats['drt_completed']}`** |
| Total Signal/Clock Nets | {metrics.get('total_nets', 'NA')} |
| Routed Nets | {metrics.get('routed_nets', 'NA')} |
| Unrouted Nets | **{metrics.get('unrouted_nets', 'NA')}** |
| Router DRC Violations (`DRT-0199`) | **{drc_str}** |
| Total Wirelength | {wl_str} |
| Total Vias | {via_str} |
| Placed Cells | {metrics.get('placed_instances', 'NA')} / {metrics.get('total_instances', 'NA')} |
| I/O Pins Placed | {metrics.get('placed_io_pins', 'NA')} / {metrics.get('total_io_pins', 'NA')} |
| `dr_drc.rpt` Size | {drc_file_size} bytes |
"""
    with open(args.out_md, "w", encoding="utf-8") as fh:
        fh.write(md)

    print(f"Detailed Route Stats: completed={dr_stats['drt_completed']}, drc={drc_str}, wirelength={wl_str}, vias={via_str}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
