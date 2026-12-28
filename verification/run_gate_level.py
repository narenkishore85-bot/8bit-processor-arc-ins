#!/usr/bin/env python3
"""Gate-level vs. RTL functional equivalence runner for MNX-8."""

import argparse
import os
import shutil
import subprocess
import sys

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
INCLUDE_DIR = os.path.join(REPO_ROOT, "include")
OUTPUT_DIR = os.path.join(REPO_ROOT, "output")
BASELINE_NETLIST_REL = os.path.join("synthesis", "output", "mnx8_synth.v")
EXT_SYNTH_DIR = os.path.join(REPO_ROOT, "synthesis", "output", "ext")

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

EXTENDED_PROGRAMS = [
    ("test_isa", "mem/test_isa.mem", "All 20 ISA instructions, taken/not-taken branches, loop, RAM"),
    ("corner_cases", "mem/corner_cases.mem", "0x00/0x01/0x7F/0x80/0xFE/0xFF, overflow, underflow, RAM 0/255"),
    ("demo_fibonacci", "mem/demos/demo_fibonacci.mem", "Iterative loop F(10)=55, F(9)=34"),
    ("demo_factorial", "mem/demos/demo_factorial.mem", "Nested iterative multiplication 5!=120"),
    ("demo_branch_loop", "mem/demos/demo_branch_loop.mem", "Countdown loop + BEQ/BNE/BC/BN/JMP"),
]

ISA_20_INSTRUCTIONS = [
    "NOP", "ADD", "SUB", "AND", "OR", "XOR", "NOT", "SHL", "SHR", "LOAD",
    "STORE", "LOADI", "CMP", "JMP", "BEQ", "BNE", "BC", "BN", "MOV", "HALT",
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


def synthesize_isolated(yosys_bin, name, mem_rel_path):
    prog_dir = os.path.join(EXT_SYNTH_DIR, name)
    os.makedirs(prog_dir, exist_ok=True)
    ys_path = os.path.join(prog_dir, "synth.ys")
    log_path = os.path.join(prog_dir, "yosys.log")
    netlist_rel = os.path.join("synthesis", "output", "ext", name, "netlist.v").replace(os.sep, "/")
    mem_posix = mem_rel_path.replace(os.sep, "/")

    read_lines = "\n".join(f"read_verilog -Iinclude {f}" for f in RTL_CORE)
    ys_script = f"""# Isolated gate-level synthesis for {name} ({mem_posix})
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
abc -g cmos2
opt_clean -purge
check -assert
write_verilog -noattr {netlist_rel}
"""
    with open(ys_path, "w", encoding="utf-8") as fh:
        fh.write(ys_script)

    res = subprocess.run([yosys_bin, "-s", ys_path, "-l", log_path], cwd=REPO_ROOT, capture_output=True, text=True)
    if res.returncode != 0:
        return None, f"Yosys synthesis failed (see {log_path})"
    return netlist_rel, None


def verify_one(iverilog_bin, vvp_bin, name, mem_rel_path, netlist_rel_path, keep_vcd=False):
    rtl_vvp = os.path.join(OUTPUT_DIR, f"gate_cmp_rtl_{name}.vvp")
    gate_vvp = os.path.join(OUTPUT_DIR, f"gate_level_{name}.vvp")
    gate_vcd_rel = f"output/gate_level_{name}.vcd"
    gate_vcd_abs = os.path.join(REPO_ROOT, gate_vcd_rel)

    for p in (rtl_vvp, gate_vvp, gate_vcd_abs):
        if os.path.exists(p):
            os.remove(p)

    mem_posix = mem_rel_path.replace(os.sep, "/")
    rtl_cmd = [
        iverilog_bin, "-Wall", "-I", INCLUDE_DIR,
        f'-DMEM_FILE="{mem_posix}"',
        "-o", rtl_vvp, *RTL_CORE, "tb/cosim_tb.v",
    ]
    res = subprocess.run(rtl_cmd, cwd=REPO_ROOT, capture_output=True, text=True)
    if res.returncode != 0:
        return False, f"RTL compile failed: {res.stderr.strip()}"

    res = subprocess.run([vvp_bin, rtl_vvp, "+MAX_CYCLES=2000"], cwd=REPO_ROOT, capture_output=True, text=True)
    if res.returncode != 0:
        return False, "RTL simulation failed"
    rtl = parse_kv(res.stdout, "COSIM_")

    gate_cmd = [iverilog_bin, "-Wall", "-o", gate_vvp, netlist_rel_path, "tb/gate_level_tb.v"]
    res = subprocess.run(gate_cmd, cwd=REPO_ROOT, capture_output=True, text=True)
    if res.returncode != 0:
        return False, f"Gate compile failed: {res.stderr.strip()}"

    res = subprocess.run(
        [vvp_bin, gate_vvp, f"+VCD_FILE={gate_vcd_rel}", "+MAX_CYCLES=2000"],
        cwd=REPO_ROOT, capture_output=True, text=True,
    )
    if res.returncode != 0:
        return False, "Gate simulation failed"
    gate = parse_kv(res.stdout, "GATE_")

    mismatches = []
    if gate.get("halted") != rtl.get("halted"):
        mismatches.append(f"HALTED gate={gate.get('halted')} rtl={rtl.get('halted')}")
    if gate.get("cycles") != rtl.get("cycles"):
        mismatches.append(f"CYCLES gate={gate.get('cycles')} rtl={rtl.get('cycles')}")
    if gate.get("pc") != rtl.get("pc"):
        mismatches.append(f"PC gate={gate.get('pc')} rtl={rtl.get('pc')}")
    if gate.get("flags") != rtl.get("flags"):
        mismatches.append(f"FLAGS gate={gate.get('flags'):04b} rtl={rtl.get('flags'):04b}")
    for i in range(8):
        if gate["regs"][i] != rtl["regs"][i]:
            mismatches.append(f"R{i} gate={gate['regs'][i]} rtl={rtl['regs'][i]}")
    if not gate.get("halt_stab", False):
        mismatches.append("HALT_STAB=0")
    if gate.get("reset_pc", -1) != 0 or gate.get("reset_state", -1) != 0 or gate.get("reset_halted", -1) != 0:
        mismatches.append(f"RESET pc={gate.get('reset_pc')} state={gate.get('reset_state')} halted={gate.get('reset_halted')}")

    if mismatches:
        return False, f"{'; '.join(mismatches)} (VCD: {gate_vcd_rel}, Netlist: {netlist_rel_path})"

    if not keep_vcd and os.path.exists(gate_vcd_abs):
        os.remove(gate_vcd_abs)
    return True, f"cycles={gate.get('cycles')}, PC={gate.get('pc')}, flags={gate.get('flags'):04b}"


def main(argv=None):
    parser = argparse.ArgumentParser(description="MNX-8 Gate-Level vs. RTL Verification")
    parser.add_argument("--baseline-only", action="store_true", help="Only verify baseline synthesis/output/mnx8_synth.v")
    parser.add_argument("--keep-vcd", action="store_true", help="Keep VCD waveforms on passing tests")
    args = parser.parse_args(argv)

    iverilog_bin = shutil.which("iverilog")
    vvp_bin = shutil.which("vvp")
    yosys_bin = shutil.which("yosys")

    if not iverilog_bin or not vvp_bin:
        print("[ERROR] Icarus Verilog (iverilog/vvp) not found on PATH.", file=sys.stderr)
        return 1

    os.makedirs(OUTPUT_DIR, exist_ok=True)
    passed = 0
    failed = 0

    print("========================================")
    print("MNX-8 Gate-Level vs. RTL Verification")
    print("========================================")

    # 1. Baseline netlist (mem/program.mem)
    if os.path.isfile(os.path.join(REPO_ROOT, BASELINE_NETLIST_REL)):
        ok, info = verify_one(iverilog_bin, vvp_bin, "baseline_program", "mem/program.mem", BASELINE_NETLIST_REL, args.keep_vcd)
        if ok:
            print(f"[PASS] baseline_program ({info})")
            passed += 1
        else:
            print(f"[FAIL] baseline_program: {info}")
            failed += 1
    else:
        print(f"[FAIL] baseline_program: netlist not found ({BASELINE_NETLIST_REL})")
        failed += 1

    # 2. Extended 20-instruction ISA suite (isolated per-program synthesis)
    isa_covered = False
    if not args.baseline_only:
        if not yosys_bin:
            print("[WARN] yosys not found on PATH; skipping isolated extended netlist synthesis.")
        else:
            for name, mem_rel, desc in EXTENDED_PROGRAMS:
                netlist_rel, err = synthesize_isolated(yosys_bin, name, mem_rel)
                if err:
                    print(f"[FAIL] {name}: {err}")
                    failed += 1
                    continue
                ok, info = verify_one(iverilog_bin, vvp_bin, name, mem_rel, netlist_rel, args.keep_vcd)
                if ok:
                    print(f"[PASS] {name} ({info}) — {desc}")
                    passed += 1
                    if name == "test_isa":
                        isa_covered = True
                else:
                    print(f"[FAIL] {name}: {info}")
                    failed += 1

    print("----------------------------------------")
    if isa_covered:
        print(f"20-Instruction ISA Gate-Level Coverage: 20/20 ({', '.join(ISA_20_INSTRUCTIONS)})")
    else:
        print("20-Instruction ISA Gate-Level Coverage: baseline only (LOADI, MOV, HALT)")
    print(f"SUMMARY: {passed} passed, {failed} failed")
    if failed == 0:
        print("OVERALL RESULT: PASS")
        return 0
    print("OVERALL RESULT: FAIL")
    return 1


if __name__ == "__main__":
    sys.exit(main())
