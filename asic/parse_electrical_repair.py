#!/usr/bin/env python3
"""
Parse Phase 6.27 pre/post electrical repair reports and generate:
  - asic/reports/electrical_repair/er_full_audit.json
  - asic/reports/electrical_repair/er_report.md
(stdlib only — zero GUI/pip dependencies).
"""

import json
import os
import re
import sys

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RPT_DIR = os.path.join(REPO_ROOT, "asic", "reports", "electrical_repair")


def parse_drv(path):
    res = {"max_slew": 0, "max_cap": 0, "max_fanout": 0, "violators": []}
    if not os.path.isfile(path):
        return res
    section = None
    row_re = re.compile(
        r"^\s*(\S+)\s+([0-9.eE+-]+)\s+([0-9.eE+-]+)\s+([+-]?[0-9.eE+-]+)\s+\(VIOLATED\)"
    )
    for raw in open(path, "r", encoding="utf-8", errors="replace"):
        s = raw.strip()
        if s.startswith("max slew"):
            section = "max_slew"
        elif s.startswith("max capacitance"):
            section = "max_cap"
        elif s.startswith("max fanout"):
            section = "max_fanout"
        else:
            m = row_re.match(raw)
            if m and section:
                res[section] += 1
                res["violators"].append({
                    "type": section,
                    "pin": m.group(1),
                    "limit": m.group(2),
                    "actual": m.group(3),
                    "slack": m.group(4),
                })
    return res


def parse_drt_drc(log_path):
    if not os.path.isfile(log_path):
        return None
    txt = open(log_path, "r", encoding="utf-8", errors="replace").read()
    m = re.findall(r"Number of violations\s*=\s*(\d+)", txt)
    return int(m[-1]) if m else None


def main():
    m_path = os.path.join(RPT_DIR, "er_metrics.json")
    if not os.path.isfile(m_path):
        print(f"[ERROR] Missing {m_path}", file=sys.stderr)
        return 1

    m = json.load(open(m_path, "r", encoding="utf-8"))
    pre_drv = parse_drv(os.path.join(RPT_DIR, "er_pre_drv.rpt"))
    post_drv = parse_drv(os.path.join(RPT_DIR, "er_post_drv.rpt"))
    drc_cnt = parse_drt_drc(os.path.join(RPT_DIR, "openroad_electrical_repair.log"))

    timing_closed = (
        float(m["post_setup_slack_ns"]) >= 0.0
        and float(m["post_hold_slack_ns"]) >= 0.0
        and m["post_setup_violating_endpoints"] == 0
        and m["post_hold_violating_endpoints"] == 0
    )
    electrical_closed = (
        post_drv["max_slew"] == 0
        and post_drv["max_cap"] == 0
        and post_drv["max_fanout"] == 0
    )
    routing_clean = (
        m["post_unplaced_instances"] == 0
        and m["post_unrouted_nets"] == 0
        and drc_cnt == 0
    )

    audit = {
        **m,
        "pre_drv": pre_drv,
        "post_drv": post_drv,
        "post_drt_drc_violations": drc_cnt,
        "timing_closed": timing_closed,
        "electrical_closed": electrical_closed,
        "routing_clean": routing_clean,
    }
    with open(os.path.join(RPT_DIR, "er_full_audit.json"), "w", encoding="utf-8") as fh:
        json.dump(audit, fh, indent=2)

    viol_txt = open(os.path.join(RPT_DIR, "er_violating_nets.rpt"), "r", encoding="utf-8", errors="replace").read().strip() \
        if os.path.isfile(os.path.join(RPT_DIR, "er_violating_nets.rpt")) else "Not available"

    md = f"""# MNX-8 SKY130 HD — Post-Route Electrical Repair Report (Phase 6.27)

> **Scope:** Targeted `repair_design`, placement legalization, incremental re-routing, OpenRCX re-extraction, and single-corner (`tt_025C_1v80`) post-repair STA. Multi-corner signoff and Magic/KLayout DRC/LVS are not claimed here.

## Before vs. After Comparison

| Metric | Pre-Repair (Phase 6.25/6.26) | Post-Repair (Phase 6.27) |
|---|---:|---:|
| Setup Worst Slack (ns) | {m['pre_setup_slack_ns']} (ep={m['pre_setup_violating_endpoints']}) | **{m['post_setup_slack_ns']}** (ep={m['post_setup_violating_endpoints']}) |
| Hold Worst Slack (ns) | {m['pre_hold_slack_ns']} (ep={m['pre_hold_violating_endpoints']}) | **{m['post_hold_slack_ns']}** (ep={m['post_hold_violating_endpoints']}) |
| `max_slew` Violations | {pre_drv['max_slew']} | **{post_drv['max_slew']}** |
| `max_capacitance` Violations | {pre_drv['max_cap']} | **{post_drv['max_cap']}** |
| `max_fanout` Violations | {pre_drv['max_fanout']} | **{post_drv['max_fanout']}** |
| Standard Cells | {m['pre_instances']} | {m['post_instances']} ({m['post_instances'] - m['pre_instances']:+d}) |
| Std-Cell Area (µm²) | {m['pre_std_cell_area_um2']:.4f} | {m['post_std_cell_area_um2']:.4f} ({m['post_std_cell_area_um2'] - m['pre_std_cell_area_um2']:+.4f}) |
| Routed / Unrouted Nets | — | {m['post_routed_nets']} / **{m['post_unrouted_nets']}** |
| Router DRC (`DRT-0199`) | — | **{drc_cnt}** |
| Timing Closure / Electrical Closure | — | **`{timing_closed}`** / **`{electrical_closed}`** |

## Pre-Repair Violating Nets Inspection (`er_violating_nets.rpt`)

```text
{viol_txt}
```
"""
    with open(os.path.join(RPT_DIR, "er_report.md"), "w", encoding="utf-8") as fh:
        fh.write(md)
    print(f"Phase 6.27 Audit: timing_closed={timing_closed}, electrical_closed={electrical_closed}, routing_clean={routing_clean}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
