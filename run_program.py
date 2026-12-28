#!/usr/bin/env python3
"""Interactive program runner for MNX-8 (independent of verification tests)."""

import argparse
import os
import subprocess
import sys

REPO_ROOT = os.path.dirname(os.path.abspath(__file__))
INCLUDE_DIR = os.path.join(REPO_ROOT, "include")
OUTPUT_DIR = os.path.join(REPO_ROOT, "output")
DEFAULT_MEM = os.path.join(REPO_ROOT, "mem", "program.mem")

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


def main(argv=None):
    parser = argparse.ArgumentParser(
        description="Run mem/program.mem on the MNX-8 processor RTL and print final state."
    )
    parser.add_argument(
        "--max-cycles",
        type=int,
        default=1000,
        help="Maximum clock cycles before timeout (default: 1000)",
    )
    args = parser.parse_args(argv)

    if args.max_cycles <= 0:
        print("Error: --max-cycles must be a positive integer.", file=sys.stderr)
        return 1

    if not os.path.isfile(DEFAULT_MEM):
        print(
            f"Error: Machine code file not found: {DEFAULT_MEM}\n"
            "Run 'python assembler/assembler.py' first to assemble assembler/sample.asm.",
            file=sys.stderr,
        )
        return 1

    os.makedirs(OUTPUT_DIR, exist_ok=True)
    vvp_path = os.path.join(OUTPUT_DIR, "run_program.vvp")
    if os.path.exists(vvp_path):
        os.remove(vvp_path)

    compile_cmd = [
        "iverilog",
        "-Wall",
        "-I",
        INCLUDE_DIR,
        "-o",
        vvp_path,
        *RTL_CORE,
        "tb/run_program_tb.v",
    ]
    comp = subprocess.run(compile_cmd, cwd=REPO_ROOT, capture_output=True, text=True)
    if comp.returncode != 0:
        print("Compilation failed:", file=sys.stderr)
        if comp.stdout.strip():
            print(comp.stdout.strip(), file=sys.stderr)
        if comp.stderr.strip():
            print(comp.stderr.strip(), file=sys.stderr)
        return 1

    sim_cmd = ["vvp", vvp_path, f"+MAX_CYCLES={args.max_cycles}"]
    sim = subprocess.run(sim_cmd, cwd=REPO_ROOT, capture_output=True, text=True)
    if sim.stdout:
        print(sim.stdout.rstrip())
    if sim.returncode != 0:
        if sim.stderr.strip():
            print(sim.stderr.strip(), file=sys.stderr)
        return 1

    if "Status         : TIMEOUT" in sim.stdout:
        return 1

    return 0


if __name__ == "__main__":
    sys.exit(main())
