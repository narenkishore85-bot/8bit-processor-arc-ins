#!/usr/bin/env python3
"""
Parse Phase 6.28 multi-corner signoff STA, DRV, area, power, routing, and
post-layout gate-level functional verification reports into:
  - asic/reports/signoff/signoff_audit.json
  - asic/reports/signoff/signoff_report.md
(stdlib only — zero GUI/pip dependencies).
"""

import json
import os
import re
import sys

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RPT_DIR = os.path.join(REPO_ROOT, "asic", "reports", "signoff")
CORNERS = ("tt", "ff", "ss")


def parse_timing_rpt(path):
    if not os.path.isfile(path):
        return {"slack_ns": None, "status": "MISSING", "startpoint": None, "endpoint": None}
    txt = open(path, "r", encoding="utf-8", errors="replace").read()
    sp = re.search(r"^Startpoint:\s*(.+)$", txt, re.M)
    ep = re.search(r"^Endpoint:\s*(.+)$", txt, re.M)
    sl = re.search(r"^\s*([+-]?[0-9.]+)\s+slack\s+\((MET|VIOLATED)\)", txt, re.M)
    return {
        "slack_ns": float(sl.group(1)) if sl else None,
        "status": sl.group(2) if sl else "UNKNOWN",
        "startpoint": sp.group(1).strip() if sp else None,
        "endpoint": ep.group(1).strip() if ep else None,
    }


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


def parse_power_rpt(path):
    if not os.path.isfile(path):
        return None
    txt = open(path, "r", encoding="utf-8", errors="replace").read()
    m = re.search(
        r"^Total\s+([0-9.eE+-]+)\s+([0-9.eE+-]+)\s+([0-9.eE+-]+)\s+([0-9.eE+-]+)",
        txt,
        re.M,
    )
    if not m:
        return None
    return {
        "internal_w": float(m.group(1)),
        "switching_w": float(m.group(2)),
        "leakage_w": float(m.group(3)),
        "total_w": float(m.group(4)),
    }


def parse_drt_drc(log_path, repair_triggered):
    if not repair_triggered:
        return 0
    if not os.path.isfile(log_path):
        return None
    txt = open(log_path, "r", encoding="utf-8", errors="replace").read()
    m = re.findall(r"Number of violations\s*=\s*(\d+)", txt)
    return int(m[-1]) if m else None


def parse_func_verify(path):
    if not os.path.isfile(path):
        return {"passed": False, "summary": "Missing functional verification log"}
    txt = open(path, "r", encoding="utf-8", errors="replace").read()
    passed = ("[PASS] SKY130" in txt and "matches RTL" in txt) or ("RESULT: PASS" in txt)
    return {"passed": passed, "summary": txt.strip().splitlines()[-1] if txt.strip() else "Empty log"}


def main():
    m_path = os.path.join(RPT_DIR, "signoff_metrics.json")
    if not os.path.isfile(m_path):
        print(f"[ERROR] Missing {m_path}", file=sys.stderr)
        return 1

    m = json.load(open(m_path, "r", encoding="utf-8"))
    pre_corners = {
        c: {
            "setup": parse_timing_rpt(os.path.join(RPT_DIR, f"signoff_pre_setup_{c}.rpt")),
            "hold": parse_timing_rpt(os.path.join(RPT_DIR, f"signoff_pre_hold_{c}.rpt")),
        }
        for c in CORNERS
    }
    post_corners = {
        c: {
            "setup": parse_timing_rpt(os.path.join(RPT_DIR, f"signoff_setup_{c}.rpt")),
            "hold": parse_timing_rpt(os.path.join(RPT_DIR, f"signoff_hold_{c}.rpt")),
        }
        for c in CORNERS
    }
    drv = parse_drv(os.path.join(RPT_DIR, "signoff_drv.rpt"))
    drc_cnt = parse_drt_drc(os.path.join(RPT_DIR, "openroad_signoff.log"), bool(m.get("repair_triggered")))
    power = {c: parse_power_rpt(os.path.join(RPT_DIR, f"signoff_power_{c}.rpt")) for c in CORNERS}
    func = parse_func_verify(os.path.join(RPT_DIR, "signoff_func_verify.log"))

    timing_closed = (
        all(
            post_corners[c]["setup"]["status"] == "MET"
            and post_corners[c]["hold"]["status"] == "MET"
            for c in CORNERS
        )
        and m["post_setup_violating_endpoints"] == 0
        and m["post_hold_violating_endpoints"] == 0
    )
    electrical_closed = drv["max_slew"] == 0 and drv["max_cap"] == 0 and drv["max_fanout"] == 0
    routing_clean = m["unplaced_instances"] == 0 and m["unrouted_nets"] == 0 and drc_cnt == 0
    functional_pass = func["passed"]

    audit = {
        **m,
        "pre_corners": pre_corners,
        "post_corners": post_corners,
        "drv": drv,
        "post_drt_drc_violations": drc_cnt,
        "power_vectorless_activity_0p1": power,
        "functional_verification": func,
        "categories": {
            "multi_corner_timing_closure": timing_closed,
            "electrical_drv_closure": electrical_closed,
            "router_drc_and_connectivity": routing_clean,
            "post_layout_functional_verification": functional_pass,
            "foundry_magic_klayout_drc_lvs": "NOT_RUN_OUT_OF_SCOPE",
        },
        "overall_phase_6_28_pass": bool(timing_closed and electrical_closed and routing_clean and functional_pass),
    }

    with open(os.path.join(RPT_DIR, "signoff_audit.json"), "w", encoding="utf-8") as fh:
        json.dump(audit, fh, indent=2)

    def fmt_p(p):
        if not p:
            return "Unavailable"
        return (
            f"Internal={p['internal_w']*1e3:.4f} mW, Switching={p['switching_w']*1e3:.4f} mW, "
            f"Leakage={p['leakage_w']*1e6:.4f} µW, Total={p['total_w']*1e3:.4f} mW"
        )

    md = f"""# MNX-8 SKY130 HD — ASIC Signoff Validation Report (Phase 6.28)

> **Important Scope Note:** This validation covers multi-corner OpenSTA (`tt_025C_1v80`, `ff_n40C_1v95`, `ss_n40C_1v40`) with single-corner OpenRCX (`rcx_patterns.rules`) parasitics, OpenROAD `detailed_route` DRC, vectorless power, final area, and post-layout Icarus Verilog functional simulation. **Foundry-qualified Magic/KLayout DRC, Netgen LVS, and GDSII stream-out were not executed; full foundry tapeout signoff is NOT claimed.**

## Validation Category Status

| Category | Status |
|---|---|
| Multi-Corner Timing Closure (TT / FF / SS @ 20 MHz) | **{"PASS" if timing_closed else "FAIL"}** |
| Electrical DRV Closure (`max_slew`, `max_cap`, `max_fanout`) | **{"PASS" if electrical_closed else "FAIL"}** |
| Router DRC & Net Connectivity (`DRT-0199`) | **{"PASS" if routing_clean else "FAIL"}** |
| Post-Layout Gate-Level Functional Verification (`mem/test_isa.mem`) | **{"PASS" if functional_pass else "FAIL"}** |
| Foundry Physical Verification (Magic/KLayout DRC, Netgen LVS, GDSII) | **NOT RUN (Not Tapeout-Ready)** |

## Multi-Corner Setup & Hold Timing (20 MHz / 50.0 ns)

| Corner (PVT) | Pre-Repair Setup (ns) | Pre-Repair Hold (ns) | Post-Repair Setup (ns) | Post-Repair Hold (ns) |
|---|---:|---:|---:|---:|
| `tt` (`25°C, 1.80 V`) | {pre_corners['tt']['setup']['slack_ns']} ({pre_corners['tt']['setup']['status']}) | {pre_corners['tt']['hold']['slack_ns']} ({pre_corners['tt']['hold']['status']}) | **{post_corners['tt']['setup']['slack_ns']}** ({post_corners['tt']['setup']['status']}) | **{post_corners['tt']['hold']['slack_ns']}** ({post_corners['tt']['hold']['status']}) |
| `ff` (`-40°C, 1.95 V`) | {pre_corners['ff']['setup']['slack_ns']} ({pre_corners['ff']['setup']['status']}) | {pre_corners['ff']['hold']['slack_ns']} ({pre_corners['ff']['hold']['status']}) | **{post_corners['ff']['setup']['slack_ns']}** ({post_corners['ff']['setup']['status']}) | **{post_corners['ff']['hold']['slack_ns']}** ({post_corners['ff']['hold']['status']}) |
| `ss` (`-40°C, 1.40 V`) | {pre_corners['ss']['setup']['slack_ns']} ({pre_corners['ss']['setup']['status']}) | {pre_corners['ss']['hold']['slack_ns']} ({pre_corners['ss']['hold']['status']}) | **{post_corners['ss']['setup']['slack_ns']}** ({post_corners['ss']['setup']['status']}) | **{post_corners['ss']['hold']['slack_ns']}** ({post_corners['ss']['hold']['status']}) |

- Conditional Physical Hold/Timing Repair Triggered: **`{bool(m.get('repair_triggered'))}`**
- Unavailable Corners / Models: `ss_100C_1v60`, `ff_100C_1v95`, `sf`, `fs`, and min/max multi-corner RC extraction tables (single `rcx_patterns.rules` corner used across all 3 PVT Liberty corners).

## Electrical DRV, Area, Routing & Power

- `max_slew` / `max_cap` / `max_fanout` violations: **{drv['max_slew']} / {drv['max_cap']} / {drv['max_fanout']}**
- Standard cells: **{m['total_instances']}** (Seq: {m['sequential_cells']}, Comb: {m['combinational_cells']}, ClkBuf: {m['clock_buffer_cells']}, Buf/Inv/Dly: {m['buffer_inv_delay_cells']})
- Standard-cell area: **{m['std_cell_area_um2']:.4f} µm²** | Core area: **{m['core_area_um2']:.4f} µm²** ({m['utilization_pct']:.2f}% util) | Die area: **{m['die_area_um2']:.4f} µm²**
- Routed / Unrouted nets: **{m['routed_nets']} / {m['unrouted_nets']}** | Router DRC (`DRT-0199`): **{drc_cnt}**
- Vectorless Power (`20 MHz`, `set_power_activity -input -activity 0.1`, ideal/vectorless assumptions):
  - `tt`: {fmt_p(power['tt'])}
  - `ff`: {fmt_p(power['ff'])}
  - `ss`: {fmt_p(power['ss'])}
- Post-Layout Functional Verification: **{func['summary']}**
"""
    with open(os.path.join(RPT_DIR, "signoff_report.md"), "w", encoding="utf-8") as fh:
        fh.write(md)

    print(f"Phase 6.28 Audit: overall_pass={audit['overall_phase_6_28_pass']}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
