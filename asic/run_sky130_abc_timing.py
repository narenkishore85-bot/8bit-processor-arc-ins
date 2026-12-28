#!/usr/bin/env python3
"""Windows-native SKY130 Liberty timing estimation using Yosys + ABC stime."""

import glob
import os
import re
import shutil
import subprocess
import sys

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
STA_DIR = os.path.join(REPO_ROOT, "asic", "reports", "sta")
YS_REL = os.path.join("asic", "abc_timing.ys")
LOG_PATH = os.path.join(STA_DIR, "abc_timing.log")
SUMMARY_PATH = os.path.join(STA_DIR, "abc_timing_summary.txt")


def find_yosys():
    yosys_bin = shutil.which("yosys")
    if yosys_bin:
        return yosys_bin
    dl_pattern = os.path.join(
        os.path.expanduser("~"), "Downloads", "oss-cad-suite*", "oss-cad-suite", "bin", "yosys.exe"
    )
    matches = sorted(glob.glob(dl_pattern))
    if matches:
        yosys_bin = matches[-1]
        bin_dir = os.path.dirname(yosys_bin)
        lib_dir = os.path.join(os.path.dirname(bin_dir), "lib")
        extra = [bin_dir] + ([lib_dir] if os.path.isdir(lib_dir) else [])
        os.environ["PATH"] = os.pathsep.join(extra) + os.pathsep + os.environ.get("PATH", "")
        return yosys_bin
    return None


def main():
    os.makedirs(STA_DIR, exist_ok=True)
    yosys_bin = find_yosys()
    if not yosys_bin:
        print("[ERROR] Yosys not found on PATH or Downloads/oss-cad-suite.", file=sys.stderr)
        return 1

    res = subprocess.run([yosys_bin, "-s", YS_REL, "-l", LOG_PATH], cwd=REPO_ROOT, capture_output=True, text=True)
    if res.returncode != 0:
        print(f"[FAIL] Yosys + ABC timing run failed (exit {res.returncode})", file=sys.stderr)
        if res.stderr.strip():
            print(res.stderr.strip(), file=sys.stderr)
        return 1

    log_txt = open(LOG_PATH, "r", encoding="utf-8", errors="ignore").read()
    lines = [ln.strip() for ln in log_txt.splitlines() if ln.strip().startswith("ABC:")]

    summary_lines = [
        "MNX-8 Windows-Native SKY130 Liberty Timing Estimation (ABC stime -p)",
        "======================================================================",
    ]
    for ln in lines:
        if any(k in ln for k in ("WireLoad =", "Path ", "Start-point =", "End-point =")):
            summary_lines.append(ln)

    summary_text = "\n".join(summary_lines) + "\n"
    with open(SUMMARY_PATH, "w", encoding="utf-8") as fh:
        fh.write(summary_text)
    print(summary_text)
    return 0


if __name__ == "__main__":
    sys.exit(main())
