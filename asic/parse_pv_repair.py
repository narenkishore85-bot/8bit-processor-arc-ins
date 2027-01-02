#!/usr/bin/env python3
"""
Parse Phase 6.30.1 repaired DRC, LVS, multi-corner STA, DRV, and functional
verification outputs into:
  - asic/reports/pv_repair/pv_repair_audit.json
  - asic/reports/pv_repair/pv_repair_report.md
"""

import json
import os
import re
import sys
import xml.etree.ElementTree as ET

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RPT_DIR = os.path.join(REPO_ROOT, "asic", "reports", "pv_repair")
CORNERS = ("tt", "ff", "ss")


def parse_timing_rpt(path):
    if not os.path.isfile(path):
        return {"slack_ns": None, "status": "MISSING"}
    txt = open(path, "r", encoding="utf-8", errors="replace").read()
    sl = re.search(r"^\s*([+-]?[0-9.]+)\s+slack\s+\((MET|VIOLATED)\)", txt, re.M)
    return {
        "slack_ns": float(sl.group(1)) if sl else None,
        "status": sl.group(2) if sl else "UNKNOWN",
    }


def parse_drv(path):
    res = {"max_slew": 0, "max_cap": 0, "max_fanout": 0}
    if not os.path.isfile(path):
        return res
    section = None
    row_re = re.compile(r"^\s*(\S+)\s+([0-9.eE+-]+)\s+([0-9.eE+-]+)\s+([+-]?[0-9.eE+-]+)\s+\(VIOLATED\)")
    for raw in open(path, "r", encoding="utf-8", errors="replace"):
        s = raw.strip()
        if s.startswith("max slew"):
            section = "max_slew"
        elif s.startswith("max capacitance"):
            section = "max_cap"
        elif s.startswith("max fanout"):
            section = "max_fanout"
        elif section and row_re.match(raw):
            res[section] += 1
    return res


def parse_lyrdb(path):
    if not os.path.isfile(path) or os.path.getsize(path) == 0:
        return {"ran": False, "total_violations": None, "categories": {}}
    root = ET.parse(path).getroot()
    descs = {
        c.find("name").text.strip(): (c.find("description").text.strip() if c.find("description") is not None and c.find("description").text else "")
        for c in root.findall("./categories/category")
        if c.find("name") is not None and c.find("name").text
    }
    counts = {}
    total = 0
    for item in root.findall("./items/item"):
        cname = item.find("category").text.strip().strip("'")
        counts[cname] = counts.get(cname, 0) + 1
        total += 1
    cats = {k: {"count": v, "description": descs.get(k, "")} for k, v in sorted(counts.items(), key=lambda kv: (-kv[1], kv[0]))}
    return {"ran": True, "total_violations": total, "category_count": len(cats), "categories": cats}


def parse_netgen_lvs(rpt_path):
    if not os.path.isfile(rpt_path) or os.path.getsize(rpt_path) == 0:
        return {"ran": False, "match": False, "status": "NOT_RUN"}
    txt = open(rpt_path, "r", encoding="utf-8", errors="replace").read()
    matched = ("Circuits match uniquely." in txt) or ("Circuits match correctly." in txt)
    failed = ("Circuits do not match" in txt) or ("Netlists do not match" in txt)
    summary = [
        l.strip() for l in txt.splitlines()
        if any(k in l for k in ("Circuits match", "Circuits do not match", "Netlists do not match", "Final result:", "Number of devices:", "Number of nets:"))
    ]
    return {"ran": True, "match": bool(matched and not failed), "status": "MATCH" if (matched and not failed) else "MISMATCH", "summary_tail": summary[-12:]}


def parse_func(path):
    if not os.path.isfile(path):
        return {"passed": False, "summary": "Missing"}
    txt = open(path, "r", encoding="utf-8", errors="replace").read()
    passed = ("[PASS] SKY130" in txt and "matches RTL" in txt) or ("RESULT: PASS" in txt)
    return {"passed": passed, "summary": txt.strip().splitlines()[-1] if txt.strip() else "Empty"}


def main():
    m = json.load(open(os.path.join(RPT_DIR, "pv_repair_metrics.json"), "r", encoding="utf-8"))
    corners = {
        c: {
            "setup": parse_timing_rpt(os.path.join(RPT_DIR, f"pv_setup_{c}.rpt")),
            "hold": parse_timing_rpt(os.path.join(RPT_DIR, f"pv_hold_{c}.rpt")),
        }
        for c in CORNERS
    }
    drv = parse_drv(os.path.join(RPT_DIR, "pv_drv.rpt"))
    drc = parse_lyrdb(os.path.join(RPT_DIR, "klayout_drc.lyrdb"))
    lvs = parse_netgen_lvs(os.path.join(RPT_DIR, "netgen_lvs.rpt"))
    func = parse_func(os.path.join(RPT_DIR, "pv_func_verify.log"))

    timing_ok = all(corners[c]["setup"]["status"] == "MET" and corners[c]["hold"]["status"] == "MET" for c in CORNERS)
    drv_ok = drv["max_slew"] == 0 and drv["max_cap"] == 0 and drv["max_fanout"] == 0
    drc_ok = bool(drc.get("ran") and drc.get("total_violations") == 0)
    lvs_ok = bool(lvs.get("ran") and lvs.get("match"))
    func_ok = bool(func.get("passed"))

    audit = {
        **m,
        "corners": corners,
        "drv": drv,
        "drc": drc,
        "lvs": lvs,
        "functional": func,
        "gates": {
            "timing_closed": timing_ok,
            "electrical_closed": drv_ok,
            "drc_clean": drc_ok,
            "lvs_clean": lvs_ok,
            "functional_pass": func_ok,
        },
        "overall_pass": bool(timing_ok and drv_ok and drc_ok and lvs_ok and func_ok),
    }
    with open(os.path.join(RPT_DIR, "pv_repair_audit.json"), "w", encoding="utf-8") as fh:
        json.dump(audit, fh, indent=2)

    cat_rows = "\n".join(f"| `{k}` | {v['count']} | {v['description']} |" for k, v in list(drc.get("categories", {}).items())[:30]) or "| *(None)* | 0 | Clean |"
    md = f"""# MNX-8 SKY130 HD — Physical Verification Repair Report (Phase 6.30.1)

## Summary Gates

| Check | Status | Details |
|---|---|---|
| KLayout SKY130 DRC (`sky130A_mr.drc`) | **{"PASS" if drc_ok else "FAIL"}** | Total violations: `{drc.get('total_violations')}` |
| Magic + Netgen LVS | **{"PASS" if lvs_ok else "FAIL"}** | Status: `{lvs.get('status')}` |
| Multi-Corner Timing (TT/FF/SS @ 20 MHz) | **{"PASS" if timing_ok else "FAIL"}** | TT={corners['tt']['setup']['slack_ns']}/{corners['tt']['hold']['slack_ns']} ns, FF={corners['ff']['setup']['slack_ns']}/{corners['ff']['hold']['slack_ns']} ns, SS={corners['ss']['setup']['slack_ns']}/{corners['ss']['hold']['slack_ns']} ns |
| Electrical DRV (`slew/cap/fanout`) | **{"PASS" if drv_ok else "FAIL"}** | `{drv['max_slew']}/{drv['max_cap']}/{drv['max_fanout']}` |
| Post-Layout Functional Verification | **{"PASS" if func_ok else "FAIL"}** | `{func['summary']}` |

- Tapcells inserted: **{m['tap_cells']}** | Filler cells inserted: **{m['filler_cells']}** | Total instances: **{m['total_instances']}**
- Routed / Unrouted nets: **{m['routed_nets']} / {m['unrouted_nets']}**

## KLayout DRC Categories

| Rule | Count | Description |
|---|---:|---|
{cat_rows}

## Netgen LVS Tail

```text
{chr(10).join(lvs.get('summary_tail', []))}
```
"""
    with open(os.path.join(RPT_DIR, "pv_repair_report.md"), "w", encoding="utf-8") as fh:
        fh.write(md)
    print(f"Phase 6.30.1 Audit: overall_pass={audit['overall_pass']}, drc={drc.get('total_violations')}, lvs={lvs.get('status')}")


if __name__ == "__main__":
    main()
