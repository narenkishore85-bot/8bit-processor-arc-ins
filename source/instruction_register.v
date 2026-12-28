`timescale 1ns / 1ps

module instruction_register
(
    input  wire        clk,
    input  wire        reset,
    input  wire        ir_write,
    input  wire [15:0] next_instruction,
    output reg  [15:0] instruction
);

    always @(posedge clk)
    begin
        if (reset)
        begin
            instruction <= 16'h0000;
        end
        else if (ir_write)
        begin
            instruction <= next_instruction;
        end
    end

endmodule
