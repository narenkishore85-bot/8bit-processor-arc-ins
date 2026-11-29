`timescale 1ns / 1ps

`include "alu_ops.vh"

module alu_tb;

    reg  [7:0] A;
    reg  [7:0] B;
    reg  [3:0] ALU_Sel;

    wire [7:0] Result;
    wire       Carry;
    wire       Overflow;
    wire       Zero;
    wire       Negative;

    integer tests_run = 0;
    integer errors    = 0;

    alu DUT
    (
        .A(A),
        .B(B),
        .ALU_Sel(ALU_Sel),
        .Result(Result),
        .Carry(Carry),
        .Overflow(Overflow),
        .Zero(Zero),
        .Negative(Negative)
    );

    task check_alu;
        input [3:0] sel;
        input [7:0] a_in;
        input [7:0] b_in;
        input [7:0] exp_res;
        input       exp_c;
        input       exp_v;
        input       exp_z;
        input       exp_n;
        input [8*24-1:0] name;
        begin
            ALU_Sel = sel;
            A       = a_in;
            B       = b_in;
            #5;
            tests_run = tests_run + 1;
            if (Result !== exp_res || Carry !== exp_c || Overflow !== exp_v || Zero !== exp_z || Negative !== exp_n)
            begin
                $display("FAIL [%0s]: A=%h B=%h Sel=%b -> got Res=%h C=%b V=%b Z=%b N=%b, exp Res=%h C=%b V=%b Z=%b N=%b",
                    name, a_in, b_in, sel, Result, Carry, Overflow, Zero, Negative,
                    exp_res, exp_c, exp_v, exp_z, exp_n);
                errors = errors + 1;
            end
        end
    endtask

    initial
    begin
        // ADD: normal, zero, carry, signed overflow (+ + -> -), signed overflow (- + - -> +)
        check_alu(`ALU_ADD, 8'd25,  8'd10,  8'd35,  1'b0, 1'b0, 1'b0, 1'b0, "ADD normal");
        check_alu(`ALU_ADD, 8'd0,   8'd0,   8'd0,   1'b0, 1'b0, 1'b1, 1'b0, "ADD zero");
        check_alu(`ALU_ADD, 8'd255, 8'd1,   8'd0,   1'b1, 1'b0, 1'b1, 1'b0, "ADD carry+zero");
        check_alu(`ALU_ADD, 8'd127, 8'd1,   8'h80,  1'b0, 1'b1, 1'b0, 1'b1, "ADD ovf pos->neg");
        check_alu(`ALU_ADD, 8'h80,  8'hFF,  8'h7F,  1'b1, 1'b1, 1'b0, 1'b0, "ADD ovf neg->pos");

        // SUB: normal, equal, borrow, signed overflow
        check_alu(`ALU_SUB, 8'd25,  8'd10,  8'd15,  1'b1, 1'b0, 1'b0, 1'b0, "SUB normal");
        check_alu(`ALU_SUB, 8'd42,  8'd42,  8'd0,   1'b1, 1'b0, 1'b1, 1'b0, "SUB equal");
        check_alu(`ALU_SUB, 8'd0,   8'd1,   8'hFF,  1'b0, 1'b0, 1'b0, 1'b1, "SUB borrow");
        check_alu(`ALU_SUB, 8'h7F,  8'hFF,  8'h80,  1'b0, 1'b1, 1'b0, 1'b1, "SUB ovf pos-neg");
        check_alu(`ALU_SUB, 8'h80,  8'h01,  8'h7F,  1'b1, 1'b1, 1'b0, 1'b0, "SUB ovf neg-pos");

        // INC / DEC
        check_alu(`ALU_INC, 8'hFF,  8'd0,   8'h00,  1'b1, 1'b0, 1'b1, 1'b0, "INC wrap");
        check_alu(`ALU_DEC, 8'h00,  8'd0,   8'hFF,  1'b0, 1'b0, 1'b0, 1'b1, "DEC wrap");

        // Logic
        check_alu(`ALU_AND, 8'hAA,  8'h55,  8'h00,  1'b0, 1'b0, 1'b1, 1'b0, "AND zero");
        check_alu(`ALU_AND, 8'hF0,  8'h3C,  8'h30,  1'b0, 1'b0, 1'b0, 1'b0, "AND normal");
        check_alu(`ALU_OR,  8'hA0,  8'h05,  8'hA5,  1'b0, 1'b0, 1'b0, 1'b1, "OR neg");
        check_alu(`ALU_XOR, 8'hFF,  8'hFF,  8'h00,  1'b0, 1'b0, 1'b1, 1'b0, "XOR zero");
        check_alu(`ALU_NOT, 8'h0F,  8'h00,  8'hF0,  1'b0, 1'b0, 1'b0, 1'b1, "NOT neg");
        check_alu(`ALU_NOT, 8'hFF,  8'h00,  8'h00,  1'b0, 1'b0, 1'b1, 1'b0, "NOT zero");

        // Shift
        check_alu(`ALU_SHL, 8'b10010001, 8'd0, 8'b00100010, 1'b1, 1'b0, 1'b0, 1'b0, "SHL carry=1");
        check_alu(`ALU_SHL, 8'b01000000, 8'd0, 8'b10000000, 1'b0, 1'b0, 1'b0, 1'b1, "SHL neg=1");
        check_alu(`ALU_SHR, 8'b10010001, 8'd0, 8'b01001000, 1'b1, 1'b0, 1'b0, 1'b0, "SHR carry=1");
        check_alu(`ALU_SHR, 8'b00000001, 8'd0, 8'b00000000, 1'b1, 1'b0, 1'b1, 1'b0, "SHR zero+carry");

        // PASSA / PASSB
        check_alu(`ALU_PASSA, 8'd99, 8'd42, 8'd99, 1'b0, 1'b0, 1'b0, 1'b0, "PASSA");
        check_alu(`ALU_PASSB, 8'd99, 8'd42, 8'd42, 1'b0, 1'b0, 1'b0, 1'b0, "PASSB");

        // CMP
        check_alu(`ALU_CMP, 8'd25,  8'd25,  8'd0,   1'b1, 1'b0, 1'b1, 1'b0, "CMP equal");
        check_alu(`ALU_CMP, 8'd10,  8'd25,  8'd241, 1'b0, 1'b0, 1'b0, 1'b1, "CMP less");
        check_alu(`ALU_CMP, 8'd30,  8'd20,  8'd10,  1'b1, 1'b0, 1'b0, 1'b0, "CMP greater");

        // Default / unknown op
        check_alu(4'b1111,  8'hAA,  8'h55,  8'h00,  1'b0, 1'b0, 1'b1, 1'b0, "ALU default");

        $display("alu_tb: %0d/%0d checks passed", tests_run - errors, tests_run);
        if (errors == 0)
            $display("RESULT: PASS");
        else
            $display("RESULT: FAIL");
        $finish;
    end

endmodule
