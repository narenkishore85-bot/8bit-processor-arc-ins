`timescale 1ns / 1ps

`include "opcodes.vh"
`include "alu_ops.vh"

module control_unit_tb;

    reg  [4:0] opcode;
    reg        zero;
    reg        carry;
    reg        negative;

    wire       reg_write;
    wire       mem_write;
    wire       mem_read;
    wire       pc_load;
    wire       pc_enable;
    wire       flags_load;
    wire [3:0] alu_sel;
    wire       alu_src;

    integer tests_run = 0;
    integer errors    = 0;

    control_unit DUT
    (
        .opcode(opcode),
        .zero(zero),
        .carry(carry),
        .negative(negative),
        .reg_write(reg_write),
        .mem_write(mem_write),
        .mem_read(mem_read),
        .pc_load(pc_load),
        .pc_enable(pc_enable),
        .flags_load(flags_load),
        .alu_sel(alu_sel),
        .alu_src(alu_src)
    );

    task check_ctrl;
        input [4:0] op;
        input       z_in;
        input       c_in;
        input       n_in;
        input       exp_rw;
        input       exp_mw;
        input       exp_mr;
        input       exp_pcl;
        input       exp_pce;
        input       exp_fl;
        input [3:0] exp_asel;
        input       exp_asrc;
        input [8*24-1:0] name;
        begin
            opcode   = op;
            zero     = z_in;
            carry    = c_in;
            negative = n_in;
            #5;
            tests_run = tests_run + 1;
            if (reg_write  !== exp_rw   ||
                mem_write  !== exp_mw   ||
                mem_read   !== exp_mr   ||
                pc_load    !== exp_pcl  ||
                pc_enable  !== exp_pce  ||
                flags_load !== exp_fl   ||
                alu_sel    !== exp_asel ||
                alu_src    !== exp_asrc)
            begin
                $display("FAIL [%0s]: rw=%b mw=%b mr=%b pcl=%b pce=%b fl=%b asel=%b asrc=%b (exp %b %b %b %b %b %b %b %b)",
                    name, reg_write, mem_write, mem_read, pc_load, pc_enable, flags_load, alu_sel, alu_src,
                    exp_rw, exp_mw, exp_mr, exp_pcl, exp_pce, exp_fl, exp_asel, exp_asrc);
                errors = errors + 1;
            end
        end
    endtask

    initial
    begin
        //             op         z  c  n  rw mw mr pcl pce fl  asel         asrc
        check_ctrl(`OP_NOP,   0, 0, 0, 0, 0, 0, 0,  1,  0, `ALU_ADD,   0, "NOP");
        check_ctrl(`OP_ADD,   0, 0, 0, 1, 0, 0, 0,  1,  1, `ALU_ADD,   0, "ADD");
        check_ctrl(`OP_SUB,   0, 0, 0, 1, 0, 0, 0,  1,  1, `ALU_SUB,   0, "SUB");
        check_ctrl(`OP_AND,   0, 0, 0, 1, 0, 0, 0,  1,  1, `ALU_AND,   0, "AND");
        check_ctrl(`OP_OR,    0, 0, 0, 1, 0, 0, 0,  1,  1, `ALU_OR,    0, "OR");
        check_ctrl(`OP_XOR,   0, 0, 0, 1, 0, 0, 0,  1,  1, `ALU_XOR,   0, "XOR");
        check_ctrl(`OP_NOT,   0, 0, 0, 1, 0, 0, 0,  1,  1, `ALU_NOT,   0, "NOT");
        check_ctrl(`OP_SHL,   0, 0, 0, 1, 0, 0, 0,  1,  1, `ALU_SHL,   0, "SHL");
        check_ctrl(`OP_SHR,   0, 0, 0, 1, 0, 0, 0,  1,  1, `ALU_SHR,   0, "SHR");
        check_ctrl(`OP_LOAD,  0, 0, 0, 1, 0, 1, 0,  1,  0, `ALU_PASSB, 1, "LOAD");
        check_ctrl(`OP_STORE, 0, 0, 0, 0, 1, 0, 0,  1,  0, `ALU_ADD,   0, "STORE");
        check_ctrl(`OP_LDI,   0, 0, 0, 1, 0, 0, 0,  1,  0, `ALU_PASSB, 1, "LOADI");
        check_ctrl(`OP_CMP,   0, 0, 0, 0, 0, 0, 0,  1,  1, `ALU_CMP,   0, "CMP");
        check_ctrl(`OP_JMP,   0, 0, 0, 0, 0, 0, 1,  0,  0, `ALU_ADD,   0, "JMP");
        check_ctrl(`OP_BEQ,   1, 0, 0, 0, 0, 0, 1,  0,  0, `ALU_ADD,   0, "BEQ taken");
        check_ctrl(`OP_BEQ,   0, 1, 1, 0, 0, 0, 0,  1,  0, `ALU_ADD,   0, "BEQ not taken");
        check_ctrl(`OP_BNE,   0, 0, 0, 0, 0, 0, 1,  0,  0, `ALU_ADD,   0, "BNE taken");
        check_ctrl(`OP_BNE,   1, 0, 0, 0, 0, 0, 0,  1,  0, `ALU_ADD,   0, "BNE not taken");
        check_ctrl(`OP_BC,    0, 1, 0, 0, 0, 0, 1,  0,  0, `ALU_ADD,   0, "BC taken");
        check_ctrl(`OP_BC,    1, 0, 1, 0, 0, 0, 0,  1,  0, `ALU_ADD,   0, "BC not taken");
        check_ctrl(`OP_BN,    0, 0, 1, 0, 0, 0, 1,  0,  0, `ALU_ADD,   0, "BN taken");
        check_ctrl(`OP_BN,    1, 1, 0, 0, 0, 0, 0,  1,  0, `ALU_ADD,   0, "BN not taken");
        check_ctrl(`OP_MOV,   0, 0, 0, 1, 0, 0, 0,  1,  0, `ALU_PASSA, 0, "MOV");
        check_ctrl(`OP_HALT,  0, 0, 0, 0, 0, 0, 0,  0,  0, `ALU_ADD,   0, "HALT");
        check_ctrl(5'h14,     1, 1, 1, 0, 0, 0, 0,  1,  0, `ALU_ADD,   0, "RESERVED 0x14");
        check_ctrl(5'h1F,     1, 1, 1, 0, 0, 0, 0,  1,  0, `ALU_ADD,   0, "RESERVED 0x1F");

        $display("control_unit_tb: %0d/%0d checks passed", tests_run - errors, tests_run);
        if (errors == 0)
            $display("RESULT: PASS");
        else
            $display("RESULT: FAIL");
        $finish;
    end

endmodule
