`timescale 1ns / 1ps

/**
 * @brief the tensor registers and the arithmetic on them
 *
 * A tensor register holds 128 int8 or 32 int32 lanes, see docs/v0.1.0.md.
 *
 * Pulse start for one cycle while idle, with the instruction's fields; done is high
 * for one cycle when it has finished, with result for tmax, targmax and tsum.
 *
 * The processor moves tensors to and from memory, eight bytes (a beat) at a time:
 * - tld: write all 16 beats with load_valid, the last no later than start
 * - tsd: after done, store_data is beat store_beat of the register, until the next start
 *
 * @param field1 destination register, or the source of tsd
 * @param scalar value of the scalar source of tcast
 */
module tensor_unit
    import zenith_instructions::*;
(
    input  logic        clock,
    input  logic        reset,
    input  logic        start,
    input  logic [6:0]  opcode,
    input  logic [4:0]  field1,
    input  logic [4:0]  field2,
    input  logic [4:0]  field3,
    input  logic [14:0] immediate,
    input  logic [63:0] scalar,
    output logic        done,
    output logic [63:0] result,
    input  logic        load_valid,
    input  logic [3:0]  load_beat,
    input  logic [63:0] load_data,
    input  logic [3:0]  store_beat,
    output logic [63:0] store_data
);
    typedef enum logic [3:0] {
        IDLE, READ_A, READ_B, READ_D, CAPTURE, RUN, MULTIPLY, SCALE, REDUCE, WRITE, FINISH
    } state_t;
    state_t state;

    logic [6:0]  opcode_q;
    logic [4:0]  field1_q, field2_q, field3_q;
    logic [14:0] immediate_q;
    logic [63:0] scalar_q;

    // one read port and one write port, so that the registers fit block RAM
    (* ram_style = "block" *) logic [1023:0] registers [0:31];
    logic [4:0] read_address;
    logic [1023:0] read_data;
    assign read_address = state == READ_A ? field2_q : state == READ_B ? field3_q : field1_q;

    initial for (int i = 0; i < 32; i++) registers[i] = '0;

    // operands: a and b are the sources, d the old value of the destination
    logic [1023:0] a, b, d;
    // the value to be written
    logic [1023:0] value;

    assign store_data = d[{store_beat, 6'd0} +: 64];

    logic writes_register;
    assign writes_register = !(opcode_q inside {INSTR_TSD, INSTR_TMAX, INSTR_TARGMAX, INSTR_TSUM});

    always_ff @(posedge clock) begin
        read_data <= registers[read_address];
        if (state == WRITE && writes_register)
            registers[field1_q] <= value;
    end

    function automatic logic [7:0] saturate(input logic signed [32:0] x);
        if (x > 33'sd127) return 8'h7F;
        if (x < -33'sd128) return 8'h80;
        return x[7:0];
    endfunction

    // ---- the multiplier array: operands, then products, then sums of four ----
    logic [1:0] pass, pass_1, pass_2, pass_3;       // tmatmul computes one column a pass
    logic issue, valid_1, valid_2, valid_3, last;
    logic is_matmul;
    assign is_matmul = opcode_q == INSTR_TMATMUL;
    assign issue = state == MULTIPLY && !last;

    logic signed [7:0] x [128], y [128];
    (* use_dsp = "yes" *) logic signed [15:0] products [128];
    logic signed [17:0] dots [32];

    always_ff @(posedge clock) begin
        for (int i = 0; i < 128; i++) begin
            x[i] <= a[8*i +: 8];
            // lane (row, k) of a matrix product meets lane (k, column) of b
            y[i] <= is_matmul ? b[8*((i % 16) * 4 + int'(pass)) +: 8] : b[8*i +: 8];
            products[i] <= x[i] * y[i];
        end
        for (int i = 0; i < 32; i++)
            dots[i] <= 18'(products[4*i]) + 18'(products[4*i + 1])
                     + 18'(products[4*i + 2]) + 18'(products[4*i + 3]);
    end

    // ---- reductions: a tree that halves in place, one level a cycle ----
    logic signed [36:0] tree [32];
    logic [4:0] tree_index [32];
    logic [2:0] level;

    logic scale_step;
    logic signed [32:0] rounded [32];

    assign done = state == FINISH;

    always_ff @(posedge clock) begin
        valid_1 <= issue;
        valid_2 <= valid_1;
        valid_3 <= valid_2;
        pass_1 <= pass;
        pass_2 <= pass_1;
        pass_3 <= pass_2;

        if (reset) begin
            state <= IDLE;
            valid_1 <= 1'b0;
            valid_2 <= 1'b0;
            valid_3 <= 1'b0;
        end else case (state)
            IDLE: begin
                if (load_valid) value[{load_beat, 6'd0} +: 64] <= load_data;
                if (start) begin
                    opcode_q <= opcode;
                    field1_q <= field1;
                    field2_q <= field2;
                    field3_q <= field3;
                    immediate_q <= immediate;
                    scalar_q <= scalar;
                    // a load already has its value
                    state <= opcode == INSTR_TLD ? WRITE : READ_A;
                end
            end

            READ_A: state <= READ_B;
            READ_B: begin a <= read_data; state <= READ_D; end
            READ_D: begin b <= read_data; state <= CAPTURE; end
            CAPTURE: begin d <= read_data; state <= RUN; end

            RUN: begin
                state <= WRITE;
                value <= d;
                pass <= 2'd0;
                last <= 1'b0;
                level <= 3'd0;
                scale_step <= 1'b0;
                case (opcode_q)
                    INSTR_TMATMUL, INSTR_TMUL, INSTR_TMAC: state <= MULTIPLY;
                    INSTR_TADD:
                        for (int i = 0; i < 128; i++)
                            value[8*i +: 8] <= saturate(33'($signed(a[8*i +: 8])) + 33'($signed(b[8*i +: 8])));
                    INSTR_TSUB:
                        for (int i = 0; i < 128; i++)
                            value[8*i +: 8] <= saturate(33'($signed(a[8*i +: 8])) - 33'($signed(b[8*i +: 8])));
                    INSTR_TMOV:  value <= a;
                    INSTR_TFILL: value <= {128{immediate_q[7:0]}};
                    INSTR_TCAST: value <= {32{scalar_q[31:0]}};
                    INSTR_TSCALE: state <= SCALE;
                    INSTR_TMAX, INSTR_TARGMAX, INSTR_TSUM: begin
                        state <= REDUCE;
                        for (int i = 0; i < 32; i++) begin
                            tree[i] <= 37'($signed(a[32*i +: 32]));
                            tree_index[i] <= 5'(i);
                        end
                    end
                    default: ;
                endcase
            end

            MULTIPLY: begin
                // one pass, or four for the columns of tmatmul
                if (issue) begin
                    pass <= pass + 2'd1;
                    last <= !is_matmul || pass == 2'd3;
                end
                if (valid_3) begin
                    if (opcode_q == INSTR_TMAC)
                        for (int i = 0; i < 32; i++)
                            value[32*i +: 32] <= value[32*i +: 32] + 32'(dots[i]);
                    else if (is_matmul)
                        for (int row = 0; row < 8; row++)
                            value[32*(row * 4 + int'(pass_3)) +: 32] <= 32'(dots[4*row]) + 32'(dots[4*row + 1])
                                + 32'(dots[4*row + 2]) + 32'(dots[4*row + 3]);
                end
                // tmul takes the products themselves, a stage earlier
                if (valid_2 && opcode_q == INSTR_TMUL)
                    for (int i = 0; i < 128; i++)
                        value[8*i +: 8] <= saturate(33'(products[i]));
                if (valid_3 && !valid_2 && !issue) state <= WRITE;
            end

            // round half up, then shift and saturate
            SCALE: begin
                if (!scale_step) begin
                    for (int i = 0; i < 32; i++)
                        rounded[i] <= 33'($signed(a[32*i +: 32]))
                            + $signed((33'd1 << immediate_q[4:0]) >> 1);
                    scale_step <= 1'b1;
                end else begin
                    for (int i = 0; i < 32; i++)
                        value[8*(int'(immediate_q[6:5]) * 32 + i) +: 8] <= saturate(rounded[i] >>> immediate_q[4:0]);
                    state <= WRITE;
                end
            end

            REDUCE: begin
                if (level == 3'd5) begin
                    result <= opcode_q == INSTR_TARGMAX ? 64'(tree_index[0]) : 64'(tree[0]);
                    state <= FINISH;
                end else begin
                    level <= level + 3'd1;
                    for (int i = 0; i < 16; i++) begin
                        if (opcode_q == INSTR_TSUM) begin
                            tree[i] <= tree[2*i] + tree[2*i + 1];
                        end else if (tree[2*i + 1] > tree[2*i]) begin   // a tie keeps the lower index
                            tree[i] <= tree[2*i + 1];
                            tree_index[i] <= tree_index[2*i + 1];
                        end else begin
                            tree[i] <= tree[2*i];
                            tree_index[i] <= tree_index[2*i];
                        end
                    end
                end
            end

            WRITE: state <= FINISH;
            FINISH: state <= IDLE;
            default: state <= IDLE;
        endcase
    end
endmodule
