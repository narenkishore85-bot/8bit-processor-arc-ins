#!/usr/bin/env python3
"""Reproducible Yosys + ABC generic synthesis runner for MNX-8."""

import json
import os
import shutil
import subprocess
import sys

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SYNTH_DIR = os.path.join(REPO_ROOT, "synthesis")
OUT_DIR = os.path.join(SYNTH_DIR, "output")
REP_DIR = os.path.join(SYNTH_DIR, "reports")
YS_SCRIPT = os.path.join("synthesis", "synth_mnx8.ys")
LOG_PATH = os.path.join(OUT_DIR, "yosys_synth.log")
JSON_PATH = os.path.join(OUT_DIR, "synth_stats.json")
SUMMARY_PATH = os.path.join(REP_DIR, "synthesis_summary.txt")


def check_tools():
    yosys_bin = shutil.which("yosys")
    abc_bin = shutil.which("yosys-abc") or shutil.which("abc")
    if not yosys_bin:
        print("[ERROR] Yosys executable not found on PATH.", file=sys.stderr)
        print("Install via OSS CAD Suite (Windows) or 'sudo apt install yosys' (WSL Ubuntu).", file=sys.stderr)
        return None, None
    ver = subprocess.run([yosys_bin, "-V"], capture_output=True, text=True)
    print(f"Found yosys : {yosys_bin} ({ver.stdout.strip()})")
    print(f"Found abc   : {abc_bin if abc_bin else 'bundled / checked by yosys'}")
    return yosys_bin, abc_bin


def is_sequential_cell(cell_type):
    return any(tok in cell_type for tok in ("DFF", "SDFF", "DFFE", "DLATCH", "SR"))


def main():
    os.makedirs(OUT_DIR, exist_ok=True)
    os.makedirs(REP_DIR, exist_ok=True)

    yosys_bin, _ = check_tools()
    if not yosys_bin:
        return 1

    cmd = [yosys_bin, "-s", YS_SCRIPT, "-l", LOG_PATH]
    res = subprocess.run(cmd, cwd=REPO_ROOT, capture_output=True, text=True)
    if res.returncode != 0:
        print(f"[FAIL] Yosys synthesis failed (exit {res.returncode})", file=sys.stderr)
        if res.stdout.strip():
            print(res.stdout.strip(), file=sys.stderr)
        if res.stderr.strip():
            print(res.stderr.strip(), file=sys.stderr)
        return 1

    if not os.path.isfile(JSON_PATH):
        print(f"[FAIL] Expected stats JSON not found: {JSON_PATH}", file=sys.stderr)
        return 1

    with open(JSON_PATH, "r", encoding="utf-8") as fh:
        stats = json.load(fh)

    modules = stats.get("modules", {})
    top_mod = modules.get("\\processor_top") or modules.get("processor_top")
    if not top_mod:
        print("[FAIL] processor_top module not found in Yosys stats JSON.", file=sys.stderr)
        return 1

    num_cells = top_mod.get("num_cells", 0)
    cells_by_type = top_mod.get("num_cells_by_type", {})

    seq_cells = 0
    comb_cells = 0
    mux_cells = 0
    other_cells = 0

    for ctype, count in cells_by_type.items():
        if ctype.startswith("$_"):
            if is_sequential_cell(ctype):
                seq_cells += count
            else:
                comb_cells += count
                if "MUX" in ctype:
                    mux_cells += count
        else:
            other_cells += count

    lines = [
        "MNX-8 Generic Synthesis Summary (Yosys + ABC)",
        "=============================================",
        f"Top Module          : processor_top (flattened)",
        f"Total Cells         : {num_cells}",
        f"Combinational Cells : {comb_cells} (incl. {mux_cells} MUX)",
        f"Sequential (FF)     : {seq_cells}",
        f"Non-Generic Cells   : {other_cells}",
        "Cell Breakdown:",
    ]
    for ctype, count in sorted(cells_by_type.items()):
        lines.append(f"  {ctype:<24} : {count}")

    summary_text = "\n".join(lines) + "\n"
    with open(SUMMARY_PATH, "w", encoding="utf-8") as fh:
        fh.write(summary_text)
    print(summary_text)

    # Guard against false PASS (empty, unflattened, or collapsed-ROM netlist)
    if num_cells == 0 or seq_cells == 0 or comb_cells == 0 or other_cells > 0:
        print(
            "[FAIL] Synthesized netlist is incomplete or unflattened "
            f"(total={num_cells}, comb={comb_cells}, seq={seq_cells}, non_generic={other_cells}).",
            file=sys.stderr,
        )
        return 1

    netlist_path = os.path.join(OUT_DIR, "mnx8_synth.v")
    if os.path.isfile(netlist_path):
        with open(netlist_path, "r", encoding="utf-8") as fh:
            netlist_src = fh.read()
        if "assign dbg_instruction = 16'h0000;" in netlist_src:
            print(
                "[FAIL] Synthesized netlist has collapsed instruction ROM "
                "(assign dbg_instruction = 16'h0000;).",
                file=sys.stderr,
            )
            return 1

    print("[PASS] Synthesis complete with verified generic gate and sequential cell counts.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
