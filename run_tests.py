#!/usr/bin/env python3
"""Root-level verification runner for MNX-8."""

import os
import subprocess
import sys

REPO_ROOT = os.path.dirname(os.path.abspath(__file__))
INCLUDE_DIR = os.path.join(REPO_ROOT, "include")
OUTPUT_DIR = os.path.join(REPO_ROOT, "output")

RTL_CORE = [
    "source/alu.v",
    "source/control_unit.v",
    "source/data_memory.v",
    "source/decoder.v",
    "source/flags.v",
    "source/instruction_memory.v",
    "source/pc.v",
    "source/register_file.v",
    "source/processor_core.v",
    "source/processor_top.v",
]

VERILOG_TESTS = [
    ("alu_tb", ["source/alu.v", "tb/alu_tb.v"]),
    ("register_file_tb", ["source/register_file.v", "tb/register_file_tb.v"]),
    ("decoder_tb", ["source/decoder.v", "tb/decoder_tb.v"]),
    ("control_unit_tb", ["source/control_unit.v", "tb/control_unit_tb.v"]),
    ("processor_tb", RTL_CORE + ["tb/processor_tb.v"]),
    ("processor_full_tb", RTL_CORE + ["tb/processor_full_tb.v"]),
]


def run_cmd(cmd, label):
    res = subprocess.run(cmd, cwd=REPO_ROOT, capture_output=True, text=True)
    if res.returncode != 0:
        print(f"[FAIL] {label} (exit {res.returncode})")
        if res.stdout.strip():
            print(res.stdout.strip())
        if res.stderr.strip():
            print(res.stderr.strip())
        return False, res.stdout
    return True, res.stdout


def main():
    os.makedirs(OUTPUT_DIR, exist_ok=True)
    all_passed = True

    print("========================================")
    print("MNX-8 Full Verification Suite")
    print("========================================")

    # 1. Assembler unit tests
    ok, out = run_cmd([sys.executable, "assembler/test_assembler.py"], "assembler_unit_tests")
    if ok and "PASS" in out:
        print("[PASS] assembler_unit_tests")
    else:
        print("[FAIL] assembler_unit_tests")
        if out.strip():
            print(out.strip())
        all_passed = False

    # 2. Assemble sample.asm and test_isa.asm cleanly
    for asm_src, mem_dst in [
        ("assembler/sample.asm", "mem/program.mem"),
        ("assembler/test_isa.asm", "mem/test_isa.mem"),
    ]:
        ok, _ = run_cmd(
            [sys.executable, "assembler/assembler.py", asm_src, mem_dst, "--quiet"],
            f"assemble {asm_src}",
        )
        if ok:
            print(f"[PASS] assemble {asm_src} -> {mem_dst}")
        else:
            all_passed = False

    # 3. Compile and run each Verilog testbench (fresh .vvp every run)
    for name, files in VERILOG_TESTS:
        vvp_path = os.path.join(OUTPUT_DIR, f"{name}.vvp")
        if os.path.exists(vvp_path):
            os.remove(vvp_path)

        compile_cmd = ["iverilog", "-Wall", "-I", INCLUDE_DIR, "-o", vvp_path] + files
        ok, comp_out = run_cmd(compile_cmd, f"compile {name}")
        if not ok:
            all_passed = False
            continue

        sim_cmd = ["vvp", vvp_path]
        ok, sim_out = run_cmd(sim_cmd, f"simulate {name}")
        if ok and "RESULT: PASS" in sim_out and "RESULT: FAIL" not in sim_out:
            summary_line = [ln for ln in sim_out.splitlines() if name in ln]
            detail = f" ({summary_line[-1].strip()})" if summary_line else ""
            print(f"[PASS] {name}{detail}")
        else:
            print(f"[FAIL] {name}")
            if sim_out.strip():
                print(sim_out.strip())
            all_passed = False

    print("========================================")
    if all_passed:
        print("OVERALL RESULT: PASS")
        return 0
    print("OVERALL RESULT: FAIL")
    return 1


if __name__ == "__main__":
    sys.exit(main())
