`timescale 1ns / 1ps

/**
 * @brief pipelined 64-bit multiplier, low 64 bits of the product
 *
 * Pulse start with the operands; done is high for one cycle, five cycles later,
 * with the product. Signed and unsigned operands give the same low half.
 */
module multiplier (
    input  logic        clock,
    input  logic        reset,
    input  logic        start,
    input  logic [63:0] a,
    input  logic [63:0] b,
    output logic        done,
    output logic [63:0] product
);
    logic [4:0] valid;
    logic [63:0] a_q, b_q;
    // three partial products, each with spare registers to move into the DSP blocks
    logic [63:0] low_1, low_2, low_3;
    logic [31:0] cross_a_1, cross_a_2, cross_a_3;
    logic [31:0] cross_b_1, cross_b_2, cross_b_3;

    assign done = valid[4];

    always_ff @(posedge clock) begin
        valid <= reset ? 5'd0 : {valid[3:0], start};

        if (start) begin
            a_q <= a;
            b_q <= b;
        end

        low_1     <= 64'(a_q[31:0]) * 64'(b_q[31:0]);
        cross_a_1 <= a_q[31:0] * b_q[63:32];
        cross_b_1 <= a_q[63:32] * b_q[31:0];

        low_2     <= low_1;
        cross_a_2 <= cross_a_1;
        cross_b_2 <= cross_b_1;

        low_3     <= low_2;
        cross_a_3 <= cross_a_2;
        cross_b_3 <= cross_b_2;

        product <= low_3 + {cross_a_3 + cross_b_3, 32'd0};
    end
endmodule
