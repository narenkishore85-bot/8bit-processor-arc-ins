#!/usr/bin/env python3
"""Audit FF output pin capacitance against SKY130 Liberty max_capacitance."""

import argparse
import os
import re
import sys
from collections import defaultdict

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEFAULT_LIB = os.path.join(REPO_ROOT, "asic", "pdk", "sky130_fd_sc_hd__tt_025C_1v80.lib")
DEFAULT_NETLIST = os.path.join(REPO_ROOT, "asic", "output", "exp_ff_buffered", "mnx8_sky130_ff_buffered.v")


def parse_liberty_caps(lib_path):
    """Return (max_cap_pF[cell][pin], pin_cap_pF[cell][pin]) from Liberty."""
    max_cap = defaultdict(dict)
    pin_cap = defaultdict(dict)

    cur_cell = None
    cur_pin = None
    brace_depth = 0
    cell_depth = None
    pin_depth = None

    cell_re = re.compile(r'^\s*cell\s*\(\s*"?([^"\s\)]+)"?\s*\)\s*\{')
    pin_re = re.compile(r'^\s*pin\s*\(\s*"?([^"\s\)]+)"?\s*\)\s*\{')
    cap_re = re.compile(r'^\s*capacitance\s*:\s*([0-9.eE+-]+)\s*;')
    mcap_re = re.compile(r'^\s*max_capacitance\s*:\s*([0-9.eE+-]+)\s*;')

    with open(lib_path, "r", encoding="utf-8", errors="ignore") as fh:
        for line in fh:
            if cur_cell is None:
                m = cell_re.match(line)
                if m:
                    cur_cell = m.group(1)
                    cell_depth = brace_depth + line.count("{") - line.count("}")
                    brace_depth = cell_depth
                    continue
            else:
                if cur_pin is None:
                    mp = pin_re.match(line)
                    if mp:
                        cur_pin = mp.group(1)
                        pin_depth = brace_depth + line.count("{") - line.count("}")
                        brace_depth = pin_depth
                        continue
                else:
                    mc = cap_re.match(line)
                    if mc:
                        pin_cap[cur_cell][cur_pin] = float(mc.group(1))
                    mmc = mcap_re.match(line)
                    if mmc:
                        max_cap[cur_cell][cur_pin] = float(mmc.group(1))

            brace_depth += line.count("{") - line.count("}")
            if cur_pin is not None and brace_depth < pin_depth:
                cur_pin = None
                pin_depth = None
            if cur_cell is not None and brace_depth < cell_depth:
                cur_cell = None
                cell_depth = None

    return max_cap, pin_cap


def audit_netlist(netlist_path, max_cap, pin_cap):
    txt = open(netlist_path, "r", encoding="utf-8").read()
    inst_re = re.compile(r"(sky130_fd_sc_hd__\w+)\s+(\S+)\s*\((.*?)\);", re.S)
    pin_re = re.compile(r"\.(\w+)\(([^)]+)\)")

    drivers = {}
    sinks = defaultdict(list)

    for ctype, inst, body in inst_re.findall(txt):
        pins = dict(pin_re.findall(body))
        for p, net in pins.items():
            net = net.strip()
            if p in ("Y", "X", "Q", "Q_N", "LO", "HI"):
                drivers[net] = (ctype, p, inst)
            elif p != "CLK":
                sinks[net].append((ctype, p))

    rows = []
    missing = set()
    for net, sks in sinks.items():
        if net not in drivers:
            continue
        drv_cell, drv_pin, drv_inst = drivers[net]
        drv_limit_pf = max_cap.get(drv_cell, {}).get(drv_pin)
        if drv_limit_pf is None:
            missing.add((drv_cell, drv_pin, "max_capacitance"))

        total_pf = 0.0
        for scell, spin in sks:
            c = pin_cap.get(scell, {}).get(spin)
            if c is None:
                missing.add((scell, spin, "capacitance"))
            else:
                total_pf += c

        ratio = (total_pf / drv_limit_pf) if drv_limit_pf else None
        rows.append((len(sks), total_pf * 1000.0, (drv_limit_pf * 1000.0) if drv_limit_pf else None, ratio, net, drv_cell, drv_pin))

    rows.sort(key=lambda r: (r[3] or 0.0, r[0]), reverse=True)
    return rows, sorted(missing)


def main(argv=None):
    parser = argparse.ArgumentParser(description="Audit FF & combinational driver capacitive loads")
    parser.add_argument("--netlist", default=DEFAULT_NETLIST)
    parser.add_argument("--lib", default=DEFAULT_LIB)
    parser.add_argument("--out", default=None)
    args = parser.parse_args(argv)

    max_cap, pin_cap = parse_liberty_caps(args.lib)
    rows, missing = audit_netlist(args.netlist, max_cap, pin_cap)

    violations = [r for r in rows if r[2] is not None and r[1] > r[2]]
    ff_violations = [r for r in violations if ("__df" in r[5] or "__edf" in r[5])]

    lines = [
        f"Electrical Load Audit: {os.path.relpath(args.netlist, REPO_ROOT)}",
        "=" * 76,
        f"Total driven internal nets audited : {len(rows)}",
        f"Missing Liberty pin/max_cap data   : {len(missing)}",
        f"Total max_capacitance violations   : {len(violations)} (FF drivers: {len(ff_violations)})",
        "-" * 76,
        "Top 12 Nets by Load Ratio (Cout_fF / Cmax_fF):",
    ]
    for fanout, cout_ff, cmax_ff, ratio, net, dcell, dpin in rows[:12]:
        cmax_str = f"{cmax_ff:7.2f} fF" if cmax_ff is not None else "   N/A   "
        rat_str = f"{ratio:6.2f}x" if ratio is not None else "  N/A "
        status = "VIOL" if (cmax_ff is not None and cout_ff > cmax_ff) else "OK  "
        lines.append(f"  [{status}] {rat_str} | fan={fanout:3d} | Cout={cout_ff:8.2f} fF | Cmax={cmax_str} | {dcell}.{dpin} -> {net}")

    if missing:
        lines.append("-" * 76)
        lines.append("Missing Liberty Entries:")
        for m in missing[:10]:
            lines.append(f"  {m}")

    report = "\n".join(lines) + "\n"
    if args.out:
        os.makedirs(os.path.dirname(args.out), exist_ok=True)
        with open(args.out, "w", encoding="utf-8") as fh:
            fh.write(report)
    print(report)
    return 0


if __name__ == "__main__":
    sys.exit(main())
