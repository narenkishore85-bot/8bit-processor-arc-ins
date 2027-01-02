#!/usr/bin/env python3
"""
Parse Phase 6.26 Post-Route STA reports:
  - Timing metrics (setup/hold WNS, TNS, violating endpoints)
  - Electrical DRV violations (max_slew, max_capacitance, max_fanout)
  - SPEF parasitic annotation coverage (distinguishing clkload* CTS dummy loads)
  - Separate timing_closed, electrical_closed, and overall_signoff_status
  - Comparison against Phase 6.23 Global-Route timing
"""

import json
import os
import re
import sys

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
STA_DIR = os.path.join(REPO_ROOT, "asic", "reports", "post_route_sta")
GR_METRICS = os.path.join(REPO_ROOT, "asic", "reports", "global_route", "gr_metrics.json")
OUT_MD = os.path.join(STA_DIR, "pr_sta_report.md")
OUT_FULL_JSON = os.path.join(STA_DIR, "pr_sta_full_audit.json")


def extract_first_slack(path):
    if not os.path.isfile(path):
        return "NA"
    txt = open(path, "r", encoding="utf-8", errors="replace").read()
    m = re.search(r"^\s*([+-]?[0-9.]+)\s+slack\s+\(", txt, re.M)
    return m.group(1) if m else "NA"


def parse_drv_report(path):
    """Parse OpenSTA report_check_types -max_slew -max_capacitance -max_fanout -violators."""
    res = {
        "max_slew_violations": 0,
        "max_cap_violations": 0,
        "max_fanout_violations": 0,
        "slew_violators": [],
        "cap_violators": [],
        "fanout_violators": [],
    }
    if not os.path.isfile(path):
        return res

    txt = open(path, "r", encoding="utf-8", errors="replace").read()
    section = None
    row_re = re.compile(
        r"^\s*(\S+)\s+([0-9.eE+-]+)\s+([0-9.eE+-]+)\s+([+-]?[0-9.eE+-]+)\s+\(VIOLATED\)"
    )
    for raw in txt.splitlines():
        s = raw.strip()
        if s.startswith("max slew"):
            section = "slew"
            continue
        if s.startswith("max capacitance"):
            section = "cap"
            continue
        if s.startswith("max fanout"):
            section = "fanout"
            continue
        m = row_re.match(raw)
        if m and section:
            entry = {
                "pin": m.group(1),
                "limit": m.group(2),
                "actual": m.group(3),
                "slack": m.group(4),
            }
            if section == "slew":
                res["max_slew_violations"] += 1
                res["slew_violators"].append(entry)
            elif section == "cap":
                res["max_cap_violations"] += 1
                res["cap_violators"].append(entry)
            elif section == "fanout":
                res["max_fanout_violations"] += 1
                res["fanout_violators"].append(entry)
    return res


def parse_spef_annotation(path):
    """Parse OpenSTA report_parasitic_annotation -report_unannotated output."""
    res = {
        "unannotated_drivers": [],
        "unannotated_clkload_drivers": 0,
        "unannotated_non_clkload_drivers": 0,
        "raw_text": "",
    }
    if not os.path.isfile(path):
        return res

    txt = open(path, "r", encoding="utf-8", errors="replace").read()
    res["raw_text"] = txt.strip()
    in_unann = False
    for raw in txt.splitlines():
        s = raw.strip()
        if "unannotated" in s.lower() and ("driver" in s.lower() or "pin" in s.lower() or "net" in s.lower()):
            in_unann = True
            continue
        if in_unann and s and not s.startswith("-"):
            if s.startswith("Found "):
                continue
            res["unannotated_drivers"].append(s)
            if "clkload" in s:
                res["unannotated_clkload_drivers"] += 1
            else:
                res["unannotated_non_clkload_drivers"] += 1
    return res


def main():
    m_path = os.path.join(STA_DIR, "pr_sta_metrics.json")
    if not os.path.isfile(m_path):
        print(f"[ERROR] Missing {m_path}", file=sys.stderr)
        return 1

    pr = json.load(open(m_path, "r", encoding="utf-8"))
    gr = json.load(open(GR_METRICS, "r", encoding="utf-8")) if os.path.isfile(GR_METRICS) else {}

    drv = parse_drv_report(os.path.join(STA_DIR, "pr_sta_drv.rpt"))
    ann = parse_spef_annotation(os.path.join(STA_DIR, "pr_sta_spef_annotation.rpt"))

    r2r_setup = extract_first_slack(os.path.join(STA_DIR, "pr_sta_reg2reg_setup.rpt"))
    r2r_hold = extract_first_slack(os.path.join(STA_DIR, "pr_sta_reg2reg_hold.rpt"))

    timing_closed = bool(
        pr.get("timing_closed")
        and pr.get("setup_violating_endpoints", -1) == 0
        and pr.get("hold_violating_endpoints", -1) == 0
    )
    electrical_closed = (
        drv["max_slew_violations"] == 0
        and drv["max_cap_violations"] == 0
        and drv["max_fanout_violations"] == 0
    )
    overall_status = (
        "SINGLE_CORNER_CLEAN (not multi-corner signoff)"
        if (timing_closed and electrical_closed)
        else "FAIL_ELECTRICAL_DRV" if timing_closed
        else "FAIL_TIMING"
    )

    audit = {
        **pr,
        "timing_closed": timing_closed,
        "electrical_closed": electrical_closed,
        "overall_signoff_status": overall_status,
        "drv": {
            "max_slew_violations": drv["max_slew_violations"],
            "max_cap_violations": drv["max_cap_violations"],
            "max_fanout_violations": drv["max_fanout_violations"],
            "slew_violators": drv["slew_violators"],
            "cap_violators": drv["cap_violators"],
            "fanout_violators": drv["fanout_violators"],
        },
        "spef_annotation": {
            "unannotated_clkload_drivers": ann["unannotated_clkload_drivers"],
            "unannotated_non_clkload_drivers": ann["unannotated_non_clkload_drivers"],
        },
    }
    with open(OUT_FULL_JSON, "w", encoding="utf-8") as fh:
        json.dump(audit, fh, indent=2)

    drv_rows = []
    for kind, vlist in (("max_slew", drv["slew_violators"]), ("max_cap", drv["cap_violators"]), ("max_fanout", drv["fanout_violators"])):
        for v in vlist:
            drv_rows.append(f"| {kind} | `{v['pin']}` | {v['limit']} | {v['actual']} | {v['slack']} |")
    drv_tbl = "\n".join(drv_rows) if drv_rows else "| *(None)* | — | — | — | — |"

    md = f"""# MNX-8 SKY130 HD — Post-Route STA Report (Phase 6.26)

> **Scope:** Single-corner (`tt_025C_1v80`, `1.8 V`, `25 °C`) post-route STA using Phase 6.25 OpenRCX SPEF (`mnx8_post_route.spef`) and unmodified `mnx8_sky130.sdc` (`50.0 ns` / `20 MHz`). Not final multi-corner ASIC signoff.

## 1. Timing vs. Electrical Closure Summary

| Check | Status | Details |
|---|---|---|
| **Timing Closure (Setup & Hold)** | **`{'PASS' if timing_closed else 'FAIL'}`** | Setup WNS={pr.get('setup_worst_slack_ns')} ns (ep={pr.get('setup_violating_endpoints')}), Hold WNS={pr.get('hold_worst_slack_ns')} ns (ep={pr.get('hold_violating_endpoints')}) |
| **Electrical Closure (DRV)** | **`{'PASS' if electrical_closed else 'FAIL'}`** | max_slew={drv['max_slew_violations']}, max_cap={drv['max_cap_violations']}, max_fanout={drv['max_fanout_violations']} |
| **Overall Single-Corner Status** | **`{overall_status}`** | Multi-corner (`ss`/`ff`) signoff not performed |

## 2. Post-Route vs. Global-Route Timing Comparison

| Metric | Phase 6.23 Global-Route (`gr_metrics.json`) | Phase 6.26 Post-Route SPEF (`pr_sta_metrics.json`) |
|---|---:|---:|
| Setup Worst Slack (ns) | {gr.get('post_gr_setup_slack_ns', 'NA')} | **{pr.get('setup_worst_slack_ns', 'NA')}** |
| Hold Worst Slack (ns) | {gr.get('post_gr_hold_slack_ns', 'NA')} | **{pr.get('hold_worst_slack_ns', 'NA')}** |
| Setup TNS (ns) | {gr.get('post_gr_setup_tns_ns', 'NA')} | {pr.get('setup_tns_ns', 'NA')} |
| Hold TNS (ns) | {gr.get('post_gr_hold_tns_ns', 'NA')} | {pr.get('hold_tns_ns', 'NA')} |
| Setup Violating Endpoints | — | {pr.get('setup_violating_endpoints', 'NA')} |
| Hold Violating Endpoints | — | {pr.get('hold_violating_endpoints', 'NA')} |
| Internal Reg-to-Reg Setup Slack (ns) | — | {r2r_setup} |
| Internal Reg-to-Reg Hold Slack (ns) | — | {r2r_hold} |

## 3. Electrical DRV Violators (`pr_sta_drv.rpt`)

| Type | Pin | Limit | Actual | Slack |
|---|---|---:|---:|---:|
{drv_tbl}

## 4. Parasitic Annotation Coverage (`pr_sta_spef_annotation.rpt`)

- Unannotated `clkload*` dummy CTS load drivers: **{ann['unannotated_clkload_drivers']}** *(TritonCTS clock-tree balancing load cells with unconnected floating outputs; no physical wire/D_NET in SPEF)*
- Unannotated real signal/clock drivers: **{ann['unannotated_non_clkload_drivers']}**

```text
{ann['raw_text']}
```
"""
    with open(OUT_MD, "w", encoding="utf-8") as fh:
        fh.write(md)
    print(f"Wrote {OUT_MD} and {OUT_FULL_JSON}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
