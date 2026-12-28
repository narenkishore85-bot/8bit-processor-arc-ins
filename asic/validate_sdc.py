#!/usr/bin/env python3
"""Validate SDC port names, coverage, and exception rules against mapped netlist."""

import os
import re
import sys

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
NETLIST_PATH = os.path.join(REPO_ROOT, "asic", "output", "exp_ff_tree", "mnx8_sky130_ff_tree.v")
SDC_PATH = os.path.join(REPO_ROOT, "asic", "constraints", "mnx8_sky130.sdc")


def parse_netlist_ports(path):
    txt = open(path, "r", encoding="utf-8").read()
    # Read header up to first cell instantiation
    header = txt[:3000]
    ports = {}
    for direction, width, name in re.findall(
        r"^\s*(input|output)\s+(?:\[(\d+:\d+)\]\s+)?(\w+)\s*;", header, re.M
    ):
        ports[name] = (direction, width or "0:0")
    return ports


def main():
    for p in (NETLIST_PATH, SDC_PATH):
        if not os.path.isfile(p):
            print(f"[ERROR] Missing file: {p}", file=sys.stderr)
            return 1

    ports = parse_netlist_ports(NETLIST_PATH)
    sdc_txt = open(SDC_PATH, "r", encoding="utf-8").read()

    # Check for forbidden blind timing exceptions
    for bad in ("set_false_path", "set_multicycle_path"):
        for raw in sdc_txt.splitlines():
            s = raw.strip()
            if s and not s.startswith("#") and bad in s:
                print(f"[FAIL] Forbidden blind exception found in SDC: {s}", file=sys.stderr)
                return 1

    # Extract all port tokens referenced inside [get_ports ...]
    referenced = set()
    for grp in re.findall(r"\[get_ports\s+(?:\{([^}]+)\}|([^\]]+))\]", sdc_txt):
        raw_tokens = (grp[0] or grp[1]).split()
        for tok in raw_tokens:
            base = tok.split("[")[0]
            referenced.add((base, "[*]" in tok))

    errors = 0
    for base, is_bus in sorted(referenced):
        if base not in ports:
            print(f"[FAIL] SDC references unknown port: {base}")
            errors += 1
        else:
            direction, width = ports[base]
            if is_bus and width == "0:0":
                print(f"[FAIL] SDC uses bus wildcard on scalar port: {base}")
                errors += 1
            if not is_bus and width != "0:0":
                print(f"[FAIL] SDC omits bus wildcard on vector port: {base}[{width}]")
                errors += 1

    ref_names = {b for b, _ in referenced}
    for pname in sorted(ports):
        if pname not in ref_names:
            print(f"[FAIL] Netlist port unconstrained in SDC: {pname}")
            errors += 1

    print("========================================")
    print("MNX-8 SDC Port & Constraint Validation")
    print("========================================")
    print(f"Netlist : {os.path.relpath(NETLIST_PATH, REPO_ROOT)}")
    print(f"SDC     : {os.path.relpath(SDC_PATH, REPO_ROOT)}")
    print(f"Ports   : {len(ports)} netlist ports verified ({', '.join(sorted(ports))})")
    print(f"Errors  : {errors}")

    if errors:
        print("RESULT: FAIL")
        return 1
    print("RESULT: PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
