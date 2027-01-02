#!/usr/bin/env python3
"""
Parse Phase 6.30 SKY130 DRC (KLayout .lyrdb) and LVS (Netgen report/json) outputs into:
  - asic/reports/physical_verification/phys_verify_audit.json
  - asic/reports/physical_verification/phys_verify_report.md
(stdlib only — zero GUI/pip dependencies).
"""

import json
import os
import re
import sys
import xml.etree.ElementTree as ET

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RPT_DIR = os.path.join(REPO_ROOT, "asic", "reports", "physical_verification")


def parse_lyrdb(path):
    if not os.path.isfile(path) or os.path.getsize(path) == 0:
        return {"ran": False, "error": f"Missing or empty DRC database: {path}", "total_violations": None, "categories": {}}

    try:
        tree = ET.parse(path)
        root = tree.getroot()
    except ET.ParseError as exc:
        return {"ran": False, "error": f"Failed to parse XML {path}: {exc}", "total_violations": None, "categories": {}}

    descriptions = {}
    for cat in root.findall("./categories/category"):
        name_el = cat.find("name")
        desc_el = cat.find("description")
        if name_el is not None and name_el.text:
            descriptions[name_el.text.strip()] = desc_el.text.strip() if (desc_el is not None and desc_el.text) else ""

    counts = {}
    total = 0
    for item in root.findall("./items/item"):
        cat_el = item.find("category")
        cname = cat_el.text.strip().strip("'") if (cat_el is not None and cat_el.text) else "UNCATEGORIZED"
        counts[cname] = counts.get(cname, 0) + 1
        total += 1

    categories = {
        k: {"count": v, "description": descriptions.get(k, "")}
        for k, v in sorted(counts.items(), key=lambda kv: (-kv[1], kv[0]))
    }
    return {
        "ran": True,
        "total_violations": total,
        "category_count": len(categories),
        "categories": categories,
    }


def parse_netgen_lvs(rpt_path, json_path):
    if not os.path.isfile(rpt_path) or os.path.getsize(rpt_path) == 0:
        return {"ran": False, "match": False, "error": f"Missing or empty Netgen LVS report: {rpt_path}"}

    txt = open(rpt_path, "r", encoding="utf-8", errors="replace").read()
    matched = ("Circuits match uniquely." in txt) or ("Circuits match correctly." in txt)
    failed = ("Circuits do not match" in txt) or ("Netlists do not match" in txt)

    unmatched_nets = re.findall(r"Unmatched\s+net.*|Net:\s+\S+\s+not\s+found.*", txt)
    unmatched_devices = re.findall(r"Unmatched\s+(?:device|instance|element).*|Instance:\s+\S+\s+not\s+found.*", txt)
    pin_mismatches = re.findall(r"Pin\s+mismatch.*|Port\s+.*mismatch.*", txt)

    comp_summary = []
    for line in txt.splitlines():
        s = line.strip()
        if any(k in s for k in (
            "Circuits match", "Circuits do not match", "Netlists do not match",
            "Final result:", "Number of devices:", "Number of nets:",
            "Device classes", "Pin", "Property",
        )):
            comp_summary.append(s)

    lvs_json_data = None
    if os.path.isfile(json_path) and os.path.getsize(json_path) > 0:
        try:
            lvs_json_data = json.load(open(json_path, "r", encoding="utf-8"))
        except Exception:
            lvs_json_data = None

    return {
        "ran": True,
        "match": bool(matched and not failed),
        "status": "MATCH" if (matched and not failed) else "MISMATCH",
        "unmatched_nets_lines": unmatched_nets[:50],
        "unmatched_devices_lines": unmatched_devices[:50],
        "pin_mismatch_lines": pin_mismatches[:50],
        "summary_lines": comp_summary[:40],
        "has_json": lvs_json_data is not None,
    }


def main():
    os.makedirs(RPT_DIR, exist_ok=True)
    drc = parse_lyrdb(os.path.join(RPT_DIR, "klayout_drc.lyrdb"))
    lvs = parse_netgen_lvs(
        os.path.join(RPT_DIR, "netgen_lvs.rpt"),
        os.path.join(RPT_DIR, "netgen_lvs.json"),
    )

    tools_meta = {}
    meta_path = os.path.join(RPT_DIR, "tool_versions.json")
    if os.path.isfile(meta_path):
        tools_meta = json.load(open(meta_path, "r", encoding="utf-8"))

    drc_clean = bool(drc.get("ran") and drc.get("total_violations") == 0)
    lvs_clean = bool(lvs.get("ran") and lvs.get("match"))

    audit = {
        "tools": tools_meta,
        "drc": drc,
        "lvs": lvs,
        "drc_clean": drc_clean,
        "lvs_clean": lvs_clean,
        "overall_physical_verification_pass": bool(drc_clean and lvs_clean),
    }

    with open(os.path.join(RPT_DIR, "phys_verify_audit.json"), "w", encoding="utf-8") as fh:
        json.dump(audit, fh, indent=2)

    cat_rows = []
    for cname, info in list(drc.get("categories", {}).items())[:30]:
        cat_rows.append(f"| `{cname}` | {info['count']} | {info['description']} |")
    cat_table = "\n".join(cat_rows) if cat_rows else "| *(None)* | 0 | Clean |"

    lvs_summary_txt = "\n".join(lvs.get("summary_lines", [])) or lvs.get("error", "Unavailable")

    md = f"""# MNX-8 SKY130 HD — Physical Verification Report (Phase 6.30)

> **Distinction:**
> - **Router DRC (`DRT-0199`):** Checked during OpenROAD `detailed_route` (metal spacing/min-area/short rules on routed tracks).
> - **Open-Source PDK DRC (KLayout `sky130A`):** Checks full GDSII geometry against `open_pdks` SKY130 DRC rules.
> - **Open-Source LVS (Magic + Netgen):** Extracts transistor/subcircuit SPICE from GDSII and compares against the Phase 6.29 Verilog netlist.
> - **Foundry-Qualified Signoff:** Requires foundry-approved PDK decks, antenna/density/seal-ring/dummy-fill signoff, and tapeout checklist approval — **not claimed here**.

## Overall Physical Verification Status

| Check | Status | Details |
|---|---|---|
| Open-Source PDK DRC (KLayout `sky130A`) | **{"PASS" if drc_clean else "FAIL"}** | Total violations: `{drc.get('total_violations')}` across `{drc.get('category_count', 0)}` categories |
| Open-Source LVS (Magic + Netgen) | **{"PASS" if lvs_clean else "FAIL"}** | Status: `{lvs.get('status', 'NOT_RUN')}` |
| Overall Phase 6.30 Gate | **{"PASS" if audit['overall_physical_verification_pass'] else "FAIL"}** | — |

## Tool Versions & Rule Deck

```json
{json.dumps(tools_meta, indent=2)}
```

## KLayout SKY130 DRC Violations by Category (Top 30)

| Rule Category | Violations | Description |
|---|---:|---|
{cat_table}

## Netgen LVS Summary

```text
{lvs_summary_txt}
```
"""
    with open(os.path.join(RPT_DIR, "phys_verify_report.md"), "w", encoding="utf-8") as fh:
        fh.write(md)

    print(f"Phase 6.30 Physical Verification: drc_clean={drc_clean} (total={drc.get('total_violations')}), lvs_clean={lvs_clean}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
