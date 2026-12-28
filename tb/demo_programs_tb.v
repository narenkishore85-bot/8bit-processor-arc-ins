`timescale 1ns / 1ps

module demo_programs_tb;

    reg        clk;
    reg        reset;
    reg  [2:0] dbg_reg_sel;

    // Instance 1: Addition
    wire [7:0]  add_pc;
    wire [15:0] add_inst;
    wire [7:0]  add_reg;
    wire [3:0]  add_flags;
    wire        add_halted;

    // Instance 2: Subtraction
    wire [7:0]  sub_pc;
    wire [15:0] sub_inst;
    wire [7:0]  sub_reg;
    wire [3:0]  sub_flags;
    wire        sub_halted;

    // Instance 3: Array Summation
    wire [7:0]  arr_pc;
    wire [15:0] arr_inst;
    wire [7:0]  arr_reg;
    wire [3:0]  arr_flags;
    wire        arr_halted;

    // Instance 4: Fibonacci
    wire [7:0]  fib_pc;
    wire [15:0] fib_inst;
    wire [7:0]  fib_reg;
    wire [3:0]  fib_flags;
    wire        fib_halted;

    // Instance 5: Factorial
    wire [7:0]  fac_pc;
    wire [15:0] fac_inst;
    wire [7:0]  fac_reg;
    wire [3:0]  fac_flags;
    wire        fac_halted;

    // Instance 6: Branching & Loops
    wire [7:0]  brl_pc;
    wire [15:0] brl_inst;
    wire [7:0]  brl_reg;
    wire [3:0]  brl_flags;
    wire        brl_halted;

    processor_top #(.MEM_FILE("mem/demos/demo_add.mem")) DUT_ADD (
        .clk(clk), .reset(reset), .dbg_reg_sel(dbg_reg_sel),
        .dbg_pc(add_pc), .dbg_instruction(add_inst),
        .dbg_reg_val(add_reg), .dbg_flags(add_flags), .dbg_halted(add_halted)
    );

    processor_top #(.MEM_FILE("mem/demos/demo_sub.mem")) DUT_SUB (
        .clk(clk), .reset(reset), .dbg_reg_sel(dbg_reg_sel),
        .dbg_pc(sub_pc), .dbg_instruction(sub_inst),
        .dbg_reg_val(sub_reg), .dbg_flags(sub_flags), .dbg_halted(sub_halted)
    );

    processor_top #(.MEM_FILE("mem/demos/demo_array_sum.mem")) DUT_ARR (
        .clk(clk), .reset(reset), .dbg_reg_sel(dbg_reg_sel),
        .dbg_pc(arr_pc), .dbg_instruction(arr_inst),
        .dbg_reg_val(arr_reg), .dbg_flags(arr_flags), .dbg_halted(arr_halted)
    );

    processor_top #(.MEM_FILE("mem/demos/demo_fibonacci.mem")) DUT_FIB (
        .clk(clk), .reset(reset), .dbg_reg_sel(dbg_reg_sel),
        .dbg_pc(fib_pc), .dbg_instruction(fib_inst),
        .dbg_reg_val(fib_reg), .dbg_flags(fib_flags), .dbg_halted(fib_halted)
    );

    processor_top #(.MEM_FILE("mem/demos/demo_factorial.mem")) DUT_FAC (
        .clk(clk), .reset(reset), .dbg_reg_sel(dbg_reg_sel),
        .dbg_pc(fac_pc), .dbg_instruction(fac_inst),
        .dbg_reg_val(fac_reg), .dbg_flags(fac_flags), .dbg_halted(fac_halted)
    );

    processor_top #(.MEM_FILE("mem/demos/demo_branch_loop.mem")) DUT_BRL (
        .clk(clk), .reset(reset), .dbg_reg_sel(dbg_reg_sel),
        .dbg_pc(brl_pc), .dbg_instruction(brl_inst),
        .dbg_reg_val(brl_reg), .dbg_flags(brl_flags), .dbg_halted(brl_halted)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    integer cycle;
    integer errors = 0;
    integer tests_run = 0;

    task expect_eq;
        input [7:0] actual;
        input [7:0] expected;
        input [8*32-1:0] label;
        begin
            tests_run = tests_run + 1;
            if (actual !== expected)
            begin
                $display("FAIL [%0s]: got %0d (0x%02X), expected %0d (0x%02X)",
                    label, actual, actual, expected, expected);
                errors = errors + 1;
            end
        end
    endtask

    initial
    begin
        $dumpfile("output/demo_programs_tb.vcd");
        $dumpvars(0, demo_programs_tb);

        dbg_reg_sel = 3'd0;
        reset       = 1'b1;
        cycle       = 0;
        #20;
        reset       = 1'b0;

        while (!(add_halted && sub_halted && arr_halted &&
                 fib_halted && fac_halted && brl_halted) && cycle < 1000)
        begin
            @(posedge clk);
            #1;
            cycle = cycle + 1;
        end

        if (!(add_halted && sub_halted && arr_halted &&
              fib_halted && fac_halted && brl_halted))
        begin
            $display("FAIL [demo_programs_tb]: Timeout waiting for all demos to HALT (add=%b sub=%b arr=%b fib=%b fac=%b brl=%b)",
                add_halted, sub_halted, arr_halted, fib_halted, fac_halted, brl_halted);
            errors = errors + 1;
        end
        else
        begin
            // 1. Addition
            dbg_reg_sel = 3'd2; #1; expect_eq(add_reg, 8'd42, "ADD R2 (15+27)");
            dbg_reg_sel = 3'd5; #1; expect_eq(add_reg, 8'd44, "ADD R5 (200+100 mod 256)");
            expect_eq(DUT_ADD.CPU.DMEM.memory[0], 8'd42, "ADD Mem[0]");
            expect_eq(DUT_ADD.CPU.DMEM.memory[1], 8'd44, "ADD Mem[1]");
            expect_eq({7'b0, add_flags[3]}, 8'd1, "ADD Carry flag");

            // 2. Subtraction
            dbg_reg_sel = 3'd2; #1; expect_eq(sub_reg, 8'd32, "SUB R2 (50-18)");
            dbg_reg_sel = 3'd5; #1; expect_eq(sub_reg, 8'd251, "SUB R5 (10-15 mod 256)");
            expect_eq(DUT_SUB.CPU.DMEM.memory[0], 8'd32, "SUB Mem[0]");
            expect_eq(DUT_SUB.CPU.DMEM.memory[1], 8'd251, "SUB Mem[1]");
            expect_eq({7'b0, sub_flags[1]}, 8'd1, "SUB Negative flag");
            expect_eq({7'b0, sub_flags[3]}, 8'd0, "SUB Carry flag");

            // 3. Array Summation
            dbg_reg_sel = 3'd2; #1; expect_eq(arr_reg, 8'd150, "ARRAY_SUM R2");
            expect_eq(DUT_ARR.CPU.DMEM.memory[5], 8'd150, "ARRAY_SUM Mem[5]");

            // 4. Fibonacci (F(10) = 55, F(9) = 34)
            dbg_reg_sel = 3'd1; #1; expect_eq(fib_reg, 8'd55, "FIB R1 (F10)");
            dbg_reg_sel = 3'd0; #1; expect_eq(fib_reg, 8'd34, "FIB R0 (F9)");
            expect_eq(DUT_FIB.CPU.DMEM.memory[0], 8'd55, "FIB Mem[0]");
            expect_eq(DUT_FIB.CPU.DMEM.memory[1], 8'd34, "FIB Mem[1]");

            // 5. Factorial (5! = 120)
            dbg_reg_sel = 3'd0; #1; expect_eq(fac_reg, 8'd120, "FACTORIAL R0 (5!)");
            expect_eq(DUT_FAC.CPU.DMEM.memory[0], 8'd120, "FACTORIAL Mem[0]");

            // 6. Branching & Loops
            dbg_reg_sel = 3'd2; #1; expect_eq(brl_reg, 8'd15, "BRANCH_LOOP R2 (sum 1..5)");
            dbg_reg_sel = 3'd7; #1; expect_eq(brl_reg, 8'd1, "BRANCH_LOOP R7 (pass)");
            expect_eq(DUT_BRL.CPU.DMEM.memory[0], 8'd15, "BRANCH_LOOP Mem[0]");
            expect_eq(DUT_BRL.CPU.DMEM.memory[1], 8'd1, "BRANCH_LOOP Mem[1]");

            // 7. Reset recovery check on DUT_FAC
            reset = 1'b1;
            @(posedge clk);
            #1;
            reset = 1'b0;
            dbg_reg_sel = 3'd0; #1;
            expect_eq(fac_pc, 8'd0, "RESET PC=0");
            expect_eq(fac_reg, 8'd0, "RESET R0=0");
            expect_eq({4'b0, fac_flags}, 8'd0, "RESET Flags=0");
            expect_eq({7'b0, fac_halted}, 8'd0, "RESET Halted=0");
        end

        $display("demo_programs_tb (6 demos + reset): %0d/%0d checks passed in %0d cycles",
            tests_run - errors, tests_run, cycle);
        if (errors == 0)
            $display("RESULT: PASS");
        else
            $display("RESULT: FAIL");
        $finish;
    end

endmodule
