#!/usr/bin/env python3
"""Post-mapping SKY130 HD gate-level vs. RTL functional verification for MNX-8."""

import argparse
import os
import shutil
import subprocess
import sys

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
INCLUDE_DIR = os.path.join(REPO_ROOT, "include")
OUTPUT_DIR = os.path.join(REPO_ROOT, "output")
DEFAULT_MAPPED_NETLIST = os.path.join("asic", "output", "mnx8_sky130_mapped.v")
SKY130_VERILOG = os.path.join("asic", "pdk", "sky130_fd_sc_hd_functional.v")
MEM_FILE = "mem/test_isa.mem"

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


def parse_kv(stdout, prefix):
    data = {"regs": [0] * 8}
    for raw in stdout.splitlines():
        line = raw.strip()
        if not line.startswith(prefix):
            continue
        rest = line[len(prefix):]
        if "=" not in rest:
            continue
        k, v = rest.split("=", 1)
        if k == "HALTED":
            data["halted"] = bool(int(v))
        elif k == "CYCLES":
            data["cycles"] = int(v)
        elif k == "PC":
            data["pc"] = int(v)
        elif k == "FLAGS":
            data["flags"] = int(v)
        elif k == "HALT_STAB":
            data["halt_stab"] = bool(int(v))
        elif k.startswith("R") and k[1:].isdigit():
            data["regs"][int(k[1:])] = int(v)
        elif k.startswith("RESET_"):
            data[k.lower()] = int(v)
    return data


def main(argv=None):
    parser = argparse.ArgumentParser(description="MNX-8 SKY130 Post-Mapping Gate-Level Verification")
    parser.add_argument("--netlist", default=DEFAULT_MAPPED_NETLIST, help="Path to mapped SKY130 Verilog netlist")
    parser.add_argument("--keep-vcd", action="store_true", help="Keep output/sky130_gate_tb.vcd on PASS")
    args = parser.parse_args(argv)
    mapped_netlist = args.netlist

    iverilog_bin = shutil.which("iverilog")
    vvp_bin = shutil.which("vvp")
    if not iverilog_bin or not vvp_bin:
        print("[ERROR] Icarus Verilog (iverilog/vvp) not found on PATH.", file=sys.stderr)
        return 1

    for req in (mapped_netlist, SKY130_VERILOG, MEM_FILE):
        if not os.path.isfile(os.path.join(REPO_ROOT, req)):
            print(f"[ERROR] Missing required file: {req}", file=sys.stderr)
            return 1

    os.makedirs(OUTPUT_DIR, exist_ok=True)
    rtl_vvp = os.path.join(OUTPUT_DIR, "sky130_cmp_rtl.vvp")
    gate_vvp = os.path.join(OUTPUT_DIR, "sky130_gate_tb.vvp")
    gate_vcd_rel = "output/sky130_gate_tb.vcd"
    gate_vcd_abs = os.path.join(REPO_ROOT, gate_vcd_rel)

    for p in (rtl_vvp, gate_vvp, gate_vcd_abs):
        if os.path.exists(p):
            os.remove(p)

    # 1. RTL Reference (mem/test_isa.mem)
    rtl_cmd = [
        iverilog_bin, "-Wall", "-I", INCLUDE_DIR,
        f'-DMEM_FILE="{MEM_FILE}"',
        "-o", rtl_vvp, *RTL_CORE, "tb/cosim_tb.v",
    ]
    res = subprocess.run(rtl_cmd, cwd=REPO_ROOT, capture_output=True, text=True)
    if res.returncode != 0:
        print("[FAIL] RTL compilation failed:", res.stderr, file=sys.stderr)
        return 1

    res = subprocess.run([vvp_bin, rtl_vvp, "+MAX_CYCLES=2000"], cwd=REPO_ROOT, capture_output=True, text=True)
    if res.returncode != 0:
        print("[FAIL] RTL simulation failed.", file=sys.stderr)
        return 1
    rtl = parse_kv(res.stdout, "COSIM_")

    # 2. SKY130 Mapped Gate-Level Simulation
    gate_cmd = [
        iverilog_bin, "-DFUNCTIONAL", "-DUNIT_DELAY=#1",
        "-o", gate_vvp, SKY130_VERILOG, mapped_netlist, "tb/gate_level_tb.v",
    ]
    res = subprocess.run(gate_cmd, cwd=REPO_ROOT, capture_output=True, text=True)
    if res.stderr.strip():
        print("SKY130 Gate Compile Warnings:")
        print(res.stderr.strip())
    if res.returncode != 0:
        print("[FAIL] SKY130 gate-level compilation failed.", file=sys.stderr)
        return 1

    res = subprocess.run(
        [vvp_bin, gate_vvp, f"+VCD_FILE={gate_vcd_rel}", "+MAX_CYCLES=2000"],
        cwd=REPO_ROOT, capture_output=True, text=True,
    )
    if res.returncode != 0:
        print("[FAIL] SKY130 gate-level simulation failed.", file=sys.stderr)
        return 1
    gate = parse_kv(res.stdout, "GATE_")

    mismatches = []
    if gate.get("halted") != rtl.get("halted"):
        mismatches.append(f"HALTED: gate={gate.get('halted')} rtl={rtl.get('halted')}")
    if gate.get("cycles") != rtl.get("cycles"):
        mismatches.append(f"CYCLES: gate={gate.get('cycles')} rtl={rtl.get('cycles')}")
    if gate.get("pc") != rtl.get("pc"):
        mismatches.append(f"PC: gate={gate.get('pc')} rtl={rtl.get('pc')}")
    if gate.get("flags") != rtl.get("flags"):
        mismatches.append(f"FLAGS: gate={gate.get('flags'):04b} rtl={rtl.get('flags'):04b}")
    for i in range(8):
        if gate["regs"][i] != rtl["regs"][i]:
            mismatches.append(f"R{i}: gate={gate['regs'][i]} rtl={rtl['regs'][i]}")
    if not gate.get("halt_stab", False):
        mismatches.append("HALT_STAB: PC/state not stable at HALT")
    if gate.get("reset_pc", -1) != 0 or gate.get("reset_state", -1) != 0 or gate.get("reset_halted", -1) != 0:
        mismatches.append(f"RESET: pc={gate.get('reset_pc')} state={gate.get('reset_state')} halted={gate.get('reset_halted')}")

    print("========================================")
    print("MNX-8 SKY130 Gate-Level vs. RTL (test_isa.mem)")
    print("========================================")
    print(f"RTL  : HALTED={rtl.get('halted')} CYCLES={rtl.get('cycles')} PC={rtl.get('pc')} FLAGS={rtl.get('flags'):04b} REGS={rtl['regs']}")
    print(f"Gate : HALTED={gate.get('halted')} CYCLES={gate.get('cycles')} PC={gate.get('pc')} FLAGS={gate.get('flags'):04b} REGS={gate['regs']}")
    print("----------------------------------------")

    if mismatches:
        print("[FAIL] Functional mismatch:")
        for m in mismatches:
            print(f"  - {m}")
        print(f"Waveform saved at: {gate_vcd_rel}")
        print("RESULT: FAIL")
        return 1

    if not args.keep_vcd and os.path.exists(gate_vcd_abs):
        os.remove(gate_vcd_abs)
    print("[PASS] SKY130 mapped netlist matches RTL across all 20 ISA instructions, registers, flags, HALT, and reset.")
    print("RESULT: PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
