#!/usr/bin/env python3
"""OpenSTA pre-layout Static Timing Analysis runner for MNX-8 (SKY130 HD)."""

import os
import shutil
import subprocess
import sys

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
STA_DIR = os.path.join(REPO_ROOT, "asic", "reports", "sta")
LIB_PATH = os.path.join(REPO_ROOT, "asic", "pdk", "sky130_fd_sc_hd__tt_025C_1v80.lib")
NETLIST_PATH = os.path.join(REPO_ROOT, "asic", "output", "mnx8_sky130_mapped.v")
TCL_REL = os.path.join("asic", "sta_sky130.tcl")


def find_sta():
    for name in ("sta", "opensta"):
        p = shutil.which(name)
        if p:
            return p
    return None


def main():
    os.makedirs(STA_DIR, exist_ok=True)

    sta_bin = find_sta()
    if not sta_bin:
        print("[ERROR] OpenSTA ('sta' / 'opensta') not found on PATH.", file=sys.stderr)
        print("Install via one of:", file=sys.stderr)
        print("  1. WSL Ubuntu: wsl --install -d Ubuntu; then build ParallaxSW/OpenSTA or install via conda/openroad", file=sys.stderr)
        print("  2. Docker (Windows): docker run --rm -v ${PWD}:/work -w /work efabless/openlane:latest sta -exit asic/sta_sky130.tcl", file=sys.stderr)
        return 1

    for req in (LIB_PATH, NETLIST_PATH):
        if not os.path.isfile(req):
            print(f"[ERROR] Missing required input: {req}", file=sys.stderr)
            return 1

    res = subprocess.run([sta_bin, "-exit", TCL_REL], cwd=REPO_ROOT, capture_output=True, text=True)
    if res.returncode != 0:
        print(f"[FAIL] OpenSTA exited with code {res.returncode}", file=sys.stderr)
        if res.stderr.strip():
            print(res.stderr.strip(), file=sys.stderr)
        return 1

    print("[PASS] OpenSTA reports written to asic/reports/sta/")
    wns_file = os.path.join(STA_DIR, "wns_tns.rpt")
    if os.path.isfile(wns_file):
        print(open(wns_file, "r", encoding="utf-8").read().strip())
    return 0


if __name__ == "__main__":
    sys.exit(main())
