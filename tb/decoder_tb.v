`timescale 1ns / 1ps

module decoder_tb;

    reg  [15:0] instruction;

    wire [4:0]  opcode;
    wire [2:0]  rd;
    wire [2:0]  rs1;
    wire [2:0]  rs2;
    wire [7:0]  immediate;
    wire [10:0] jump_addr;

    integer tests_run = 0;
    integer errors    = 0;

    decoder DUT
    (
        .instruction(instruction),
        .opcode(opcode),
        .rd(rd),
        .rs1(rs1),
        .rs2(rs2),
        .immediate(immediate),
        .jump_addr(jump_addr)
    );

    task check_dec;
        input [15:0] inst;
        input [4:0]  exp_op;
        input [2:0]  exp_rd;
        input [2:0]  exp_rs1;
        input [2:0]  exp_rs2;
        input [7:0]  exp_imm;
        input [10:0] exp_jmp;
        input [8*20-1:0] name;
        begin
            instruction = inst;
            #5;
            tests_run = tests_run + 1;
            if (opcode !== exp_op || rd !== exp_rd || rs1 !== exp_rs1 ||
                rs2 !== exp_rs2 || immediate !== exp_imm || jump_addr !== exp_jmp)
            begin
                $display("FAIL [%0s]: inst=%h -> op=%b rd=%d rs1=%d rs2=%d imm=%h jmp=%h",
                    name, inst, opcode, rd, rs1, rs2, immediate, jump_addr);
                errors = errors + 1;
            end
        end
    endtask

    initial
    begin
        // R-type: ADD R3, R5, R6 -> op=00001, rd=3, rs1=5, rs2=6, [1:0]=00 -> 16'b00001_011_101_110_00 = 16'h0BB8
        check_dec(16'h0BB8, 5'b00001, 3'd3, 3'd5, 3'd6, 8'hB8, 11'h3B8, "R-type ADD");

        // I-type: LOADI R1, 0x2A -> op=01011, rd=1, imm=0x2A -> 16'h592A
        check_dec(16'h592A, 5'b01011, 3'd1, 3'd1, 3'd2, 8'h2A, 11'h12A, "I-type LOADI");

        // J-type: JMP 0x0FF -> op=01101, addr=0x0FF -> 16'h68FF
        check_dec(16'h68FF, 5'b01101, 3'd0, 3'd7, 3'd7, 8'hFF, 11'h0FF, "J-type JMP");

        // HALT: op=10011 -> 16'h9800
        check_dec(16'h9800, 5'b10011, 3'd0, 3'd0, 3'd0, 8'h00, 11'h000, "HALT");

        $display("decoder_tb: %0d/%0d checks passed", tests_run - errors, tests_run);
        if (errors == 0)
            $display("RESULT: PASS");
        else
            $display("RESULT: FAIL");
        $finish;
    end

endmodule
