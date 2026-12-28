`timescale 1ns / 1ps

`ifndef MEM_FILE
`define MEM_FILE "mem/program.mem"
`endif

module cosim_tb;

    parameter MEM_FILE = `MEM_FILE;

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
    integer max_cycles;
    integer errors = 0;
    integer i;

    reg [2:0] prev_state;
    reg       monitor_active;
    reg [1023:0] vcd_path;

    processor_top
    #(
        .MEM_FILE(MEM_FILE)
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

    // Cycle-level FSM & control protocol checks
    always @(posedge clk)
    begin
        if (monitor_active && !reset)
        begin
            if (DUT.CPU.CONTROL.reg_write && dbg_state !== S_WRITEBACK)
            begin
                $display("COSIM_PROTOCOL_ERROR: reg_write in state %0d", dbg_state);
                errors = errors + 1;
            end
            if (DUT.CPU.CONTROL.mem_write && dbg_state !== S_MEMORY)
            begin
                $display("COSIM_PROTOCOL_ERROR: mem_write in state %0d", dbg_state);
                errors = errors + 1;
            end
            if (DUT.CPU.CONTROL.ir_write && dbg_state !== S_FETCH)
            begin
                $display("COSIM_PROTOCOL_ERROR: ir_write in state %0d", dbg_state);
                errors = errors + 1;
            end
            if (DUT.CPU.CONTROL.pc_load && DUT.CPU.CONTROL.pc_enable)
            begin
                $display("COSIM_PROTOCOL_ERROR: pc_load & pc_enable both high");
                errors = errors + 1;
            end
            if (dbg_state === S_HALTED &&
                (DUT.CPU.CONTROL.reg_write || DUT.CPU.CONTROL.mem_write ||
                 DUT.CPU.CONTROL.pc_load   || DUT.CPU.CONTROL.pc_enable))
            begin
                $display("COSIM_PROTOCOL_ERROR: write/PC active in HALTED");
                errors = errors + 1;
            end

            prev_state <= dbg_state;
            #1;
            case (prev_state)
                S_RESET:     if (dbg_state !== S_FETCH) errors = errors + 1;
                S_FETCH:     if (dbg_state !== S_DECODE) errors = errors + 1;
                S_DECODE:    if (dbg_state !== S_HALTED && dbg_state !== S_FETCH && dbg_state !== S_EXECUTE) errors = errors + 1;
                S_EXECUTE:   if (dbg_state !== S_WRITEBACK && dbg_state !== S_MEMORY && dbg_state !== S_FETCH) errors = errors + 1;
                S_MEMORY:    if (dbg_state !== S_WRITEBACK && dbg_state !== S_FETCH) errors = errors + 1;
                S_WRITEBACK: if (dbg_state !== S_FETCH) errors = errors + 1;
                S_HALTED:    if (dbg_state !== S_HALTED) errors = errors + 1;
            endcase
        end
    end

    initial
    begin
        if (!$value$plusargs("VCD_FILE=%s", vcd_path))
            vcd_path = "output/cosim_tb.vcd";
        $dumpfile(vcd_path);
        $dumpvars(0, cosim_tb);

        if (!$value$plusargs("MAX_CYCLES=%d", max_cycles))
            max_cycles = 2000;

        monitor_active = 1'b0;
        dbg_reg_sel    = 3'd0;
        reset          = 1'b1;
        cycle          = 0;
        #20;
        reset          = 1'b0;
        prev_state     = dbg_state;
        monitor_active = 1'b1;

        while (!dbg_halted && cycle < max_cycles)
        begin
            @(posedge clk);
            #2;
            cycle = cycle + 1;
        end

        $display("COSIM_HALTED=%0d", dbg_halted);
        $display("COSIM_CYCLES=%0d", cycle);
        $display("COSIM_PC=%0d", dbg_pc);
        $display("COSIM_FLAGS=%0d", dbg_flags);
        $display("COSIM_ERRORS=%0d", errors);
        for (i = 0; i < 8; i = i + 1)
        begin
            dbg_reg_sel = i[2:0];
            #1;
            $display("COSIM_R%0d=%0d", i, dbg_reg_val);
        end
        for (i = 0; i < 256; i = i + 1)
        begin
            if (DUT.CPU.DMEM.memory[i] !== 8'h00)
                $display("COSIM_RAM_%0d=%0d", i, DUT.CPU.DMEM.memory[i]);
        end
        $finish;
    end

endmodule
