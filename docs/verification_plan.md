# MNX-8 Verification Plan & Coverage Report

## 1. Verification Strategy

MNX-8 uses a **three-tier self-checking verification environment** targeting the frozen multicycle RTL (`source/*.v`) without modifying any RTL interfaces:

1. **Unit-Level Testbenches (`tb/`):** Verify individual submodules (`alu_tb.v`, `register_file_tb.v`, `decoder_tb.v`, `control_unit_tb.v`) including all 7 FSM states and control enables.
2. **Directed System & Corner-Case Testbenches (`tb/`):** Execute assembled machine-code programs from ROM (`processor_tb.v`, `processor_full_tb.v`, `demo_programs_tb.v`, `corner_case_tb.v`) with cycle-level protocol monitors verifying legal FSM transitions, write-enable gating, PC exclusivity, HALT stability, and mid-execution reset.
3. **Reference-Model Co-Simulation (`verification/` + `tb/cosim_tb.v`):** Compares RTL execution against an independent Python ISA reference model (`verification/mnx8_ref_model.py`) across directed programs and reproducible seeded randomized programs (`verification/random_prog_gen.py`), checking all 8 registers, all 4 flags (`C, Z, N, V`), `PC`, `HALT`, and all 256 RAM bytes.

---

## 2. Test Matrix

| Suite / Test | Target | Checks |
|---|---|---|
| `assembler/test_assembler.py` | Two-pass Python assembler | All 20 instructions, labels, comments, range/syntax errors |
| `tb/alu_tb.v` | `alu` | All ALU ops, carry/overflow boundaries, zero/negative flags (28 checks) |
| `tb/register_file_tb.v` | `register_file` | Sync reset, `R0`–`R7` writes, 3 read ports, `write_enable` gating (17 checks) |
| `tb/decoder_tb.v` | `decoder` | R-type, I-type, J-type, `HALT` field extraction (4 checks) |
| `tb/control_unit_tb.v` | `control_unit` | 7-state FSM transitions, `ab_write`, all 20 opcodes, HALT, reset (206 checks) |
| `tb/processor_tb.v` | `processor_top` (`sample.asm`) | `LOADI`, `MOV`, `HALT`, PC freeze |
| `tb/processor_full_tb.v` | `processor_top` (`test_isa.asm`) | All 20 instructions, taken/not-taken branches, loop, RAM, flags, HALT, post-HALT & mid-execution reset |
| `tb/demo_programs_tb.v` | 6 `processor_top` instances | Addition, subtraction, RAM array sum, Fibonacci, factorial, branch/loop + reset (27 checks) |
| `tb/corner_case_tb.v` | `processor_top` (`corner_cases.asm`) | Boundary values, overflow, underflow, same src/dst, RAM `[0]`/`[255]`, RAW dependencies, cycle-level FSM protocol, HALT stability, mid-execution reset (20 checks) |
| `cosim_tb` (directed) | RTL vs. `mnx8_ref_model.py` | `test_isa.mem`, `corner_cases.mem`, `demo_fibonacci.mem`, `demo_factorial.mem` |
| `cosim_tb` (randomized) | RTL vs. `mnx8_ref_model.py` | Seeded random programs (default seeds `101, 202, 303, 404, 505`) |

---

## 3. Corner-Case Coverage

- **Data Boundaries:** `0x00`, `0x01`, `0x7F`, `0x80`, `0xFE`, `0xFF`
- **Arithmetic Flags:** Signed addition overflow (`0x7F + 0x01 -> 0x80`, `0x80 + 0x80 -> 0x00`), subtraction underflow (`0x00 - 0x01 -> 0xFF`), signed subtraction overflow (`0x80 - 0x01 -> 0x7F`), carry/zero/negative combinations
- **Register Aliasing:** Same source and destination (`ADD R1, R1, R1`, `SHL R1, R1`, `SHR R1, R1`, `MOV R1, R1`, `XOR R3, R3, R3`, `SUB R4, R4, R4`)
- **RAM Boundaries:** Lower (`0x00`) and upper (`0xFF`) 256-byte RAM addresses, back-to-back `STORE -> LOAD`
- **Control & Reset:** Back-to-back dependent instructions, taken and not-taken `BEQ`/`BNE`/`BC`/`BN`, unconditional `JMP`, HALT PC/state freeze, reset after HALT, and reset mid-execution

---

## 4. Known Coverage Gaps

1. **Backward/Cyclic Random Branches:** `random_prog_gen.py` generates forward-only branches to guarantee termination; cyclic loop coverage relies on `test_isa.asm`, `demo_fibonacci.asm`, `demo_factorial.asm`, and `demo_branch_loop.asm`.
2. **Code/Toggle Coverage Metrics:** Icarus Verilog `0.9.7` does not emit formal line/toggle/FSM coverage databases (`.cov`); coverage is tracked via the directed matrix and co-simulation.
3. **Physical Timing / Gate-Level Simulation:** No post-synthesis or post-route SDF timing simulation has been run.

---

## 5. Reproduction Instructions

Run the complete verification suite (default random seeds `101 202 303 404 505`):

```bash
python run_tests.py
```

Run with custom random seeds or retain all passing VCD waveforms:

```bash
python run_tests.py --seeds 11 22 33 44 55 --keep-vcd
```

On any failure, `run_tests.py` exits with code `1`, prints mismatch diagnostics, and preserves the `.vcd` waveform file in `output/` for inspection in GTKWave.
