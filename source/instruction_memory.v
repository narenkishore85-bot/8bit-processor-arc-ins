`timescale 1ns / 1ps

module instruction_memory
#(
    parameter MEM_DEPTH = 256,
    parameter MEM_FILE  = "mem/program.mem"
)
(
    input  wire        clk,
    input  wire [7:0]  address,
    output wire [15:0] instruction
);

    //========================================================
    // Instruction Memory
    //========================================================

    reg [15:0] memory [0:MEM_DEPTH-1];

    integer i;

    //========================================================
    // Initialize Memory
    //========================================================

    initial
    begin
`ifdef SYNTHESIS
        // Load program directly for synthesis ROM inference (avoids procedural zero-init $memwr conflict)
        $readmemh(MEM_FILE, memory);
`else
        // Clear memory for deterministic simulation of unused addresses
        for(i = 0; i < MEM_DEPTH; i = i + 1)
            memory[i] = 16'h0000;

        // Load program if available
        $readmemh(MEM_FILE, memory);
`endif
    end

    //========================================================
    // Instruction Fetch
    //========================================================

    assign instruction = memory[address];

endmodule