# MNX-8 FPGA Preparation & Integration Guide

## 1. Current FPGA Readiness

The RTL has been structured for FPGA synthesis without inventing board-specific pinouts or constraints:

- **Top/Core Separation:** `source/processor_top.v` wraps `source/processor_core.v` with board-agnostic clock, active-high reset, and debug observability ports.
- **Debug Interface on `processor_top`:**
  - `clk` (input): system clock
  - `reset` (input): synchronous active-high reset
  - `dbg_reg_sel[2:0]` (input): selects which register (`R0`–`R7`) is exposed on `dbg_reg_val`
  - `dbg_pc[7:0]` (output): current program counter
  - `dbg_instruction[15:0]` (output): current fetched instruction word
  - `dbg_reg_val[7:0]` (output): combinational read of selected register
  - `dbg_flags[3:0]` (output): `{carry, zero, negative, overflow}`
  - `dbg_halted` (output): high when the control FSM is in `STATE_HALTED`
  - `dbg_state[2:0]` (output): current multicycle FSM state (`0=RESET` .. `6=HALTED`)
- **Memory Initialization:** `instruction_memory` uses `$readmemh(MEM_FILE, memory)` inside an `initial` block, which is supported for ROM/BRAM initialization by Vivado, Quartus, and Yosys. `data_memory` initializes to `0x00` and infers distributed RAM (async read, sync write).
- **Synthesizable RTL:** No simulation-only `$display`, `#delay`, or non-synthesizable constructs exist in `source/*.v`. Empty placeholder files have been removed, and all RTL compiles cleanly with `iverilog -Wall`.

---

## 2. What Is Still Needed for a Physical FPGA Bitstream

No FPGA board has been selected yet. Before generating a bitstream and programming hardware, the following board-specific items are required:

1. **Target FPGA Device & Board Selection:** Exact part number (e.g., Xilinx Artix-7 `xc7a35tcpg236-1`, Lattice iCE40, or Intel Cyclone).
2. **Constraint File (`.xdc`, `.qsf`, or `.lpf`):**
   - Pin assignments (`PACKAGE_PIN` / `IOSTANDARD`) for `clk`, `reset`, `dbg_reg_sel[2:0]`, and debug outputs (`dbg_pc`, `dbg_reg_val`, `dbg_flags`, `dbg_halted` mapped to LEDs, 7-segment displays, or ILA).
   - Clock period constraint (`create_clock`) matching the board oscillator.
3. **Clock Conditioning & Reset Polarity:**
   - Optional PLL/MMCM or clock divider if a slower human-observable clock is desired for LED stepping.
   - Reset button polarity inversion (if the board button is active-low) and input synchronizer/debouncer for pushbuttons/switches.
4. **Synthesis, Place-and-Route, and Timing Closure:** Run vendor synthesis/implementation, verify zero timing violations, and check resource utilization.
5. **Physical Board Validation:** Program the bitstream onto hardware and verify execution on the physical board.
