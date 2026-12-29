#!/usr/bin/env python3
"""Parse Phase 6.26 Post-Route STA reports and compare with Phase 6.23 Global-Route timing."""

import json
import os
import re
import sys

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
STA_DIR = os.path.join(REPO_ROOT, "asic", "reports", "post_route_sta")
GR_METRICS = os.path.join(REPO_ROOT, "asic", "reports", "global_route", "gr_metrics.json")
OUT_MD = os.path.join(STA_DIR, "pr_sta_report.md")


def extract_first_slack(path):
    if not os.path.isfile(path):
        return "NA"
    txt = open(path, "r", encoding="utf-8", errors="replace").read()
    m = re.search(r"^\s*([+-]?[0-9.]+)\s+slack\s+\(", txt, re.M)
    return m.group(1) if m else "NA"


def main():
    m_path = os.path.join(STA_DIR, "pr_sta_metrics.json")
    if not os.path.isfile(m_path):
        print(f"[ERROR] Missing {m_path}", file=sys.stderr)
        return 1

    pr = json.load(open(m_path, "r", encoding="utf-8"))
    gr = json.load(open(GR_METRICS, "r", encoding="utf-8")) if os.path.isfile(GR_METRICS) else {}

    ann_path = os.path.join(STA_DIR, "pr_sta_spef_annotation.rpt")
    ann_txt = open(ann_path, "r", encoding="utf-8", errors="replace").read().strip() if os.path.isfile(ann_path) else "Missing"

    r2r_setup = extract_first_slack(os.path.join(STA_DIR, "pr_sta_reg2reg_setup.rpt"))
    r2r_hold = extract_first_slack(os.path.join(STA_DIR, "pr_sta_reg2reg_hold.rpt"))

    md = f"""# MNX-8 SKY130 HD — Post-Route STA Report (Phase 6.26)

> **Scope:** Single-corner (`tt_025C_1v80`, `1.8 V`, `25 °C`) post-route STA using real Phase 6.25 OpenRCX SPEF (`mnx8_post_route.spef`) and unmodified `mnx8_sky130.sdc` (`50.0 ns` / `20 MHz`). Not final multi-corner ASIC signoff.

## Post-Route vs. Global-Route Timing Comparison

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
| Timing Closure (20 MHz / 50 ns) | **`{'PASS' if gr.get('timing_closed') else 'FAIL'}`** | **`{'PASS' if pr.get('timing_closed') else 'FAIL'}`** |

## Parasitic Annotation Coverage (`report_parasitic_annotation`)

```text
{ann_txt}
```
"""
    with open(OUT_MD, "w", encoding="utf-8") as fh:
        fh.write(md)
    print(f"Wrote {OUT_MD}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
