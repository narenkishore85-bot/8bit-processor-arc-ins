"""Independent Python reference model for the frozen MNX-8 ISA."""

from dataclasses import dataclass, field
from typing import List


OP_NOP   = 0x00
OP_ADD   = 0x01
OP_SUB   = 0x02
OP_AND   = 0x03
OP_OR    = 0x04
OP_XOR   = 0x05
OP_NOT   = 0x06
OP_SHL   = 0x07
OP_SHR   = 0x08
OP_LOAD  = 0x09
OP_STORE = 0x0A
OP_LDI   = 0x0B
OP_CMP   = 0x0C
OP_JMP   = 0x0D
OP_BEQ   = 0x0E
OP_BNE   = 0x0F
OP_BC    = 0x10
OP_BN    = 0x11
OP_MOV   = 0x12
OP_HALT  = 0x13


@dataclass
class RefState:
    regs: List[int] = field(default_factory=lambda: [0] * 8)
    ram: List[int] = field(default_factory=lambda: [0] * 256)
    pc: int = 0
    c: int = 0
    z: int = 0
    n: int = 0
    v: int = 0
    halted: bool = False
    instructions: int = 0
    cycles: int = 0

    @property
    def flags_nibble(self) -> int:
        return (self.c << 3) | (self.z << 2) | (self.n << 1) | self.v


def load_mem_file(path: str) -> List[int]:
    rom = [0] * 256
    with open(path, "r", encoding="utf-8") as fh:
        idx = 0
        for raw in fh:
            line = raw.strip()
            if not line:
                continue
            if idx >= 256:
                break
            rom[idx] = int(line, 16) & 0xFFFF
            idx += 1
    return rom


def run_program(rom: List[int], max_instructions: int = 1000) -> RefState:
    st = RefState()
    # Account for 1st transition from STATE_RESET -> STATE_FETCH after reset deasserts
    # In processor_top testbenches, reset=1 for #20 (2 posedges), then #1 after posedge:
    # Let's track pure architectural state + instruction count.
    while not st.halted and st.instructions < max_instructions:
        inst = rom[st.pc & 0xFF]
        opcode = (inst >> 11) & 0x1F
        rd = (inst >> 8) & 0x7
        rs1 = (inst >> 5) & 0x7
        rs2 = (inst >> 2) & 0x7
        imm = inst & 0xFF

        st.instructions += 1

        if opcode == OP_NOP:
            st.cycles += 2
            st.pc = (st.pc + 1) & 0xFF

        elif opcode == OP_HALT:
            st.cycles += 2
            st.halted = True

        elif opcode == OP_ADD:
            a, b = st.regs[rs1], st.regs[rs2]
            res = (a + b) & 0xFF
            st.c = 1 if (a + b) > 0xFF else 0
            st.v = 1 if (((~a & ~b & res) | (a & b & ~res)) & 0x80) else 0
            st.z = 1 if res == 0 else 0
            st.n = (res >> 7) & 1
            st.regs[rd] = res
            st.cycles += 4
            st.pc = (st.pc + 1) & 0xFF

        elif opcode in (OP_SUB, OP_CMP):
            a, b = st.regs[rs1], st.regs[rs2]
            res = (a - b) & 0xFF
            st.c = 1 if a >= b else 0
            st.v = 1 if (((a & ~b & ~res) | (~a & b & res)) & 0x80) else 0
            st.z = 1 if res == 0 else 0
            st.n = (res >> 7) & 1
            if opcode == OP_SUB:
                st.regs[rd] = res
                st.cycles += 4
            else:
                st.cycles += 3
            st.pc = (st.pc + 1) & 0xFF

        elif opcode in (OP_AND, OP_OR, OP_XOR, OP_NOT):
            a, b = st.regs[rs1], st.regs[rs2]
            if opcode == OP_AND:
                res = a & b
            elif opcode == OP_OR:
                res = a | b
            elif opcode == OP_XOR:
                res = a ^ b
            else:
                res = (~a) & 0xFF
            st.c = 0
            st.v = 0
            st.z = 1 if res == 0 else 0
            st.n = (res >> 7) & 1
            st.regs[rd] = res
            st.cycles += 4
            st.pc = (st.pc + 1) & 0xFF

        elif opcode == OP_SHL:
            a = st.regs[rs1]
            res = (a << 1) & 0xFF
            st.c = (a >> 7) & 1
            st.v = 0
            st.z = 1 if res == 0 else 0
            st.n = (res >> 7) & 1
            st.regs[rd] = res
            st.cycles += 4
            st.pc = (st.pc + 1) & 0xFF

        elif opcode == OP_SHR:
            a = st.regs[rs1]
            res = (a >> 1) & 0xFF
            st.c = a & 1
            st.v = 0
            st.z = 1 if res == 0 else 0
            st.n = (res >> 7) & 1
            st.regs[rd] = res
            st.cycles += 4
            st.pc = (st.pc + 1) & 0xFF

        elif opcode == OP_LDI:
            st.regs[rd] = imm
            st.cycles += 4
            st.pc = (st.pc + 1) & 0xFF

        elif opcode == OP_MOV:
            st.regs[rd] = st.regs[rs1]
            st.cycles += 4
            st.pc = (st.pc + 1) & 0xFF

        elif opcode == OP_LOAD:
            st.regs[rd] = st.ram[imm]
            st.cycles += 5
            st.pc = (st.pc + 1) & 0xFF

        elif opcode == OP_STORE:
            st.ram[imm] = st.regs[rd]
            st.cycles += 4
            st.pc = (st.pc + 1) & 0xFF

        elif opcode == OP_JMP:
            st.cycles += 3
            st.pc = imm

        elif opcode == OP_BEQ:
            st.cycles += 3
            st.pc = imm if st.z else ((st.pc + 1) & 0xFF)

        elif opcode == OP_BNE:
            st.cycles += 3
            st.pc = imm if (not st.z) else ((st.pc + 1) & 0xFF)

        elif opcode == OP_BC:
            st.cycles += 3
            st.pc = imm if st.c else ((st.pc + 1) & 0xFF)

        elif opcode == OP_BN:
            st.cycles += 3
            st.pc = imm if st.n else ((st.pc + 1) & 0xFF)

        else:
            st.cycles += 3
            st.pc = (st.pc + 1) & 0xFF

    return st
