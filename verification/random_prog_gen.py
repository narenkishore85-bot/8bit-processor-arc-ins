"""Reproducible randomized MNX-8 assembly program generator."""

import random
from typing import List


BOUNDARY_VALS = [0x00, 0x01, 0x7F, 0x80, 0xFE, 0xFF]


def _pick_val(rng: random.Random) -> int:
    if rng.random() < 0.4:
        return rng.choice(BOUNDARY_VALS)
    return rng.randint(0, 255)


def generate_program(seed: int, body_len: int = 32) -> List[str]:
    """Generate a guaranteed-terminating randomized MNX-8 assembly program."""
    rng = random.Random(seed)
    lines: List[str] = [f"; Randomized MNX-8 program (seed={seed})"]

    # Seed all 8 registers with a mix of boundary and random values
    for r in range(8):
        lines.append(f"    LOADI R{r}, {_pick_val(rng)}")

    # Emit randomized instruction body with forward-only branches
    pending_labels = {}
    for idx in range(body_len):
        if idx in pending_labels:
            lines.append(f"{pending_labels.pop(idx)}:")

        op = rng.choice([
            "NOP", "ADD", "SUB", "AND", "OR", "XOR", "NOT",
            "SHL", "SHR", "LOADI", "MOV", "CMP", "STORE", "LOAD",
            "JMP", "BEQ", "BNE", "BC", "BN",
        ])
        rd = rng.randint(0, 7)
        rs1 = rng.randint(0, 7)
        rs2 = rng.randint(0, 7)
        addr = rng.choice([0, 1, 2, 127, 128, 254, 255, rng.randint(0, 255)])

        if op == "NOP":
            lines.append("    NOP")
        elif op in ("ADD", "SUB", "AND", "OR", "XOR"):
            lines.append(f"    {op} R{rd}, R{rs1}, R{rs2}")
        elif op in ("NOT", "SHL", "SHR", "MOV"):
            lines.append(f"    {op} R{rd}, R{rs1}")
        elif op == "CMP":
            lines.append(f"    CMP R{rs1}, R{rs2}")
        elif op == "LOADI":
            lines.append(f"    LOADI R{rd}, {_pick_val(rng)}")
        elif op in ("STORE", "LOAD"):
            lines.append(f"    {op} R{rd}, {addr}")
        else:
            # Forward-only branch/jump by 1..4 instructions to guarantee termination
            target_idx = min(body_len, idx + rng.randint(1, 4))
            lbl = pending_labels.get(target_idx)
            if lbl is None:
                lbl = f"L_{seed}_{target_idx}"
                pending_labels[target_idx] = lbl
            lines.append(f"    {op} {lbl}")

    if body_len in pending_labels:
        lines.append(f"{pending_labels.pop(body_len)}:")

    lines.append("    HALT")
    return lines
