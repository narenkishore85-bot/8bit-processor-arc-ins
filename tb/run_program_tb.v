`timescale 1ns / 1ps

module run_program_tb;

    reg        clk;
    reg        reset;
    reg  [2:0] dbg_reg_sel;

    wire [7:0]  dbg_pc;
    wire [15:0] dbg_instruction;
    wire [7:0]  dbg_reg_val;
    wire [3:0]  dbg_flags;
    wire        dbg_halted;

    integer cycle;
    integer max_cycles;
    integer idx;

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
        if (!$value$plusargs("MAX_CYCLES=%d", max_cycles))
            max_cycles = 1000;

        dbg_reg_sel = 3'd0;
        reset       = 1'b1;
        cycle       = 0;
        #20;
        reset       = 1'b0;

        while (!dbg_halted && cycle < max_cycles)
        begin
            @(posedge clk);
            #1;
            cycle = cycle + 1;
        end

        $display("========================================");
        $display("MNX-8 Program Execution Result");
        $display("========================================");
        if (dbg_halted)
            $display("Status         : HALTED");
        else
            $display("Status         : TIMEOUT (exceeded %0d cycles)", max_cycles);

        $display("Executed Cycles: %0d", cycle);
        $display("PC             : %0d (0x%02X)", dbg_pc, dbg_pc);
        $display("Flags          : C=%b Z=%b N=%b V=%b",
                 dbg_flags[3], dbg_flags[2], dbg_flags[1], dbg_flags[0]);
        $display("----------------------------------------");
        $display("Registers:");
        for (idx = 0; idx < 8; idx = idx + 1)
        begin
            dbg_reg_sel = idx[2:0];
            #1;
            $display("  R%0d = %3d (0x%02X)", idx, dbg_reg_val, dbg_reg_val);
        end
        $display("========================================");
        $finish;
    end

endmodule
