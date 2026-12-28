`timescale 1ns / 1ps

`include "opcodes.vh"

module processor_full_tb;

    reg        clk;
    reg        reset;
    reg  [2:0] dbg_reg_sel;

    wire [7:0]  dbg_pc;
    wire [15:0] dbg_instruction;
    wire [7:0]  dbg_reg_val;
    wire [3:0]  dbg_flags;
    wire        dbg_halted;
    wire [2:0]  dbg_state;

    integer cycle;
    integer errors = 0;

    processor_top
    #(
        .MEM_FILE("mem/test_isa.mem")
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

    task check_reg;
        input [2:0] idx;
        input [7:0] exp_val;
        begin
            dbg_reg_sel = idx;
            #1;
            if (DUT.CPU.REGFILE.registers[idx] !== exp_val || dbg_reg_val !== exp_val)
            begin
                $display("FAIL [R%0d]: reg=%0d dbg=%0d, expected %0d",
                    idx, DUT.CPU.REGFILE.registers[idx], dbg_reg_val, exp_val);
                errors = errors + 1;
            end
        end
    endtask

    initial
    begin
        $dumpfile("output/processor_full_tb.vcd");
        $dumpvars(0, processor_full_tb);

        dbg_reg_sel = 3'd0;
        reset       = 1'b1;
        cycle       = 0;
        #20;
        reset       = 1'b0;

        while (!dbg_halted && cycle < 500)
        begin
            @(posedge clk);
            #1;
            cycle = cycle + 1;
        end

        if (!dbg_halted)
        begin
            $display("FAIL [processor_full_tb]: Timeout waiting for HALT");
            errors = errors + 1;
        end
        else
        begin
            // Verify all 8 registers
            check_reg(3'd0, 8'd77);
            check_reg(3'd1, 8'd1);
            check_reg(3'd2, 8'd13);
            check_reg(3'd3, 8'd7);
            check_reg(3'd4, 8'd13);
            check_reg(3'd5, 8'd13);
            check_reg(3'd6, 8'd0);
            check_reg(3'd7, 8'd6);

            // Verify Data Memory
            if (DUT.CPU.DMEM.memory[20] !== 8'd13)
            begin
                $display("FAIL [Mem[20]]: got %0d, expected 13", DUT.CPU.DMEM.memory[20]);
                errors = errors + 1;
            end
            if (DUT.CPU.DMEM.memory[21] !== 8'd6)
            begin
                $display("FAIL [Mem[21]]: got %0d, expected 6", DUT.CPU.DMEM.memory[21]);
                errors = errors + 1;
            end

            // Verify Flags {C, Z, N, V} from final SUB R6, R6, R1 (1 - 1 = 0)
            if (dbg_flags !== 4'b1100)
            begin
                $display("FAIL [Flags]: got %b, expected 1100 (C=1,Z=1,N=0,V=0)", dbg_flags);
                errors = errors + 1;
            end

            // Verify PC stays frozen at HALT
            begin : halt_pc_check
                reg [7:0] halt_pc;
                halt_pc = dbg_pc;
                @(posedge clk);
                #1;
                if (dbg_pc !== halt_pc || !dbg_halted)
                begin
                    $display("FAIL [HALT]: PC changed from %0d to %0d", halt_pc, dbg_pc);
                    errors = errors + 1;
                end
            end

            // Verify Reset clears PC, registers, flags, and halted state
            reset = 1'b1;
            @(posedge clk);
            #1;
            reset = 1'b0;
            if (dbg_pc !== 8'd0 || dbg_flags !== 4'b0000 || dbg_halted !== 1'b0 || dbg_state !== 3'd0)
            begin
                $display("FAIL [RESET]: pc=%0d flags=%b halted=%b state=%0d",
                    dbg_pc, dbg_flags, dbg_halted, dbg_state);
                errors = errors + 1;
            end
            check_reg(3'd0, 8'd0);
            check_reg(3'd7, 8'd0);

            // Verify mid-execution reset (run 10 cycles, assert reset, verify restart)
            repeat (10) @(posedge clk);
            #1;
            if (dbg_pc == 8'd0)
            begin
                $display("FAIL [MID_EXEC]: PC did not advance after reset release");
                errors = errors + 1;
            end
            reset = 1'b1;
            @(posedge clk);
            #1;
            reset = 1'b0;
            if (dbg_pc !== 8'd0 || dbg_flags !== 4'b0000 || dbg_halted !== 1'b0)
            begin
                $display("FAIL [MID_RESET]: pc=%0d flags=%b halted=%b",
                    dbg_pc, dbg_flags, dbg_halted);
                errors = errors + 1;
            end
        end

        $display("processor_full_tb (all 20 ISA instructions): cycles=%0d errors=%0d", cycle, errors);
        if (errors == 0)
            $display("RESULT: PASS");
        else
            $display("RESULT: FAIL");
        $finish;
    end

endmodule
