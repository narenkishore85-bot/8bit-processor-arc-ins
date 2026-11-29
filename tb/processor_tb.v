`timescale 1ns / 1ps

`include "opcodes.vh"

module processor_tb;

    reg        clk;
    reg        reset;
    reg  [2:0] dbg_reg_sel;

    wire [7:0]  dbg_pc;
    wire [15:0] dbg_instruction;
    wire [7:0]  dbg_reg_val;
    wire [3:0]  dbg_flags;
    wire        dbg_halted;

    integer cycle;
    integer errors = 0;

    processor_top
    #(
        .MEM_FILE("mem/program.mem")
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
        .dbg_halted(dbg_halted)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    initial
    begin
        dbg_reg_sel = 3'd1;
        reset       = 1'b1;
        cycle       = 0;
        #20;
        reset       = 1'b0;

        // Run up to 50 cycles waiting for HALT
        while (!dbg_halted && cycle < 50)
        begin
            @(posedge clk);
            #1;
            cycle = cycle + 1;
        end

        if (!dbg_halted)
        begin
            $display("FAIL [processor_tb]: Timeout waiting for HALT");
            errors = errors + 1;
        end
        else
        begin
            // Verify sample.asm: LOADI R1, 42; MOV R2, R1; HALT
            if (DUT.CPU.REGFILE.registers[1] !== 8'd42)
            begin
                $display("FAIL [processor_tb]: R1=%0d, expected 42", DUT.CPU.REGFILE.registers[1]);
                errors = errors + 1;
            end
            if (DUT.CPU.REGFILE.registers[2] !== 8'd42)
            begin
                $display("FAIL [processor_tb]: R2=%0d, expected 42", DUT.CPU.REGFILE.registers[2]);
                errors = errors + 1;
            end
            if (dbg_pc !== 8'd2)
            begin
                $display("FAIL [processor_tb]: PC=%0d at HALT, expected 2", dbg_pc);
                errors = errors + 1;
            end
            // Verify PC stays halted on next clock
            @(posedge clk);
            #1;
            if (dbg_pc !== 8'd2)
            begin
                $display("FAIL [processor_tb]: PC moved after HALT (%0d)", dbg_pc);
                errors = errors + 1;
            end
        end

        $display("processor_tb (sample.asm): errors=%0d", errors);
        if (errors == 0)
            $display("RESULT: PASS");
        else
            $display("RESULT: FAIL");
        $finish;
    end

endmodule
