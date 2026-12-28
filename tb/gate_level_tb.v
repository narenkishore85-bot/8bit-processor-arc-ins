`timescale 1ns / 1ps

module gate_level_tb;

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
    integer max_cycles;
    integer i;
    reg [1023:0] vcd_path;

    processor_top DUT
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

    initial
    begin
        if (!$value$plusargs("VCD_FILE=%s", vcd_path))
            vcd_path = "output/gate_level_tb.vcd";
        $dumpfile(vcd_path);
        $dumpvars(0, gate_level_tb);

        if (!$value$plusargs("MAX_CYCLES=%d", max_cycles))
            max_cycles = 2000;

        dbg_reg_sel = 3'd0;
        reset       = 1'b1;
        cycle       = 0;
        #20;
        reset       = 1'b0;

        while (!dbg_halted && cycle < max_cycles)
        begin
            @(posedge clk);
            #2;
            cycle = cycle + 1;
            $display("GATE_TRACE cycle=%0d state=%0d pc=%0d flags=%0d halted=%0d",
                cycle, dbg_state, dbg_pc, dbg_flags, dbg_halted);
        end

        $display("GATE_HALTED=%0d", dbg_halted);
        $display("GATE_CYCLES=%0d", cycle);
        $display("GATE_PC=%0d", dbg_pc);
        $display("GATE_FLAGS=%0d", dbg_flags);
        $display("GATE_STATE=%0d", dbg_state);
        for (i = 0; i < 8; i = i + 1)
        begin
            dbg_reg_sel = i[2:0];
            #1;
            $display("GATE_R%0d=%0d", i, dbg_reg_val);
        end

        // Verify HALT stability for 3 extra cycles
        begin : halt_check
            reg [7:0] halt_pc;
            halt_pc = dbg_pc;
            repeat (3)
            begin
                @(posedge clk);
                #2;
                if (!dbg_halted || dbg_pc !== halt_pc || dbg_state !== 3'd6)
                begin
                    $display("GATE_HALT_STAB=0");
                    $finish;
                end
            end
            $display("GATE_HALT_STAB=1");
        end

        // Verify Reset recovery from HALTED
        reset = 1'b1;
        @(posedge clk);
        #2;
        reset = 1'b0;
        dbg_reg_sel = 3'd1;
        #1;
        $display("GATE_RESET_PC=%0d", dbg_pc);
        $display("GATE_RESET_STATE=%0d", dbg_state);
        $display("GATE_RESET_FLAGS=%0d", dbg_flags);
        $display("GATE_RESET_HALTED=%0d", dbg_halted);
        $display("GATE_RESET_R1=%0d", dbg_reg_val);
        $finish;
    end

endmodule
