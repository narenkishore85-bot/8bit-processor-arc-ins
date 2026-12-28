`timescale 1ns / 1ps

`include "opcodes.vh"
`include "alu_ops.vh"

module control_unit
(
    input  wire       clk,
    input  wire       reset,

    input  wire [4:0] opcode,
    input  wire       zero,
    input  wire       carry,
    input  wire       negative,

    output reg  [2:0] state,

    output reg        ir_write,
    output reg        ab_write,
    output reg        reg_write,
    output reg        mem_write,
    output reg        mem_read,
    output reg        mdr_write,
    output reg        alu_out_write,
    output reg        mem_to_reg,

    output reg        pc_load,
    output reg        pc_enable,

    output reg        flags_load,

    output reg  [3:0] alu_sel,
    output reg        alu_src,
    output reg        halted
);

    //========================================================
    // Execution FSM States
    //========================================================

    localparam [2:0] STATE_RESET     = 3'd0;
    localparam [2:0] STATE_FETCH     = 3'd1;
    localparam [2:0] STATE_DECODE    = 3'd2;
    localparam [2:0] STATE_EXECUTE   = 3'd3;
    localparam [2:0] STATE_MEMORY    = 3'd4;
    localparam [2:0] STATE_WRITEBACK = 3'd5;
    localparam [2:0] STATE_HALTED    = 3'd6;

    reg [2:0] next_state;

    //========================================================
    // State Register
    //========================================================

    always @(posedge clk)
    begin
        if (reset)
            state <= STATE_RESET;
        else
            state <= next_state;
    end

    //========================================================
    // Next-State and Control Logic (Combinational)
    //========================================================

    always @(*)
    begin
        // Safe defaults (prevent unintended latches)
        next_state    = state;
        ir_write      = 1'b0;
        ab_write      = 1'b0;
        reg_write     = 1'b0;
        mem_write     = 1'b0;
        mem_read      = 1'b0;
        mdr_write     = 1'b0;
        alu_out_write = 1'b0;
        mem_to_reg    = 1'b0;
        pc_load       = 1'b0;
        pc_enable     = 1'b0;
        flags_load    = 1'b0;
        alu_sel       = `ALU_ADD;
        alu_src       = 1'b0;
        halted        = 1'b0;

        case (state)

            //--------------------------------------------------
            // RESET: Release into FETCH once reset deasserts
            //--------------------------------------------------
            STATE_RESET:
            begin
                next_state = STATE_FETCH;
            end

            //--------------------------------------------------
            // FETCH: Latch IMEM[PC] into Instruction Register
            //--------------------------------------------------
            STATE_FETCH:
            begin
                ir_write   = 1'b1;
                next_state = STATE_DECODE;
            end

            //--------------------------------------------------
            // DECODE: Decode IR & latch register operands
            //--------------------------------------------------
            STATE_DECODE:
            begin
                ab_write = 1'b1;
                case (opcode)
                    `OP_HALT:
                    begin
                        next_state = STATE_HALTED;
                    end

                    `OP_NOP:
                    begin
                        pc_enable  = 1'b1;
                        next_state = STATE_FETCH;
                    end

                    default:
                    begin
                        next_state = STATE_EXECUTE;
                    end
                endcase
            end

            //--------------------------------------------------
            // EXECUTE: ALU, Compare, Branch/Jump, or Addr Prep
            //--------------------------------------------------
            STATE_EXECUTE:
            begin
                case (opcode)
                    `OP_ADD:
                    begin
                        alu_sel       = `ALU_ADD;
                        alu_out_write = 1'b1;
                        flags_load    = 1'b1;
                        next_state    = STATE_WRITEBACK;
                    end

                    `OP_SUB:
                    begin
                        alu_sel       = `ALU_SUB;
                        alu_out_write = 1'b1;
                        flags_load    = 1'b1;
                        next_state    = STATE_WRITEBACK;
                    end

                    `OP_AND:
                    begin
                        alu_sel       = `ALU_AND;
                        alu_out_write = 1'b1;
                        flags_load    = 1'b1;
                        next_state    = STATE_WRITEBACK;
                    end

                    `OP_OR:
                    begin
                        alu_sel       = `ALU_OR;
                        alu_out_write = 1'b1;
                        flags_load    = 1'b1;
                        next_state    = STATE_WRITEBACK;
                    end

                    `OP_XOR:
                    begin
                        alu_sel       = `ALU_XOR;
                        alu_out_write = 1'b1;
                        flags_load    = 1'b1;
                        next_state    = STATE_WRITEBACK;
                    end

                    `OP_NOT:
                    begin
                        alu_sel       = `ALU_NOT;
                        alu_out_write = 1'b1;
                        flags_load    = 1'b1;
                        next_state    = STATE_WRITEBACK;
                    end

                    `OP_SHL:
                    begin
                        alu_sel       = `ALU_SHL;
                        alu_out_write = 1'b1;
                        flags_load    = 1'b1;
                        next_state    = STATE_WRITEBACK;
                    end

                    `OP_SHR:
                    begin
                        alu_sel       = `ALU_SHR;
                        alu_out_write = 1'b1;
                        flags_load    = 1'b1;
                        next_state    = STATE_WRITEBACK;
                    end

                    `OP_LDI:
                    begin
                        alu_sel       = `ALU_PASSB;
                        alu_src       = 1'b1;
                        alu_out_write = 1'b1;
                        next_state    = STATE_WRITEBACK;
                    end

                    `OP_MOV:
                    begin
                        alu_sel       = `ALU_PASSA;
                        alu_out_write = 1'b1;
                        next_state    = STATE_WRITEBACK;
                    end

                    `OP_CMP:
                    begin
                        alu_sel    = `ALU_CMP;
                        flags_load = 1'b1;
                        pc_enable  = 1'b1;
                        next_state = STATE_FETCH;
                    end

                    `OP_LOAD,
                    `OP_STORE:
                    begin
                        next_state = STATE_MEMORY;
                    end

                    `OP_JMP:
                    begin
                        pc_load    = 1'b1;
                        next_state = STATE_FETCH;
                    end

                    `OP_BEQ:
                    begin
                        if (zero)
                            pc_load = 1'b1;
                        else
                            pc_enable = 1'b1;
                        next_state = STATE_FETCH;
                    end

                    `OP_BNE:
                    begin
                        if (!zero)
                            pc_load = 1'b1;
                        else
                            pc_enable = 1'b1;
                        next_state = STATE_FETCH;
                    end

                    `OP_BC:
                    begin
                        if (carry)
                            pc_load = 1'b1;
                        else
                            pc_enable = 1'b1;
                        next_state = STATE_FETCH;
                    end

                    `OP_BN:
                    begin
                        if (negative)
                            pc_load = 1'b1;
                        else
                            pc_enable = 1'b1;
                        next_state = STATE_FETCH;
                    end

                    default:
                    begin
                        pc_enable  = 1'b1;
                        next_state = STATE_FETCH;
                    end
                endcase
            end

            //--------------------------------------------------
            // MEMORY: Data RAM Read (LOAD) or Write (STORE)
            //--------------------------------------------------
            STATE_MEMORY:
            begin
                if (opcode == `OP_LOAD)
                begin
                    mem_read   = 1'b1;
                    mdr_write  = 1'b1;
                    next_state = STATE_WRITEBACK;
                end
                else if (opcode == `OP_STORE)
                begin
                    mem_write  = 1'b1;
                    pc_enable  = 1'b1;
                    next_state = STATE_FETCH;
                end
                else
                begin
                    pc_enable  = 1'b1;
                    next_state = STATE_FETCH;
                end
            end

            //--------------------------------------------------
            // WRITEBACK: Commit ALUOut or MDR to Register File
            //--------------------------------------------------
            STATE_WRITEBACK:
            begin
                reg_write  = 1'b1;
                mem_to_reg = (opcode == `OP_LOAD);
                pc_enable  = 1'b1;
                next_state = STATE_FETCH;
            end

            //--------------------------------------------------
            // HALTED: Freeze architectural state until reset
            //--------------------------------------------------
            STATE_HALTED:
            begin
                halted     = 1'b1;
                next_state = STATE_HALTED;
            end

            default:
            begin
                next_state = STATE_RESET;
            end

        endcase
    end

endmodule
