`timescale 1ns / 1ps

/**
 * @brief signed 64-bit divider, one quotient bit per cycle, rounding toward zero
 *
 * Pulse start while idle with the operands; done is high for one cycle with the
 * result. INT64_MIN / -1 gives INT64_MIN.
 *
 * @param by_zero the divisor was zero, valid with done; quotient is meaningless
 */
module divider (
    input  logic        clock,
    input  logic        reset,
    input  logic        start,
    input  logic [63:0] dividend,
    input  logic [63:0] divisor,
    output logic        done,
    output logic        by_zero,
    output logic [63:0] quotient
);
    logic busy, negate;
    logic [6:0] count;
    logic [63:0] remainder, shifting, divisor_magnitude;

    // shifting starts as the dividend and fills with quotient bits from the right
    logic [64:0] trial;
    assign trial = {remainder, shifting[63]} - {1'b0, divisor_magnitude};

    always_ff @(posedge clock) begin
        done <= 1'b0;
        if (reset) begin
            busy <= 1'b0;
        end else if (start && !busy) begin
            by_zero <= divisor == 64'd0;
            negate <= dividend[63] ^ divisor[63];
            shifting <= dividend[63] ? -dividend : dividend;
            divisor_magnitude <= divisor[63] ? -divisor : divisor;
            remainder <= 64'd0;
            count <= divisor == 64'd0 ? 7'd0 : 7'd64;
            busy <= 1'b1;
        end else if (busy) begin
            if (count != 7'd0) begin
                remainder <= trial[64] ? {remainder[62:0], shifting[63]} : trial[63:0];
                shifting <= {shifting[62:0], ~trial[64]};
                count <= count - 7'd1;
            end else begin
                quotient <= negate ? -shifting : shifting;
                done <= 1'b1;
                busy <= 1'b0;
            end
        end
    end
endmodule
