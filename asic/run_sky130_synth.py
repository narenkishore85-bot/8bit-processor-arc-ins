#!/usr/bin/env python3
"""SKY130 HD standard-cell technology mapping runner for MNX-8 (Yosys + ABC)."""

import argparse
import glob
import json
import os
import re
import shutil
import subprocess
import sys

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ASIC_DIR = os.path.join(REPO_ROOT, "asic")
OUT_DIR = os.path.join(ASIC_DIR, "output")
REP_DIR = os.path.join(ASIC_DIR, "reports")
DEFAULT_LIB_NAME = "sky130_fd_sc_hd__tt_025C_1v80.lib"

RTL_CORE = [
    "source/alu.v",
    "source/control_unit.v",
    "source/data_memory.v",
    "source/decoder.v",
    "source/flags.v",
    "source/instruction_memory.v",
    "source/instruction_register.v",
    "source/pc.v",
    "source/register_file.v",
    "source/processor_core.v",
    "source/processor_top.v",
]


def find_sky130_liberty(cli_lib):
    if cli_lib:
        return cli_lib if os.path.isfile(cli_lib) else None

    candidates = []
    if os.environ.get("SKY130_LIB"):
        candidates.append(os.environ["SKY130_LIB"])
    if os.environ.get("PDK_ROOT"):
        pdk = os.environ["PDK_ROOT"]
        candidates.append(os.path.join(pdk, "sky130A", "libs.ref", "sky130_fd_sc_hd", "lib", DEFAULT_LIB_NAME))
        candidates.append(os.path.join(pdk, "sky130B", "libs.ref", "sky130_fd_sc_hd", "lib", DEFAULT_LIB_NAME))

    candidates.append(os.path.join(ASIC_DIR, "pdk", DEFAULT_LIB_NAME))
    volare_glob = os.path.join(
        os.path.expanduser("~"), ".volare", "volare", "sky130", "versions", "*",
        "sky130A", "libs.ref", "sky130_fd_sc_hd", "lib", DEFAULT_LIB_NAME,
    )
    candidates.extend(glob.glob(volare_glob))

    for c in candidates:
        if c and os.path.isfile(c):
            return c
    return None


def print_install_help():
    print("[ERROR] SKY130 HD Liberty file not found.", file=sys.stderr)
    print(f"Expected file: {DEFAULT_LIB_NAME}", file=sys.stderr)
    print("Provide it via one of:", file=sys.stderr)
    print("  1. --lib C:\\path\\to\\sky130_fd_sc_hd__tt_025C_1v80.lib", file=sys.stderr)
    print("  2. Set SKY130_LIB or PDK_ROOT environment variable", file=sys.stderr)
    print(f"  3. Place it at: {os.path.join(ASIC_DIR, 'pdk', DEFAULT_LIB_NAME)}", file=sys.stderr)
    print("  4. Install via Volare (pip install volare; volare enable sky130A)", file=sys.stderr)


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
        suite_dir = os.path.dirname(bin_dir)
        lib_dir = os.path.join(suite_dir, "lib")
        extra_paths = [bin_dir] + ([lib_dir] if os.path.isdir(lib_dir) else [])
        os.environ["PATH"] = os.pathsep.join(extra_paths) + os.pathsep + os.environ.get("PATH", "")
        return yosys_bin
    return None


def main(argv=None):
    parser = argparse.ArgumentParser(description="MNX-8 SKY130 HD Technology Mapping (Yosys + ABC)")
    parser.add_argument("--lib", default=None, help="Path to sky130_fd_sc_hd__tt_025C_1v80.lib")
    parser.add_argument("--mem", default="mem/test_isa.mem", help="Program .mem file for ROM specialization")
    args = parser.parse_args(argv)

    os.makedirs(OUT_DIR, exist_ok=True)
    os.makedirs(REP_DIR, exist_ok=True)

    yosys_bin = find_yosys()
    if not yosys_bin:
        print("[ERROR] Yosys executable not found on PATH.", file=sys.stderr)
        return 1

    lib_path = find_sky130_liberty(args.lib)
    if not lib_path:
        print_install_help()
        return 1

    ver = subprocess.run([yosys_bin, "-V"], capture_output=True, text=True)
    print(f"Yosys       : {yosys_bin} ({ver.stdout.strip()})")
    print(f"Liberty PDK : {lib_path}")
    print(f"ROM Program : {args.mem}")

    lib_posix = lib_path.replace(os.sep, "/")
    mem_posix = args.mem.replace(os.sep, "/")
    ys_run = os.path.join(OUT_DIR, "synth_sky130_run.ys")
    log_path = os.path.join(OUT_DIR, "yosys_sky130.log")
    stat_txt = os.path.join(REP_DIR, "sky130_stat.txt")
    stat_json = os.path.join(OUT_DIR, "sky130_stats.json")
    mapped_v = os.path.join(OUT_DIR, "mnx8_sky130_mapped.v")

    dont_use_path = os.path.join(ASIC_DIR, "dont_use.txt")
    dont_use_flags = []
    if os.path.isfile(dont_use_path):
        with open(dont_use_path, "r", encoding="utf-8") as fh:
            for raw in fh:
                pat = raw.strip()
                if pat and not pat.startswith("#"):
                    dont_use_flags.append(f"-dont_use {pat}")
    abc_dont_use = (" " + " ".join(dont_use_flags)) if dont_use_flags else ""

    read_lines = "\n".join(f"read_verilog -Iinclude {f}" for f in RTL_CORE)
    ys_src = f"""# Auto-generated SKY130 HD mapping script
{read_lines}
chparam -set MEM_FILE "{mem_posix}" processor_top
hierarchy -check -top processor_top
proc
opt
fsm
opt
memory
opt
techmap
opt
flatten
opt -full
read_liberty -lib "{lib_posix}"
dfflibmap -liberty "{lib_posix}"
abc -liberty "{lib_posix}"{abc_dont_use}
hilomap -hicell sky130_fd_sc_hd__conb_1 HI -locell sky130_fd_sc_hd__conb_1 LO
opt_clean -purge
check -assert
tee -q -o asic/reports/sky130_stat.txt stat -liberty "{lib_posix}"
tee -q -o asic/output/sky130_stats.json stat -json
write_verilog -noattr asic/output/mnx8_sky130_mapped.v
"""
    with open(ys_run, "w", encoding="utf-8") as fh:
        fh.write(ys_src)

    res = subprocess.run([yosys_bin, "-s", ys_run, "-l", log_path], cwd=REPO_ROOT, capture_output=True, text=True)
    if res.returncode != 0:
        print(f"[FAIL] SKY130 Yosys mapping failed (exit {res.returncode})", file=sys.stderr)
        if res.stderr.strip():
            print(res.stderr.strip(), file=sys.stderr)
        return 1

    with open(stat_json, "r", encoding="utf-8") as fh:
        stats = json.load(fh)
    top = stats.get("modules", {}).get("\\processor_top") or stats.get("modules", {}).get("processor_top", {})
    cells_by_type = top.get("num_cells_by_type", {})
    total_cells = top.get("num_cells", 0)

    mapped_seq = sum(
        v for k, v in cells_by_type.items()
        if k.startswith("sky130_fd_sc_hd__") and ("__df" in k or "__edf" in k)
    )
    mapped_comb = sum(
        v for k, v in cells_by_type.items()
        if k.startswith("sky130_fd_sc_hd__") and not ("__df" in k or "__edf" in k)
    )
    unmapped = {k: v for k, v in cells_by_type.items() if not k.startswith("sky130_fd_sc_hd__")}

    area_line = "Not reported"
    if os.path.isfile(stat_txt):
        m = re.search(r"Chip area for module[^\n]*:\s*([0-9.]+)", open(stat_txt, encoding="utf-8").read())
        if m:
            area_line = f"{m.group(1)} um^2 (standard-cell area only)"

    summary = [
        "MNX-8 SKY130 HD Technology Mapping Summary",
        "==========================================",
        f"Liberty        : {lib_path}",
        f"ROM Program    : {args.mem}",
        f"Total Cells    : {total_cells}",
        f"Mapped Comb    : {mapped_comb}",
        f"Mapped Seq(FF) : {mapped_seq}",
        f"Unmapped Cells : {sum(unmapped.values())} ({unmapped if unmapped else 'none'})",
        f"Liberty Area   : {area_line}",
    ]
    summary_path = os.path.join(REP_DIR, "sky130_summary.txt")
    with open(summary_path, "w", encoding="utf-8") as fh:
        fh.write("\n".join(summary) + "\n")
    print("\n".join(summary))

    if total_cells == 0 or unmapped:
        print("[FAIL] Unmapped or empty netlist detected.", file=sys.stderr)
        return 1

    print("[PASS] SKY130 HD technology mapping complete.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
