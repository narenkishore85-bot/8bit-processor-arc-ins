`timescale 1ns / 1ps

//======================================================================
// MNX-8 FPGA-Facing Top Module
//======================================================================
// Exposes only clock, active-high synchronous reset, and read-only
// debug observability ports for simulation, LEDs, 7-segment displays,
// or an Integrated Logic Analyzer (ILA).
//
// Board-specific constraints (pinouts, clock frequency/PLL, reset
// polarity/debouncing) must be added in a target-specific XDC/QSF/LPF
// file once an FPGA board is selected.
//======================================================================

module processor_top
#(
    parameter MEM_FILE = "mem/program.mem"
)
(
    input  wire        clk,
    input  wire        reset,
    input  wire [2:0]  dbg_reg_sel,
    output wire [7:0]  dbg_pc,
    output wire [15:0] dbg_instruction,
    output wire [7:0]  dbg_reg_val,
    output wire [3:0]  dbg_flags,
    output wire        dbg_halted,
    output wire [2:0]  dbg_state
);

    processor_core
    #(
        .MEM_FILE(MEM_FILE)
    )
    CPU
    (
        .clk(clk),
        .reset(reset),
        .dbg_reg_addr(dbg_reg_sel),
        .dbg_pc(dbg_pc),
        .dbg_instruction(dbg_instruction),
        .dbg_reg_data(dbg_reg_val),
        .dbg_flags(dbg_flags),
        .dbg_halted(dbg_halted),
        .dbg_state(dbg_state)
    );

endmodule
