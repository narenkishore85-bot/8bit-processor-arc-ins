import argparse
import os
import sys

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
if SCRIPT_DIR not in sys.path:
    sys.path.insert(0, SCRIPT_DIR)

from encoder import (
    AssemblyError,
    encode_add,
    encode_and,
    encode_bc,
    encode_beq,
    encode_bn,
    encode_bne,
    encode_cmp,
    encode_halt,
    encode_jmp,
    encode_load,
    encode_loadi,
    encode_mov,
    encode_nop,
    encode_not,
    encode_or,
    encode_shl,
    encode_shr,
    encode_store,
    encode_sub,
    encode_xor,
)
from lexer import tokenize
from parser import parse

REPO_ROOT = os.path.dirname(SCRIPT_DIR)
DEFAULT_INPUT = os.path.join(SCRIPT_DIR, "sample.asm")
DEFAULT_OUTPUT = os.path.join(REPO_ROOT, "mem", "program.mem")

BRANCH_ENCODERS = {
    "JMP": encode_jmp,
    "BEQ": encode_beq,
    "BNE": encode_bne,
    "BC": encode_bc,
    "BN": encode_bn,
}

EXPECTED_OPERANDS = {
    "NOP": 0,
    "HALT": 0,
    "ADD": 3,
    "SUB": 3,
    "AND": 3,
    "OR": 3,
    "XOR": 3,
    "NOT": 2,
    "SHL": 2,
    "SHR": 2,
    "LOAD": 2,
    "STORE": 2,
    "LOADI": 2,
    "CMP": 2,
    "MOV": 2,
    "JMP": 1,
    "BEQ": 1,
    "BNE": 1,
    "BC": 1,
    "BN": 1,
}


def strip_comment(line):
    if ";" in line:
        line = line[:line.index(";")]
    return line.strip()


def parse_int(token, kind="value"):
    try:
        return int(token, 0)
    except ValueError:
        raise AssemblyError(f"Invalid {kind} '{token}' (expected integer 0-255)")


def resolve_target(target, symbols):
    if target in symbols:
        addr = symbols[target]
    else:
        try:
            addr = int(target, 0)
        except ValueError:
            raise AssemblyError(f"Undefined label or invalid address '{target}'")
    if addr < 0 or addr > 255:
        raise AssemblyError(f"Target address {addr} out of 8-bit range (0-255)")
    return addr


def assemble_line(line, symbols):
    tokens = tokenize(line)
    if not tokens:
        return None

    parsed = parse(tokens)
    if parsed is None:
        return None

    inst, operands = parsed

    if inst in ("JZ", "JNZ", "JC", "JNC"):
        raise AssemblyError(
            f"Unsupported alias '{inst}'; use BEQ, BNE, BC, or BN per MNX-8 ISA"
        )

    if inst not in EXPECTED_OPERANDS:
        raise AssemblyError(f"Unknown instruction '{inst}'")

    expected = EXPECTED_OPERANDS[inst]
    if len(operands) != expected:
        raise AssemblyError(
            f"Instruction '{inst}' expects {expected} operand(s), got {len(operands)}"
        )

    if inst == "NOP":
        return encode_nop()
    if inst == "HALT":
        return encode_halt()
    if inst == "ADD":
        return encode_add(operands[0], operands[1], operands[2])
    if inst == "SUB":
        return encode_sub(operands[0], operands[1], operands[2])
    if inst == "AND":
        return encode_and(operands[0], operands[1], operands[2])
    if inst == "OR":
        return encode_or(operands[0], operands[1], operands[2])
    if inst == "XOR":
        return encode_xor(operands[0], operands[1], operands[2])
    if inst == "NOT":
        return encode_not(operands[0], operands[1])
    if inst == "SHL":
        return encode_shl(operands[0], operands[1])
    if inst == "SHR":
        return encode_shr(operands[0], operands[1])
    if inst == "LOAD":
        return encode_load(operands[0], parse_int(operands[1], "memory address"))
    if inst == "STORE":
        return encode_store(operands[0], parse_int(operands[1], "memory address"))
    if inst == "LOADI":
        return encode_loadi(operands[0], parse_int(operands[1], "immediate"))
    if inst == "CMP":
        return encode_cmp(operands[0], operands[1])
    if inst == "MOV":
        return encode_mov(operands[0], operands[1])
    if inst in BRANCH_ENCODERS:
        addr = resolve_target(operands[0], symbols)
        return BRANCH_ENCODERS[inst](addr)

    raise AssemblyError(f"Unhandled instruction '{inst}'")


def assemble_lines(lines):
    symbols = {}
    pc = 0
    instructions_with_lineno = []

    # Pass 1: Build symbol table
    for lineno, raw_line in enumerate(lines, start=1):
        clean = strip_comment(raw_line)
        if not clean:
            continue

        # Support standalone label ("loop:") or inline label ("loop: ADD R1, R2, R3")
        if ":" in clean:
            colon_idx = clean.index(":")
            label = clean[:colon_idx].strip()
            rest = clean[colon_idx + 1:].strip()
            if not label or any(ch.isspace() for ch in label):
                raise AssemblyError(f"Line {lineno}: Invalid label syntax '{raw_line.strip()}'")
            if label in symbols:
                raise AssemblyError(f"Line {lineno}: Duplicate label '{label}'")
            if pc > 255:
                raise AssemblyError(f"Line {lineno}: Program exceeds 256-instruction memory")
            symbols[label] = pc
            if rest:
                instructions_with_lineno.append((lineno, rest))
                pc += 1
        else:
            if pc > 255:
                raise AssemblyError(f"Line {lineno}: Program exceeds 256-instruction memory")
            instructions_with_lineno.append((lineno, clean))
            pc += 1

    # Pass 2: Encode instructions
    machine = []
    for lineno, inst_line in instructions_with_lineno:
        try:
            code = assemble_line(inst_line, symbols)
        except AssemblyError as exc:
            raise AssemblyError(f"Line {lineno}: {exc} | '{inst_line}'") from exc
        if code is not None:
            machine.append(code)

    return machine, symbols


def main(argv=None):
    arg_parser = argparse.ArgumentParser(description="MNX-8 Two-Pass Assembler")
    arg_parser.add_argument(
        "input",
        nargs="?",
        default=DEFAULT_INPUT,
        help=f"Input assembly file (default: {DEFAULT_INPUT})",
    )
    arg_parser.add_argument(
        "output",
        nargs="?",
        default=DEFAULT_OUTPUT,
        help=f"Output machine-code hex file (default: {DEFAULT_OUTPUT})",
    )
    arg_parser.add_argument(
        "-q",
        "--quiet",
        action="store_true",
        help="Suppress summary output",
    )
    args = arg_parser.parse_args(argv)

    if not os.path.isfile(args.input):
        print(f"Assembly error: Input file not found: {args.input}", file=sys.stderr)
        return 1

    with open(args.input, "r", encoding="utf-8") as f:
        lines = f.readlines()

    try:
        machine, symbols = assemble_lines(lines)
    except AssemblyError as exc:
        print(f"Assembly error: {exc}", file=sys.stderr)
        return 1

    out_dir = os.path.dirname(os.path.abspath(args.output))
    if out_dir:
        os.makedirs(out_dir, exist_ok=True)

    with open(args.output, "w", encoding="utf-8") as f:
        for inst in machine:
            f.write(f"{inst:04X}\n")

    if not args.quiet:
        print("\n====================================")
        print("MNX-8 Assembler")
        print("====================================")
        print(f"Input : {args.input}")
        print(f"Output: {args.output}")
        print("\nMachine Code:")
        for addr, inst in enumerate(machine):
            print(f"  [{addr:3d}] {inst:04X}")
        print("\nLabels:")
        if not symbols:
            print("  (none)")
        else:
            for label, addr in symbols.items():
                print(f"  {label:12} -> {addr}")
        print("\nAssembly complete!")

    return 0


if __name__ == "__main__":
    sys.exit(main())
