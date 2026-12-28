#!/usr/bin/env python3
"""Root-level verification runner for MNX-8 (directed + reference-model co-simulation)."""

import argparse
import importlib.util
import os
import subprocess
import sys

REPO_ROOT = os.path.dirname(os.path.abspath(__file__))
if REPO_ROOT not in sys.path:
    sys.path.insert(0, REPO_ROOT)

_asm_spec = importlib.util.spec_from_file_location(
    "mnx8_assembler", os.path.join(REPO_ROOT, "assembler", "assembler.py")
)
_asm_mod = importlib.util.module_from_spec(_asm_spec)
_asm_spec.loader.exec_module(_asm_mod)
assemble_lines = _asm_mod.assemble_lines


def write_mem_file(path, machine):
    with open(path, "w", encoding="utf-8") as fh:
        for word in machine:
            fh.write(f"{word:04X}\n")

from verification.mnx8_ref_model import load_mem_file, run_program
from verification.random_prog_gen import generate_program

INCLUDE_DIR = os.path.join(REPO_ROOT, "include")
OUTPUT_DIR = os.path.join(REPO_ROOT, "output")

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

VERILOG_TESTS = [
    ("alu_tb", ["source/alu.v", "tb/alu_tb.v"]),
    ("register_file_tb", ["source/register_file.v", "tb/register_file_tb.v"]),
    ("decoder_tb", ["source/decoder.v", "tb/decoder_tb.v"]),
    ("control_unit_tb", ["source/control_unit.v", "tb/control_unit_tb.v"]),
    ("processor_tb", RTL_CORE + ["tb/processor_tb.v"]),
    ("processor_full_tb", RTL_CORE + ["tb/processor_full_tb.v"]),
    ("demo_programs_tb", RTL_CORE + ["tb/demo_programs_tb.v"]),
    ("corner_case_tb", RTL_CORE + ["tb/corner_case_tb.v"]),
]

DEFAULT_SEEDS = [101, 202, 303, 404, 505]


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


def parse_cosim_output(stdout):
    data = {"regs": [0] * 8, "ram": [0] * 256}
    for raw in stdout.splitlines():
        line = raw.strip()
        if line.startswith("COSIM_HALTED="):
            data["halted"] = bool(int(line.split("=", 1)[1]))
        elif line.startswith("COSIM_CYCLES="):
            data["cycles"] = int(line.split("=", 1)[1])
        elif line.startswith("COSIM_PC="):
            data["pc"] = int(line.split("=", 1)[1])
        elif line.startswith("COSIM_FLAGS="):
            data["flags"] = int(line.split("=", 1)[1])
        elif line.startswith("COSIM_ERRORS="):
            data["errors"] = int(line.split("=", 1)[1])
        elif line.startswith("COSIM_RAM_") and "=" in line:
            k, v = line.split("=", 1)
            idx = int(k.replace("COSIM_RAM_", ""))
            data["ram"][idx] = int(v)
        elif line.startswith("COSIM_R") and "=" in line:
            k, v = line.split("=", 1)
            idx = int(k.replace("COSIM_R", ""))
            data["regs"][idx] = int(v)
    return data


def run_cosim(label, mem_rel_path, keep_vcd=False):
    mem_abs = os.path.join(REPO_ROOT, mem_rel_path)
    rom = load_mem_file(mem_abs)
    ref = run_program(rom, max_instructions=2000)

    vvp_path = os.path.join(OUTPUT_DIR, f"cosim_{label}.vvp")
    vcd_rel = f"output/cosim_{label}.vcd"
    vcd_abs = os.path.join(REPO_ROOT, vcd_rel)
    for p in (vvp_path, vcd_abs):
        if os.path.exists(p):
            os.remove(p)

    mem_posix = mem_rel_path.replace(os.sep, "/")
    compile_cmd = [
        "iverilog", "-Wall", "-I", INCLUDE_DIR,
        f'-DMEM_FILE="{mem_posix}"',
        "-o", vvp_path, *RTL_CORE, "tb/cosim_tb.v",
    ]
    ok, _ = run_cmd(compile_cmd, f"compile cosim {label}")
    if not ok:
        return False

    ok, sim_out = run_cmd(["vvp", vvp_path, f"+VCD_FILE={vcd_rel}"], f"cosim {label}")
    if not ok:
        return False

    rtl = parse_cosim_output(sim_out)
    mismatches = []
    if rtl.get("errors", 1) != 0:
        mismatches.append(f"protocol_errors={rtl.get('errors')}")
    if rtl.get("halted") != ref.halted:
        mismatches.append(f"halted rtl={rtl.get('halted')} ref={ref.halted}")
    if rtl.get("pc") != ref.pc:
        mismatches.append(f"pc rtl={rtl.get('pc')} ref={ref.pc}")
    if rtl.get("flags") != ref.flags_nibble:
        mismatches.append(f"flags rtl={rtl.get('flags'):04b} ref={ref.flags_nibble:04b}")
    for i in range(8):
        if rtl["regs"][i] != ref.regs[i]:
            mismatches.append(f"R{i} rtl={rtl['regs'][i]} ref={ref.regs[i]}")
    for i in range(256):
        if rtl["ram"][i] != ref.ram[i]:
            mismatches.append(f"RAM[{i}] rtl={rtl['ram'][i]} ref={ref.ram[i]}")

    if mismatches:
        print(f"[FAIL] cosim_{label}: " + "; ".join(mismatches[:8]))
        print(f"       Waveform saved at: {vcd_rel}")
        return False

    if not keep_vcd and os.path.exists(vcd_abs):
        os.remove(vcd_abs)
    print(f"[PASS] cosim_{label} (insts={ref.instructions}, cycles={rtl.get('cycles')}, PC={ref.pc}, flags={ref.flags_nibble:04b})")
    return True


def main(argv=None):
    parser = argparse.ArgumentParser(description="MNX-8 Full Verification Suite")
    parser.add_argument("--seeds", type=int, nargs="+", default=DEFAULT_SEEDS,
                        help="Random seeds for reference-model co-simulation")
    parser.add_argument("--keep-vcd", action="store_true",
                        help="Keep VCD waveforms even for passing co-simulation runs")
    args = parser.parse_args(argv)

    os.makedirs(OUTPUT_DIR, exist_ok=True)
    os.makedirs(os.path.join(REPO_ROOT, "mem", "demos"), exist_ok=True)
    os.makedirs(os.path.join(REPO_ROOT, "mem", "random"), exist_ok=True)

    passed_count = 0
    failed_count = 0

    def record(ok):
        nonlocal passed_count, failed_count
        if ok:
            passed_count += 1
        else:
            failed_count += 1

    print("========================================")
    print("MNX-8 Full Verification Suite")
    print("========================================")

    # 1. Assembler unit tests
    ok, out = run_cmd([sys.executable, "assembler/test_assembler.py"], "assembler_unit_tests")
    if ok and "PASS" in out:
        print("[PASS] assembler_unit_tests")
        record(True)
    else:
        print("[FAIL] assembler_unit_tests")
        if out.strip():
            print(out.strip())
        record(False)

    # 2. Assemble all static assembly programs
    asm_targets = [
        ("assembler/sample.asm", "mem/program.mem"),
        ("assembler/test_isa.asm", "mem/test_isa.mem"),
        ("assembler/corner_cases.asm", "mem/corner_cases.mem"),
        ("assembler/demos/demo_add.asm", "mem/demos/demo_add.mem"),
        ("assembler/demos/demo_sub.asm", "mem/demos/demo_sub.mem"),
        ("assembler/demos/demo_array_sum.asm", "mem/demos/demo_array_sum.mem"),
        ("assembler/demos/demo_fibonacci.asm", "mem/demos/demo_fibonacci.mem"),
        ("assembler/demos/demo_factorial.asm", "mem/demos/demo_factorial.mem"),
        ("assembler/demos/demo_branch_loop.asm", "mem/demos/demo_branch_loop.mem"),
    ]
    for asm_src, mem_dst in asm_targets:
        ok, _ = run_cmd(
            [sys.executable, "assembler/assembler.py", asm_src, mem_dst, "--quiet"],
            f"assemble {asm_src}",
        )
        if ok:
            print(f"[PASS] assemble {asm_src} -> {mem_dst}")
        record(ok)

    # 3. Compile and run each Verilog testbench
    for name, files in VERILOG_TESTS:
        vvp_path = os.path.join(OUTPUT_DIR, f"{name}.vvp")
        if os.path.exists(vvp_path):
            os.remove(vvp_path)

        compile_cmd = ["iverilog", "-Wall", "-I", INCLUDE_DIR, "-o", vvp_path] + files
        ok, _ = run_cmd(compile_cmd, f"compile {name}")
        if not ok:
            record(False)
            continue

        ok, sim_out = run_cmd(["vvp", vvp_path], f"simulate {name}")
        if ok and "RESULT: PASS" in sim_out and "RESULT: FAIL" not in sim_out:
            summary_line = [ln for ln in sim_out.splitlines() if name in ln]
            detail = f" ({summary_line[-1].strip()})" if summary_line else ""
            print(f"[PASS] {name}{detail}")
            record(True)
        else:
            print(f"[FAIL] {name}")
            if sim_out.strip():
                print(sim_out.strip())
            vcd_candidate = os.path.join("output", f"{name}.vcd")
            if os.path.exists(os.path.join(REPO_ROOT, vcd_candidate)):
                print(f"       Waveform saved at: {vcd_candidate}")
            record(False)

    # 4. Reference-model co-simulation on directed & demo programs
    for label, mem_rel in [
        ("test_isa", "mem/test_isa.mem"),
        ("corner_cases", "mem/corner_cases.mem"),
        ("demo_fibonacci", "mem/demos/demo_fibonacci.mem"),
        ("demo_factorial", "mem/demos/demo_factorial.mem"),
    ]:
        record(run_cosim(label, mem_rel, keep_vcd=args.keep_vcd))

    # 5. Reproducible randomized assembly generation + RTL vs. Python reference co-simulation
    print(f"--- Randomized Co-Simulation (seeds: {args.seeds}) ---")
    for seed in args.seeds:
        asm_lines = generate_program(seed=seed, body_len=32)
        machine, _ = assemble_lines(asm_lines)
        mem_rel = os.path.join("mem", "random", f"rand_seed_{seed}.mem")
        write_mem_file(os.path.join(REPO_ROOT, mem_rel), machine)
        record(run_cosim(f"rand_seed_{seed}", mem_rel, keep_vcd=args.keep_vcd))

    print("========================================")
    print(f"SUMMARY: {passed_count} passed, {failed_count} failed")
    if failed_count == 0:
        print("OVERALL RESULT: PASS")
        return 0
    print("OVERALL RESULT: FAIL")
    return 1


if __name__ == "__main__":
    sys.exit(main())
