`timescale 1ns / 1ps

`include "opcodes.vh"

module processor_core
#(
    parameter MEM_FILE = "mem/program.mem"
)
(
    input  wire        clk,
    input  wire        reset,
    input  wire [2:0]  dbg_reg_addr,
    output wire [7:0]  dbg_pc,
    output wire [15:0] dbg_instruction,
    output wire [7:0]  dbg_reg_data,
    output wire [3:0]  dbg_flags,
    output wire        dbg_halted,
    output wire [2:0]  dbg_state
);

    //========================================================
    // Program Counter & Instruction Fetch
    //========================================================

    wire [7:0]  pc;
    wire [15:0] imem_instruction;
    wire [15:0] instruction;

    //========================================================
    // Decoder Outputs
    //========================================================

    wire [4:0]  opcode;
    wire [2:0]  rd;
    wire [2:0]  rs1;
    wire [2:0]  rs2;
    wire [7:0]  immediate;
    wire [10:0] jump_addr;

    //========================================================
    // Register File & Datapath Registers
    //========================================================

    wire [7:0] reg_data1;
    wire [7:0] reg_data2;
    wire [7:0] write_back_data;

    reg  [7:0] reg_a;
    reg  [7:0] reg_b;
    reg  [7:0] alu_out;
    reg  [7:0] mdr;

    //========================================================
    // ALU
    //========================================================

    wire [7:0] alu_result;
    wire carry_flag;
    wire zero_flag;
    wire negative_flag;
    wire overflow_flag;

    //========================================================
    // Data Memory
    //========================================================

    wire [7:0] mem_data;

    //========================================================
    // Flag Register Outputs
    //========================================================

    wire carry;
    wire zero;
    wire negative;
    wire overflow;

    //========================================================
    // Control Signals
    //========================================================

    wire [2:0] fsm_state;

    wire ir_write;
    wire ab_write;
    wire reg_write;
    wire mem_write;
    wire mem_read;
    wire mdr_write;
    wire alu_out_write;
    wire mem_to_reg;

    wire pc_load;
    wire pc_enable;

    wire flags_load;
    wire alu_src;
    wire halted;

    wire [3:0] alu_sel;

    //========================================================
    // Program Counter
    //========================================================

    pc PC
    (
        .clk(clk),
        .reset(reset),
        .enable(pc_enable),
        .load(pc_load),
        .load_data(jump_addr[7:0]),
        .pc(pc)
    );

    //========================================================
    // Instruction Memory (Program ROM)
    //========================================================

    instruction_memory
    #(
        .MEM_FILE(MEM_FILE)
    )
    IMEM
    (
        .clk(clk),
        .address(pc),
        .instruction(imem_instruction)
    );

    //========================================================
    // Instruction Register (IR)
    //========================================================

    instruction_register IR
    (
        .clk(clk),
        .reset(reset),
        .ir_write(ir_write),
        .next_instruction(imem_instruction),
        .instruction(instruction)
    );

    //========================================================
    // Decoder
    //========================================================

    decoder DECODER
    (
        .instruction(instruction),
        .opcode(opcode),
        .rd(rd),
        .rs1(rs1),
        .rs2(rs2),
        .immediate(immediate),
        .jump_addr(jump_addr)
    );

    //========================================================
    // Multicycle Control Unit (FSM)
    //========================================================

    control_unit CONTROL
    (
        .clk(clk),
        .reset(reset),

        .opcode(opcode),
        .zero(zero),
        .carry(carry),
        .negative(negative),

        .state(fsm_state),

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

    //========================================================
    // Register File
    //========================================================

    register_file REGFILE
    (
        .clk(clk),
        .reset(reset),

        .write_enable(reg_write),

        .read_addr1((opcode == `OP_STORE) ? rd : rs1),
        .read_addr2(rs2),
        .dbg_addr(dbg_reg_addr),

        .write_addr(rd),

        .write_data(write_back_data),

        .read_data1(reg_data1),
        .read_data2(reg_data2),
        .dbg_data(dbg_reg_data)
    );

    //========================================================
    // Inter-Stage Datapath Registers (A, B, ALUOut, MDR)
    //========================================================

    always @(posedge clk)
    begin
        if (reset)
        begin
            reg_a   <= 8'h00;
            reg_b   <= 8'h00;
            alu_out <= 8'h00;
            mdr     <= 8'h00;
        end
        else
        begin
            if (ab_write)
            begin
                reg_a <= reg_data1;
                reg_b <= reg_data2;
            end

            if (alu_out_write)
                alu_out <= alu_result;

            if (mdr_write)
                mdr <= mem_data;
        end
    end

    //========================================================
    // ALU
    //========================================================

    alu ALU
    (
        .A(reg_a),
        .B(alu_src ? immediate : reg_b),
        .ALU_Sel(alu_sel),

        .Result(alu_result),
        .Carry(carry_flag),
        .Overflow(overflow_flag),
        .Zero(zero_flag),
        .Negative(negative_flag)
    );

    //========================================================
    // Flags Register
    //========================================================

    flags FLAGS
    (
        .clk(clk),
        .reset(reset),

        .load(flags_load),

        .carry_in(carry_flag),
        .zero_in(zero_flag),
        .negative_in(negative_flag),
        .overflow_in(overflow_flag),

        .carry(carry),
        .zero(zero),
        .negative(negative),
        .overflow(overflow)
    );

    //========================================================
    // Data Memory (Data RAM)
    //========================================================

    data_memory DMEM
    (
        .clk(clk),
        .we(mem_write),
        .address(immediate),
        .write_data(reg_a),
        .read_data(mem_data)
    );

    //========================================================
    // Write-Back Multiplexer
    //========================================================

    assign write_back_data = mem_to_reg ? mdr : alu_out;

    //========================================================
    // Read-Only Debug / Observability Outputs
    //========================================================

    assign dbg_pc          = pc;
    assign dbg_instruction = instruction;
    assign dbg_flags       = {carry, zero, negative, overflow};
    assign dbg_halted      = halted;
    assign dbg_state       = fsm_state;

endmodule
