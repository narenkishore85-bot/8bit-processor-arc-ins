from opcode_table import OPCODES, REGISTERS


class AssemblyError(Exception):
    """Raised when an assembly source line cannot be encoded."""


def opcode(inst):
    key = inst.upper()
    if key not in OPCODES:
        raise AssemblyError(f"Unknown instruction '{inst}'")
    return OPCODES[key]


def reg_number(reg):
    key = reg.upper()
    if key not in REGISTERS:
        raise AssemblyError(f"Invalid register '{reg}' (expected R0-R7)")
    return REGISTERS[key]


def check_u8(value, kind="value"):
    if not isinstance(value, int) or value < 0 or value > 255:
        raise AssemblyError(f"{kind} out of 8-bit range (0-255): {value}")
    return value


# ==========================================
# Arithmetic
# ==========================================

def encode_add(rd, rs1, rs2):
    return (opcode("ADD") << 11) | (reg_number(rd) << 8) | (reg_number(rs1) << 5) | (reg_number(rs2) << 2)


def encode_sub(rd, rs1, rs2):
    return (opcode("SUB") << 11) | (reg_number(rd) << 8) | (reg_number(rs1) << 5) | (reg_number(rs2) << 2)


# ==========================================
# Logic
# ==========================================

def encode_and(rd, rs1, rs2):
    return (opcode("AND") << 11) | (reg_number(rd) << 8) | (reg_number(rs1) << 5) | (reg_number(rs2) << 2)


def encode_or(rd, rs1, rs2):
    return (opcode("OR") << 11) | (reg_number(rd) << 8) | (reg_number(rs1) << 5) | (reg_number(rs2) << 2)


def encode_xor(rd, rs1, rs2):
    return (opcode("XOR") << 11) | (reg_number(rd) << 8) | (reg_number(rs1) << 5) | (reg_number(rs2) << 2)


def encode_not(rd, rs):
    return (opcode("NOT") << 11) | (reg_number(rd) << 8) | (reg_number(rs) << 5)


# ==========================================
# Shift
# ==========================================

def encode_shl(rd, rs):
    return (opcode("SHL") << 11) | (reg_number(rd) << 8) | (reg_number(rs) << 5)


def encode_shr(rd, rs):
    return (opcode("SHR") << 11) | (reg_number(rd) << 8) | (reg_number(rs) << 5)


# ==========================================
# Memory & Immediate
# ==========================================

def encode_load(rd, addr):
    return (opcode("LOAD") << 11) | (reg_number(rd) << 8) | check_u8(addr, "Memory address")


def encode_store(rs, addr):
    return (opcode("STORE") << 11) | (reg_number(rs) << 8) | check_u8(addr, "Memory address")


def encode_loadi(rd, imm):
    return (opcode("LOADI") << 11) | (reg_number(rd) << 8) | check_u8(imm, "Immediate")


# ==========================================
# Compare & Move
# ==========================================

def encode_cmp(rs1, rs2):
    return (opcode("CMP") << 11) | (reg_number(rs1) << 5) | (reg_number(rs2) << 2)


def encode_mov(rd, rs):
    return (opcode("MOV") << 11) | (reg_number(rd) << 8) | (reg_number(rs) << 5)


# ==========================================
# Jump & Branch
# ==========================================

def encode_jmp(addr):
    return (opcode("JMP") << 11) | check_u8(addr, "Jump target")


def encode_beq(addr):
    return (opcode("BEQ") << 11) | check_u8(addr, "Branch target")


def encode_bne(addr):
    return (opcode("BNE") << 11) | check_u8(addr, "Branch target")


def encode_bc(addr):
    return (opcode("BC") << 11) | check_u8(addr, "Branch target")


def encode_bn(addr):
    return (opcode("BN") << 11) | check_u8(addr, "Branch target")


# ==========================================
# Misc
# ==========================================

def encode_nop():
    return opcode("NOP") << 11


def encode_halt():
    return opcode("HALT") << 11
