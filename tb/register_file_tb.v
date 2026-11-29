`timescale 1ns / 1ps

module register_file_tb;

    reg        clk;
    reg        reset;
    reg        write_enable;

    reg  [2:0] read_addr1;
    reg  [2:0] read_addr2;
    reg  [2:0] dbg_addr;
    reg  [2:0] write_addr;

    reg  [7:0] write_data;

    wire [7:0] read_data1;
    wire [7:0] read_data2;
    wire [7:0] dbg_data;

    integer idx;
    integer tests_run = 0;
    integer errors    = 0;

    register_file DUT
    (
        .clk(clk),
        .reset(reset),
        .write_enable(write_enable),
        .read_addr1(read_addr1),
        .read_addr2(read_addr2),
        .dbg_addr(dbg_addr),
        .write_addr(write_addr),
        .write_data(write_data),
        .read_data1(read_data1),
        .read_data2(read_data2),
        .dbg_data(dbg_data)
    );

    always #5 clk = ~clk;

    initial
    begin
        clk          = 1'b0;
        reset        = 1'b1;
        write_enable = 1'b0;
        read_addr1   = 3'd0;
        read_addr2   = 3'd0;
        dbg_addr     = 3'd0;
        write_addr   = 3'd0;
        write_data   = 8'd0;

        @(posedge clk);
        #1;
        reset = 1'b0;

        // 1. Verify reset cleared all 8 registers
        for (idx = 0; idx < 8; idx = idx + 1)
        begin
            read_addr1 = idx[2:0];
            read_addr2 = idx[2:0];
            dbg_addr   = idx[2:0];
            #1;
            tests_run = tests_run + 1;
            if (read_data1 !== 8'h00 || read_data2 !== 8'h00 || dbg_data !== 8'h00)
            begin
                $display("FAIL [reset R%0d]: got %h/%h/%h, expected 00", idx, read_data1, read_data2, dbg_data);
                errors = errors + 1;
            end
        end

        // 2. Write unique values to R0..R7
        for (idx = 0; idx < 8; idx = idx + 1)
        begin
            write_enable = 1'b1;
            write_addr   = idx[2:0];
            write_data   = 8'hA0 + idx[7:0];
            @(posedge clk);
            #1;
        end
        write_enable = 1'b0;

        // 3. Read back all 8 registers across all 3 read ports simultaneously
        for (idx = 0; idx < 8; idx = idx + 1)
        begin
            read_addr1 = idx[2:0];
            read_addr2 = 3'd7 - idx[2:0];
            dbg_addr   = idx[2:0];
            #1;
            tests_run = tests_run + 1;
            if (read_data1 !== (8'hA0 + idx[7:0]) ||
                read_data2 !== (8'hA0 + (8'd7 - idx[7:0])) ||
                dbg_data   !== (8'hA0 + idx[7:0]))
            begin
                $display("FAIL [read R%0d]: p1=%h p2=%h dbg=%h", idx, read_data1, read_data2, dbg_data);
                errors = errors + 1;
            end
        end

        // 4. Verify write_enable = 0 prevents writes
        write_enable = 1'b0;
        write_addr   = 3'd3;
        write_data   = 8'h55;
        @(posedge clk);
        #1;
        read_addr1 = 3'd3;
        #1;
        tests_run = tests_run + 1;
        if (read_data1 !== 8'hA3)
        begin
            $display("FAIL [write_enable=0]: R3 changed to %h, expected A3", read_data1);
            errors = errors + 1;
        end

        $display("register_file_tb: %0d/%0d checks passed", tests_run - errors, tests_run);
        if (errors == 0)
            $display("RESULT: PASS");
        else
            $display("RESULT: FAIL");
        $finish;
    end

endmodule
