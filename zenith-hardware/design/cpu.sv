`timescale 1ns / 1ps

/**
 * @brief the Zenith processor, multi-cycle and unpipelined
 *
 * @param RESET_PC address of the first instruction
 */
module cpu
    import alu_pkg::*;
    import bus_pkg::*;
    import zenith_instructions::*;
#(
    parameter logic [63:0] RESET_PC = 64'd0
) (
    input  logic     clock,
    input  logic     reset,
    output bus_req_t bus_req,
    input  bus_rsp_t bus_rsp
);
    typedef enum logic [2:0] {
        FETCH       = 3'd0,
        FETCH_WAIT  = 3'd1,
        DECODE      = 3'd2,
        EXECUTE     = 3'd3,
        MEMORY_WAIT = 3'd4,
        MULDIV_WAIT = 3'd5
    } state_t;
    state_t state;

    logic [63:0] pc;
    logic [63:0] instruction_pc;
    logic [31:0] instruction;

    // decode
    logic [6:0] opcode;
    logic [4:0] field1, field2, field3;
    logic [63:0] imm15, imm20;
    assign opcode = instruction[6:0];
    assign field1 = instruction[11:7];
    assign field2 = instruction[16:12];
    assign field3 = instruction[21:17];
    assign imm15  = {{49{instruction[31]}}, instruction[31:17]};
    assign imm20  = {{44{instruction[31]}}, instruction[31:12]};

    logic is_register, is_immediate, is_load, is_store, is_branch, is_mul, is_div;
    alu_op_t decoded_op;
    always_comb begin
        is_register  = 1'b0;
        is_immediate = 1'b0;
        is_load      = 1'b0;
        is_store     = 1'b0;
        is_branch    = 1'b0;
        is_mul       = 1'b0;
        is_div       = 1'b0;
        decoded_op   = ADD;
        case (opcode)
            INSTR_ADD:  begin is_register = 1'b1; decoded_op = ADD;     end
            INSTR_SUB:  begin is_register = 1'b1; decoded_op = SUB;     end
            INSTR_MUL:  begin is_register = 1'b1; is_mul = 1'b1;          end
            INSTR_DIV:  begin is_register = 1'b1; is_div = 1'b1;          end
            INSTR_AND:  begin is_register = 1'b1; decoded_op = BIT_AND; end
            INSTR_OR:   begin is_register = 1'b1; decoded_op = BIT_OR;  end
            INSTR_XOR:  begin is_register = 1'b1; decoded_op = BIT_XOR; end
            INSTR_NOT:  begin is_register = 1'b1; decoded_op = BIT_NOT; end
            INSTR_SLL:  begin is_register = 1'b1; decoded_op = SLL;     end
            INSTR_SRL:  begin is_register = 1'b1; decoded_op = SRL;     end
            INSTR_SLA:  begin is_register = 1'b1; decoded_op = SLA;     end
            INSTR_SRA:  begin is_register = 1'b1; decoded_op = SRA;     end
            INSTR_ADDI: begin is_immediate = 1'b1; decoded_op = ADD; end
            INSTR_MULI: begin is_immediate = 1'b1; is_mul = 1'b1;    end
            INSTR_DIVI: begin is_immediate = 1'b1; is_div = 1'b1;    end
            INSTR_L8, INSTR_L16, INSTR_L32, INSTR_L64: is_load = 1'b1;
            INSTR_S8, INSTR_S16, INSTR_S32, INSTR_S64: is_store = 1'b1;
            INSTR_BEQ, INSTR_BNE, INSTR_BGE, INSTR_BLE, INSTR_BGT, INSTR_BLT: is_branch = 1'b1;
            default: ;
        endcase
    end

    logic [1:0] access_width;
    always_comb case (opcode)
        INSTR_L8,  INSTR_S8:  access_width = 2'b00;
        INSTR_L16, INSTR_S16: access_width = 2'b01;
        INSTR_L32, INSTR_S32: access_width = 2'b10;
        default:              access_width = 2'b11;
    endcase

    // register file
    logic rf_w;
    logic [63:0] data_w, data_a, data_b;
    register_file rf (
        .clock(clock),
        .rf_w(rf_w),
        .reg_a(is_branch ? field1 : field2),
        .reg_b(is_store ? field1 : is_branch ? field2 : field3),
        .reg_w(field1),
        .data_w(data_w),
        .data_a(data_a),
        .data_b(data_b)
    );

    // operands, registered in DECODE
    logic [63:0] op_a, op_b;
    logic [63:0] alu_a, alu_b, alu_out;
    alu_op_t alu_op;
    arithmetic_logic_unit alu (
        .alu_a(alu_a),
        .alu_b(alu_b),
        .alu_op(alu_op),
        .alu_out(alu_out)
    );

    logic mul_done, div_done, div_by_zero;
    logic [63:0] product, quotient;
    multiplier mul (
        .clock(clock),
        .reset(reset),
        .start(state == EXECUTE && is_mul),
        .a(alu_a),
        .b(alu_b),
        .done(mul_done),
        .product(product)
    );
    divider div (
        .clock(clock),
        .reset(reset),
        .start(state == EXECUTE && is_div),
        .dividend(alu_a),
        .divisor(alu_b),
        .done(div_done),
        .by_zero(div_by_zero),
        .quotient(quotient)
    );

    // instruction fetches and data accesses share the load/store unit
    logic lsu_done;
    logic [63:0] lsu_rdata;
    load_store_unit lsu (
        .clock(clock),
        .reset(reset),
        .start(state == FETCH || (state == EXECUTE && (is_load || is_store))),
        .write(state == EXECUTE && is_store),
        .addr(state == FETCH ? pc : alu_out),
        .width(state == FETCH ? 2'b10 : access_width),
        .wdata(op_b),
        .done(lsu_done),
        .rdata(lsu_rdata),
        .bus_req(bus_req),
        .bus_rsp(bus_rsp)
    );

    logic branch_taken;
    always_comb case (opcode)
        INSTR_BEQ: branch_taken = op_a == op_b;
        INSTR_BNE: branch_taken = op_a != op_b;
        INSTR_BGE: branch_taken = $signed(op_a) >= $signed(op_b);
        INSTR_BLE: branch_taken = $signed(op_a) <= $signed(op_b);
        INSTR_BGT: branch_taken = $signed(op_a) > $signed(op_b);
        INSTR_BLT: branch_taken = $signed(op_a) < $signed(op_b);
        default:   branch_taken = 1'b0;
    endcase

    always_ff @(posedge clock) begin
        rf_w <= 1'b0;
        if (reset) begin
            state <= FETCH;
            pc <= RESET_PC;
        end else case (state)
            FETCH: state <= FETCH_WAIT;

            FETCH_WAIT: if (lsu_done) begin
                instruction <= lsu_rdata[31:0];
                instruction_pc <= pc;
                pc <= pc + 64'd4;
                state <= DECODE;
            end

            DECODE: begin
                op_a <= data_a;
                op_b <= data_b;
                alu_op <= decoded_op;
                alu_a <= (is_branch || opcode == INSTR_JAL) ? instruction_pc : data_a;
                alu_b <= opcode == INSTR_JAL ? imm20 : is_register ? data_b : imm15;
                state <= EXECUTE;
            end

            EXECUTE: begin
                state <= FETCH;
                if (is_mul || is_div) begin
                    state <= MULDIV_WAIT;
                end else if (is_register || is_immediate) begin
                    data_w <= alu_out;
                    rf_w <= 1'b1;
                end else if (is_load || is_store) begin
                    state <= MEMORY_WAIT;
                end else if (opcode == INSTR_JAL || opcode == INSTR_JALR) begin
                    data_w <= pc;
                    rf_w <= 1'b1;
                    pc <= alu_out;
                end else if (branch_taken) begin
                    pc <= alu_out;
                end
                // anything else is ignored until there are traps
            end

            MEMORY_WAIT: if (lsu_done) begin
                data_w <= lsu_rdata;
                rf_w <= is_load;
                state <= FETCH;
            end

            MULDIV_WAIT: if (mul_done || div_done) begin
                data_w <= is_mul ? product : quotient;
                rf_w <= !(is_div && div_by_zero);     // rd keeps its value, until there are traps
                state <= FETCH;
            end

            default: state <= FETCH;
        endcase
    end
endmodule
