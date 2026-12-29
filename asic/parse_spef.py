#!/usr/bin/env python3
"""
Validate and summarize IEEE 1481 SPEF output from OpenRCX (Phase 6.25).
Generates:
  - asic/reports/parasitic_extraction/rcx_spef_stats.json
  - asic/reports/parasitic_extraction/rcx_report.md
(stdlib only — zero GUI/pip dependencies).
"""

import argparse
import json
import os
import re
import sys

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEFAULT_SPEF = os.path.join(REPO_ROOT, "asic", "output", "parasitic_extraction", "mnx8_post_route.spef")
DEFAULT_METRICS = os.path.join(REPO_ROOT, "asic", "reports", "parasitic_extraction", "rcx_metrics.json")
DEFAULT_OUT_JSON = os.path.join(REPO_ROOT, "asic", "reports", "parasitic_extraction", "rcx_spef_stats.json")
DEFAULT_OUT_MD = os.path.join(REPO_ROOT, "asic", "reports", "parasitic_extraction", "rcx_report.md")


def parse_spef_text(txt):
    """Parse SPEF headers, *D_NET count, total capacitance, and total resistance."""
    info = {
        "valid_header": False,
        "design": None,
        "t_unit": None,
        "c_unit": None,
        "r_unit": None,
        "d_net_count": 0,
        "res_element_count": 0,
        "cap_element_count": 0,
        "total_net_cap": 0.0,
        "total_res": 0.0,
        "max_net_cap": 0.0,
        "min_net_cap": None,
    }

    has_spef = False
    has_namemap = False
    section = None

    dnet_re = re.compile(r"^\*D_NET\s+\S+\s+([0-9.eE+-]+)")
    res_re = re.compile(r"^\d+\s+\S+\s+\S+\s+([0-9.eE+-]+)")
    cap_re = re.compile(r"^\d+\s+\S+(?:\s+\S+)?\s+([0-9.eE+-]+)")

    for raw in txt.splitlines():
        s = raw.strip()
        if not s or s.startswith("//"):
            continue
        if s.startswith("*SPEF "):
            has_spef = True
        elif s.startswith("*DESIGN "):
            info["design"] = s.split(None, 1)[1].strip('"')
        elif s.startswith("*T_UNIT "):
            info["t_unit"] = s.split(None, 1)[1]
        elif s.startswith("*C_UNIT "):
            info["c_unit"] = s.split(None, 1)[1]
        elif s.startswith("*R_UNIT "):
            info["r_unit"] = s.split(None, 1)[1]
        elif s == "*NAME_MAP":
            has_namemap = True
        elif s.startswith("*D_NET "):
            md = dnet_re.match(s)
            if md:
                cval = float(md.group(1))
                info["d_net_count"] += 1
                info["total_net_cap"] += cval
                if cval > info["max_net_cap"]:
                    info["max_net_cap"] = cval
                if info["min_net_cap"] is None or cval < info["min_net_cap"]:
                    info["min_net_cap"] = cval
            section = "D_NET"
        elif s == "*RES":
            section = "RES"
        elif s == "*CAP":
            section = "CAP"
        elif s == "*CONN":
            section = "CONN"
        elif s == "*END":
            section = None
        elif section == "RES":
            mr = res_re.match(s)
            if mr:
                info["res_element_count"] += 1
                info["total_res"] += float(mr.group(1))
        elif section == "CAP":
            mc = cap_re.match(s)
            if mc:
                info["cap_element_count"] += 1

    info["valid_header"] = bool(has_spef and has_namemap and info["design"] and info["d_net_count"] > 0)
    return info


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--spef", default=DEFAULT_SPEF)
    parser.add_argument("--metrics", default=DEFAULT_METRICS)
    parser.add_argument("--out-json", default=DEFAULT_OUT_JSON)
    parser.add_argument("--out-md", default=DEFAULT_OUT_MD)
    args = parser.parse_args()

    if not os.path.isfile(args.spef) or os.path.getsize(args.spef) == 0:
        print(f"[ERROR] Missing or empty SPEF: {args.spef}", file=sys.stderr)
        return 1

    txt = open(args.spef, "r", encoding="utf-8", errors="replace").read()
    stats = parse_spef_text(txt)
    metrics = json.load(open(args.metrics, "r", encoding="utf-8")) if os.path.isfile(args.metrics) else {}

    tot_nets = metrics.get("total_nets", 0)
    cov_pct = (100.0 * stats["d_net_count"] / tot_nets) if tot_nets > 0 else 0.0
    stats["total_design_nets"] = tot_nets
    stats["net_coverage_pct"] = round(cov_pct, 2)
    stats["spef_bytes"] = os.path.getsize(args.spef)

    os.makedirs(os.path.dirname(args.out_json), exist_ok=True)
    with open(args.out_json, "w", encoding="utf-8") as fh:
        json.dump(stats, fh, indent=2)

    avg_cap = (stats["total_net_cap"] / stats["d_net_count"]) if stats["d_net_count"] > 0 else 0.0
    md = f"""# MNX-8 SKY130 HD — OpenRCX Parasitic Extraction Report (Phase 6.25)

> **Scope:** OpenRCX parasitic extraction (`rcx_patterns.rules`, corner `X`) on the Phase 6.24 detailed-routed database (`mnx8_detailed_route.odb`). Post-route STA signoff is not performed in this phase.

| Metric | Value |
|---|---|
| SPEF Structure Valid | **`{stats['valid_header']}`** (`{stats['design']}`) |
| SPEF Units | Time: `{stats['t_unit']}`, Cap: `{stats['c_unit']}`, Res: `{stats['r_unit']}` |
| SPEF File Size | {stats['spef_bytes']:,} bytes |
| Extracted `*D_NET` Count | **{stats['d_net_count']}** / {tot_nets} ({cov_pct:.2f}% coverage) |
| Total Extracted Net Capacitance | {stats['total_net_cap']:.4f} ({stats['c_unit']}) |
| Avg / Max Net Capacitance | {avg_cap:.4f} / {stats['max_net_cap']:.4f} ({stats['c_unit']}) |
| Total Extracted Wire Resistance | {stats['total_res']:.4f} ({stats['r_unit']}) |
| Extracted `*RES` / `*CAP` Elements | {stats['res_element_count']:,} / {stats['cap_element_count']:,} |
"""
    with open(args.out_md, "w", encoding="utf-8") as fh:
        fh.write(md)

    print(f"SPEF Stats: valid={stats['valid_header']}, nets={stats['d_net_count']}/{tot_nets} ({cov_pct:.2f}%), bytes={stats['spef_bytes']}")
    return 0 if stats["valid_header"] else 1


if __name__ == "__main__":
    sys.exit(main())
