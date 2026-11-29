import os
import subprocess
import sys
import tempfile

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
if SCRIPT_DIR not in sys.path:
    sys.path.insert(0, SCRIPT_DIR)

from assembler import AssemblyError, assemble_lines


def test_all_20_instructions():
    src = [
        "start:",
        "  NOP",
        "  ADD R1, R2, R3",
        "  SUB R4, R5, R6",
        "  AND R0, R1, R2",
        "  OR  R3, R4, R5",
        "  XOR R6, R7, R0",
        "  NOT R1, R2",
        "  SHL R2, R3",
        "  SHR R4, R5",
        "  LOAD R1, 42",
        "  STORE R2, 99",
        "  LOADI R3, 255",
        "  CMP R1, R2",
        "  JMP start",
        "  BEQ target",
        "  BNE target",
        "  BC  target",
        "  BN  target",
        "  MOV R7, R0",
        "target:",
        "  HALT",
    ]
    machine, symbols = assemble_lines(src)
    assert symbols == {"start": 0, "target": 19}, f"Unexpected symbols: {symbols}"
    expected = [
        (0x00 << 11),                                           # NOP
        (0x01 << 11) | (1 << 8) | (2 << 5) | (3 << 2),          # ADD R1, R2, R3
        (0x02 << 11) | (4 << 8) | (5 << 5) | (6 << 2),          # SUB R4, R5, R6
        (0x03 << 11) | (0 << 8) | (1 << 5) | (2 << 2),          # AND R0, R1, R2
        (0x04 << 11) | (3 << 8) | (4 << 5) | (5 << 2),          # OR  R3, R4, R5
        (0x05 << 11) | (6 << 8) | (7 << 5) | (0 << 2),          # XOR R6, R7, R0
        (0x06 << 11) | (1 << 8) | (2 << 5),                     # NOT R1, R2
        (0x07 << 11) | (2 << 8) | (3 << 5),                     # SHL R2, R3
        (0x08 << 11) | (4 << 8) | (5 << 5),                     # SHR R4, R5
        (0x09 << 11) | (1 << 8) | 42,                           # LOAD R1, 42
        (0x0A << 11) | (2 << 8) | 99,                           # STORE R2, 99
        (0x0B << 11) | (3 << 8) | 255,                          # LOADI R3, 255
        (0x0C << 11) | (1 << 5) | (2 << 2),                     # CMP R1, R2
        (0x0D << 11) | 0,                                       # JMP start (0)
        (0x0E << 11) | 19,                                      # BEQ target (19)
        (0x0F << 11) | 19,                                      # BNE target (19)
        (0x10 << 11) | 19,                                      # BC target (19)
        (0x11 << 11) | 19,                                      # BN target (19)
        (0x12 << 11) | (7 << 8) | (0 << 5),                     # MOV R7, R0
        (0x13 << 11),                                           # HALT
    ]
    assert machine == expected, f"Mismatch:\n got: {[hex(x) for x in machine]}\n exp: {[hex(x) for x in expected]}"


def test_inline_label_and_comments():
    src = [
        "loop: LOADI R1, 5 ; inline label and comment",
        "  BEQ loop ; branch back",
    ]
    machine, symbols = assemble_lines(src)
    assert symbols == {"loop": 0}
    assert machine == [(0x0B << 11) | (1 << 8) | 5, (0x0E << 11) | 0]


def test_error_cases():
    bad_cases = [
        (["LOADI R8, 1"], "invalid register"),
        (["LOADI R1, 256"], "immediate > 255"),
        (["LOADI R1, -1"], "negative immediate"),
        (["LOAD R1, 300"], "load addr > 255"),
        (["STORE R1, 300"], "store addr > 255"),
        (["JMP 256"], "jump target > 255"),
        (["BEQ missing_label"], "undefined label"),
        (["JZ 0"], "unsupported alias JZ"),
        (["JNZ 0"], "unsupported alias JNZ"),
        (["JC 0"], "unsupported alias JC"),
        (["JNC 0"], "unsupported alias JNC"),
        (["ADD R1, R2"], "too few operands"),
        (["NOP R1"], "unexpected operand"),
        (["FOO R1"], "unknown instruction"),
        (["dup:", "dup:", "NOP"], "duplicate label"),
    ]
    for lines, desc in bad_cases:
        try:
            assemble_lines(lines)
        except AssemblyError:
            continue
        raise AssertionError(f"Expected AssemblyError for {desc}: {lines}")


def test_cli_cwd_independence():
    with tempfile.TemporaryDirectory() as tmpdir:
        asm_path = os.path.join(tmpdir, "prog.asm")
        out_path = os.path.join(tmpdir, "out.mem")
        with open(asm_path, "w", encoding="utf-8") as f:
            f.write("LOADI R0, 7\nHALT\n")
        res = subprocess.run(
            [sys.executable, os.path.join(SCRIPT_DIR, "assembler.py"), asm_path, out_path, "--quiet"],
            cwd=tmpdir,
            capture_output=True,
            text=True,
        )
        assert res.returncode == 0, f"CLI failed: {res.stderr}"
        with open(out_path, "r", encoding="utf-8") as f:
            lines = [line.strip() for line in f if line.strip()]
        assert lines == ["5807", "9800"], f"Unexpected CLI output: {lines}"


def main():
    test_all_20_instructions()
    test_inline_label_and_comments()
    test_error_cases()
    test_cli_cwd_independence()
    print("ASSEMBLER TESTS: PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
