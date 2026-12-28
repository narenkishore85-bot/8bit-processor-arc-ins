`timescale 1ns / 1ps

`include "opcodes.vh"
`include "alu_ops.vh"

module control_unit_tb;

    reg        clk;
    reg        reset;
    reg  [4:0] opcode;
    reg        zero;
    reg        carry;
    reg        negative;

    wire [2:0] state;
    wire       ir_write;
    wire       ab_write;
    wire       reg_write;
    wire       mem_write;
    wire       mem_read;
    wire       mdr_write;
    wire       alu_out_write;
    wire       mem_to_reg;
    wire       pc_load;
    wire       pc_enable;
    wire       flags_load;
    wire [3:0] alu_sel;
    wire       alu_src;
    wire       halted;

    localparam [2:0] S_RESET     = 3'd0;
    localparam [2:0] S_FETCH     = 3'd1;
    localparam [2:0] S_DECODE    = 3'd2;
    localparam [2:0] S_EXECUTE   = 3'd3;
    localparam [2:0] S_MEMORY    = 3'd4;
    localparam [2:0] S_WRITEBACK = 3'd5;
    localparam [2:0] S_HALTED    = 3'd6;

    integer tests_run = 0;
    integer errors    = 0;

    control_unit DUT
    (
        .clk(clk),
        .reset(reset),
        .opcode(opcode),
        .zero(zero),
        .carry(carry),
        .negative(negative),
        .state(state),
        .ir_write(ir_write),
        .ab_write(ab_write),
        .reg_write(reg_write),
        .mem_write(mem_write),
        .mem_read(mem_read),
        .mdr_write(mdr_write),
        .alu_out_write(alu_out_write),
        .mem_to_reg(mem_to_reg),
        .pc_load(pc_load),
        .pc_enable(pc_enable),
        .flags_load(flags_load),
        .alu_sel(alu_sel),
        .alu_src(alu_src),
        .halted(halted)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    task check_state;
        input [2:0] exp_state;
        input [8*24-1:0] label;
        begin
            tests_run = tests_run + 1;
            if (state !== exp_state)
            begin
                $display("FAIL [%0s]: state=%0d, expected %0d", label, state, exp_state);
                errors = errors + 1;
            end
        end
    endtask

    task check_bit;
        input actual;
        input expected;
        input [8*24-1:0] label;
        begin
            tests_run = tests_run + 1;
            if (actual !== expected)
            begin
                $display("FAIL [%0s]: got %b, expected %b", label, actual, expected);
                errors = errors + 1;
            end
        end
    endtask

    task step_clk;
        begin
            @(posedge clk);
            #1;
        end
    endtask

    task test_alu_4cycle;
        input [4:0] op;
        input [3:0] exp_asel;
        input       exp_asrc;
        input       exp_fl;
        input [8*16-1:0] name;
        begin
            opcode = op;
            check_state(S_FETCH, {name, "_FETCH"});
            check_bit(ir_write, 1'b1, {name, "_ir_wr"});
            step_clk();

            check_state(S_DECODE, {name, "_DECODE"});
            check_bit(ab_write, 1'b1, {name, "_ab_wr"});
            step_clk();

            check_state(S_EXECUTE, {name, "_EXEC"});
            check_bit(alu_out_write, 1'b1, {name, "_alu_wr"});
            check_bit(alu_src, exp_asrc, {name, "_asrc"});
            check_bit(flags_load, exp_fl, {name, "_fl"});
            tests_run = tests_run + 1;
            if (alu_sel !== exp_asel)
            begin
                $display("FAIL [%0s_asel]: got %b, expected %b", name, alu_sel, exp_asel);
                errors = errors + 1;
            end
            step_clk();

            check_state(S_WRITEBACK, {name, "_WB"});
            check_bit(reg_write, 1'b1, {name, "_rw"});
            check_bit(mem_to_reg, 1'b0, {name, "_m2r"});
            check_bit(pc_enable, 1'b1, {name, "_pce"});
            step_clk();
        end
    endtask

    task test_branch_3cycle;
        input [4:0] op;
        input       z_in;
        input       c_in;
        input       n_in;
        input       taken;
        input [8*16-1:0] name;
        begin
            opcode   = op;
            zero     = z_in;
            carry    = c_in;
            negative = n_in;
            check_state(S_FETCH, name);
            step_clk();
            check_state(S_DECODE, name);
            step_clk();
            check_state(S_EXECUTE, name);
            check_bit(pc_load, taken, {name, "_pcl"});
            check_bit(pc_enable, ~taken, {name, "_pce"});
            step_clk();
        end
    endtask

    initial
    begin
        reset    = 1'b1;
        opcode   = `OP_NOP;
        zero     = 1'b0;
        carry    = 1'b0;
        negative = 1'b0;
        step_clk();
        check_state(S_RESET, "RESET");

        reset = 1'b0;
        step_clk();

        // NOP (2 cycles)
        opcode = `OP_NOP;
        check_state(S_FETCH, "NOP_FETCH");
        step_clk();
        check_state(S_DECODE, "NOP_DECODE");
        check_bit(pc_enable, 1'b1, "NOP_pce");
        step_clk();

        // ALU / LDI / MOV (4 cycles each)
        test_alu_4cycle(`OP_ADD, `ALU_ADD,   1'b0, 1'b1, "ADD");
        test_alu_4cycle(`OP_SUB, `ALU_SUB,   1'b0, 1'b1, "SUB");
        test_alu_4cycle(`OP_AND, `ALU_AND,   1'b0, 1'b1, "AND");
        test_alu_4cycle(`OP_OR,  `ALU_OR,    1'b0, 1'b1, "OR");
        test_alu_4cycle(`OP_XOR, `ALU_XOR,   1'b0, 1'b1, "XOR");
        test_alu_4cycle(`OP_NOT, `ALU_NOT,   1'b0, 1'b1, "NOT");
        test_alu_4cycle(`OP_SHL, `ALU_SHL,   1'b0, 1'b1, "SHL");
        test_alu_4cycle(`OP_SHR, `ALU_SHR,   1'b0, 1'b1, "SHR");
        test_alu_4cycle(`OP_LDI, `ALU_PASSB, 1'b1, 1'b0, "LOADI");
        test_alu_4cycle(`OP_MOV, `ALU_PASSA, 1'b0, 1'b0, "MOV");

        // CMP (3 cycles)
        opcode = `OP_CMP;
        check_state(S_FETCH, "CMP_FETCH");
        step_clk();
        check_state(S_DECODE, "CMP_DECODE");
        step_clk();
        check_state(S_EXECUTE, "CMP_EXEC");
        check_bit(flags_load, 1'b1, "CMP_fl");
        check_bit(pc_enable, 1'b1, "CMP_pce");
        step_clk();

        // LOAD (5 cycles)
        opcode = `OP_LOAD;
        check_state(S_FETCH, "LOAD_FETCH");
        step_clk();
        check_state(S_DECODE, "LOAD_DECODE");
        step_clk();
        check_state(S_EXECUTE, "LOAD_EXEC");
        step_clk();
        check_state(S_MEMORY, "LOAD_MEM");
        check_bit(mem_read, 1'b1, "LOAD_mr");
        check_bit(mdr_write, 1'b1, "LOAD_mdr");
        step_clk();
        check_state(S_WRITEBACK, "LOAD_WB");
        check_bit(reg_write, 1'b1, "LOAD_rw");
        check_bit(mem_to_reg, 1'b1, "LOAD_m2r");
        check_bit(pc_enable, 1'b1, "LOAD_pce");
        step_clk();

        // STORE (4 cycles)
        opcode = `OP_STORE;
        check_state(S_FETCH, "STORE_FETCH");
        step_clk();
        check_state(S_DECODE, "STORE_DECODE");
        step_clk();
        check_state(S_EXECUTE, "STORE_EXEC");
        step_clk();
        check_state(S_MEMORY, "STORE_MEM");
        check_bit(mem_write, 1'b1, "STORE_mw");
        check_bit(pc_enable, 1'b1, "STORE_pce");
        step_clk();

        // Branches & Jumps (3 cycles)
        test_branch_3cycle(`OP_JMP, 0, 0, 0, 1'b1, "JMP");
        test_branch_3cycle(`OP_BEQ, 1, 0, 0, 1'b1, "BEQ_T");
        test_branch_3cycle(`OP_BEQ, 0, 1, 1, 1'b0, "BEQ_NT");
        test_branch_3cycle(`OP_BNE, 0, 0, 0, 1'b1, "BNE_T");
        test_branch_3cycle(`OP_BNE, 1, 0, 0, 1'b0, "BNE_NT");
        test_branch_3cycle(`OP_BC,  0, 1, 0, 1'b1, "BC_T");
        test_branch_3cycle(`OP_BC,  0, 0, 0, 1'b0, "BC_NT");
        test_branch_3cycle(`OP_BN,  0, 0, 1, 1'b1, "BN_T");
        test_branch_3cycle(`OP_BN,  0, 0, 0, 1'b0, "BN_NT");

        // HALT (2 cycles -> HALTED, stays HALTED)
        opcode = `OP_HALT;
        check_state(S_FETCH, "HALT_FETCH");
        step_clk();
        check_state(S_DECODE, "HALT_DECODE");
        step_clk();
        check_state(S_HALTED, "HALTED_1");
        check_bit(halted, 1'b1, "HALTED_flag");
        step_clk();
        check_state(S_HALTED, "HALTED_2");

        // Reset from HALTED
        reset = 1'b1;
        step_clk();
        check_state(S_RESET, "RESET_FROM_HALT");

        $display("control_unit_tb: %0d/%0d checks passed", tests_run - errors, tests_run);
        if (errors == 0)
            $display("RESULT: PASS");
        else
            $display("RESULT: FAIL");
        $finish;
    end

endmodule
