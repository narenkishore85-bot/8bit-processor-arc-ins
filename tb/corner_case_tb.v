`timescale 1ns / 1ps

`include "opcodes.vh"

module corner_case_tb;

    reg        clk;
    reg        reset;
    reg  [2:0] dbg_reg_sel;

    wire [7:0]  dbg_pc;
    wire [15:0] dbg_instruction;
    wire [7:0]  dbg_reg_val;
    wire [3:0]  dbg_flags;
    wire        dbg_halted;
    wire [2:0]  dbg_state;

    localparam [2:0] S_RESET     = 3'd0;
    localparam [2:0] S_FETCH     = 3'd1;
    localparam [2:0] S_DECODE    = 3'd2;
    localparam [2:0] S_EXECUTE   = 3'd3;
    localparam [2:0] S_MEMORY    = 3'd4;
    localparam [2:0] S_WRITEBACK = 3'd5;
    localparam [2:0] S_HALTED    = 3'd6;

    integer cycle;
    integer tests_run = 0;
    integer errors    = 0;

    reg [2:0] prev_state;
    reg       monitor_active;

    processor_top
    #(
        .MEM_FILE("mem/corner_cases.mem")
    )
    DUT
    (
        .clk(clk),
        .reset(reset),
        .dbg_reg_sel(dbg_reg_sel),
        .dbg_pc(dbg_pc),
        .dbg_instruction(dbg_instruction),
        .dbg_reg_val(dbg_reg_val),
        .dbg_flags(dbg_flags),
        .dbg_halted(dbg_halted),
        .dbg_state(dbg_state)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    //========================================================
    // Cycle-Level FSM & Control Protocol Checker
    //========================================================
    always @(posedge clk)
    begin
        if (monitor_active)
        begin
            // Check control enable invariants in current state before edge
            if (!reset)
            begin
                if (DUT.CPU.CONTROL.reg_write && dbg_state !== S_WRITEBACK)
                begin
                    $display("FAIL [PROTOCOL]: reg_write asserted in state %0d", dbg_state);
                    errors = errors + 1;
                end
                if (DUT.CPU.CONTROL.mem_write && dbg_state !== S_MEMORY)
                begin
                    $display("FAIL [PROTOCOL]: mem_write asserted in state %0d", dbg_state);
                    errors = errors + 1;
                end
                if (DUT.CPU.CONTROL.ir_write && dbg_state !== S_FETCH)
                begin
                    $display("FAIL [PROTOCOL]: ir_write asserted in state %0d", dbg_state);
                    errors = errors + 1;
                end
                if (DUT.CPU.CONTROL.flags_load && dbg_state !== S_EXECUTE)
                begin
                    $display("FAIL [PROTOCOL]: flags_load asserted in state %0d", dbg_state);
                    errors = errors + 1;
                end
                if (DUT.CPU.CONTROL.pc_load && DUT.CPU.CONTROL.pc_enable)
                begin
                    $display("FAIL [PROTOCOL]: pc_load and pc_enable asserted simultaneously");
                    errors = errors + 1;
                end
                if (dbg_state === S_HALTED &&
                    (DUT.CPU.CONTROL.reg_write || DUT.CPU.CONTROL.mem_write ||
                     DUT.CPU.CONTROL.pc_load   || DUT.CPU.CONTROL.pc_enable ||
                     DUT.CPU.CONTROL.ir_write  || DUT.CPU.CONTROL.flags_load))
                begin
                    $display("FAIL [PROTOCOL]: write/PC enable active in STATE_HALTED");
                    errors = errors + 1;
                end
            end

            prev_state <= dbg_state;
            #1;
            if (!reset)
            begin
                case (prev_state)
                    S_RESET:
                        if (dbg_state !== S_FETCH) begin
                            $display("FAIL [FSM]: illegal RESET -> %0d", dbg_state);
                            errors = errors + 1;
                        end
                    S_FETCH:
                        if (dbg_state !== S_DECODE) begin
                            $display("FAIL [FSM]: illegal FETCH -> %0d", dbg_state);
                            errors = errors + 1;
                        end
                    S_DECODE:
                        if (dbg_state !== S_HALTED && dbg_state !== S_FETCH && dbg_state !== S_EXECUTE) begin
                            $display("FAIL [FSM]: illegal DECODE -> %0d", dbg_state);
                            errors = errors + 1;
                        end
                    S_EXECUTE:
                        if (dbg_state !== S_WRITEBACK && dbg_state !== S_MEMORY && dbg_state !== S_FETCH) begin
                            $display("FAIL [FSM]: illegal EXECUTE -> %0d", dbg_state);
                            errors = errors + 1;
                        end
                    S_MEMORY:
                        if (dbg_state !== S_WRITEBACK && dbg_state !== S_FETCH) begin
                            $display("FAIL [FSM]: illegal MEMORY -> %0d", dbg_state);
                            errors = errors + 1;
                        end
                    S_WRITEBACK:
                        if (dbg_state !== S_FETCH) begin
                            $display("FAIL [FSM]: illegal WRITEBACK -> %0d", dbg_state);
                            errors = errors + 1;
                        end
                    S_HALTED:
                        if (dbg_state !== S_HALTED) begin
                            $display("FAIL [FSM]: illegal HALTED -> %0d", dbg_state);
                            errors = errors + 1;
                        end
                endcase
            end
        end
    end

    task check_eq8;
        input [7:0] actual;
        input [7:0] expected;
        input [8*28-1:0] label;
        begin
            tests_run = tests_run + 1;
            if (actual !== expected)
            begin
                $display("FAIL [%0s]: got 0x%02X (%0d), expected 0x%02X (%0d)",
                    label, actual, actual, expected, expected);
                errors = errors + 1;
            end
        end
    endtask

    initial
    begin
        $dumpfile("output/corner_case_tb.vcd");
        $dumpvars(0, corner_case_tb);

        monitor_active = 1'b0;
        dbg_reg_sel    = 3'd0;
        reset          = 1'b1;
        cycle          = 0;
        #20;
        reset          = 1'b0;
        prev_state     = dbg_state;
        monitor_active = 1'b1;

        while (!dbg_halted && cycle < 400)
        begin
            @(posedge clk);
            #2;
            cycle = cycle + 1;
        end

        if (!dbg_halted)
        begin
            $display("FAIL [corner_case_tb]: Timeout waiting for HALT");
            errors = errors + 1;
        end
        else
        begin
            // Verify registers
            dbg_reg_sel = 3'd0; #1; check_eq8(dbg_reg_val, 8'hFF, "R0 (Mem[255])");
            dbg_reg_sel = 3'd1; #1; check_eq8(dbg_reg_val, 8'd84, "R1 (same src/dst)");
            dbg_reg_sel = 3'd2; #1; check_eq8(dbg_reg_val, 8'd84, "R2 (LOAD Mem[1])");
            dbg_reg_sel = 3'd3; #1; check_eq8(dbg_reg_val, 8'h00, "R3 (XOR self)");
            dbg_reg_sel = 3'd4; #1; check_eq8(dbg_reg_val, 8'h00, "R4 (SUB self)");
            dbg_reg_sel = 3'd5; #1; check_eq8(dbg_reg_val, 8'hFF, "R5 (0xFE+0x01)");
            dbg_reg_sel = 3'd6; #1; check_eq8(dbg_reg_val, 8'hFF, "R6 (0x00-0x01)");
            dbg_reg_sel = 3'd7; #1; check_eq8(dbg_reg_val, 8'h7F, "R7 (0x80-0x01)");

            // Verify RAM boundaries
            check_eq8(DUT.CPU.DMEM.memory[0],   8'h80, "Mem[0] (0x7F+0x01)");
            check_eq8(DUT.CPU.DMEM.memory[1],   8'd84, "Mem[1] (dep store)");
            check_eq8(DUT.CPU.DMEM.memory[255], 8'hFF, "Mem[255] (0xFF)");

            // Verify Flags from final SUB R4, R4, R4 -> C=1, Z=1, N=0, V=0
            check_eq8({4'b0, dbg_flags}, 8'b0000_1100, "Flags (C=1,Z=1,N=0,V=0)");

            // Verify HALT stability for 5 cycles
            begin : halt_stab
                reg [7:0] h_pc;
                h_pc = dbg_pc;
                repeat (5)
                begin
                    @(posedge clk);
                    #2;
                    tests_run = tests_run + 1;
                    if (!dbg_halted || dbg_pc !== h_pc || dbg_state !== S_HALTED)
                    begin
                        $display("FAIL [HALT_STAB]: pc=%0d state=%0d halted=%b",
                            dbg_pc, dbg_state, dbg_halted);
                        errors = errors + 1;
                    end
                end
            end

            // Verify Reset during execution (run 15 cycles, then assert reset)
            reset = 1'b1;
            @(posedge clk); #2;
            reset = 1'b0;
            repeat (15) @(posedge clk);
            #2;
            reset = 1'b1;
            @(posedge clk); #2;
            reset = 1'b0;
            check_eq8(dbg_pc, 8'd0, "MID_RESET PC=0");
            check_eq8({5'b0, dbg_state}, {5'b0, S_RESET}, "MID_RESET state=RESET");
            check_eq8({4'b0, dbg_flags}, 8'd0, "MID_RESET flags=0");
        end

        $display("corner_case_tb: %0d/%0d checks passed in %0d cycles",
            tests_run - errors, tests_run, cycle);
        if (errors == 0)
            $display("RESULT: PASS");
        else
            $display("RESULT: FAIL");
        $finish;
    end

endmodule
