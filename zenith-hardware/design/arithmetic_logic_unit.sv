`timescale 1ns / 1ps

/**
 * @brief arithmetic logic unit; multiply and divide are in their own modules
 * @param alu_a   alu input a
 * @param alu_b   alu input b
 * @param alu_op  alu operation
 * @param alu_out alu output
 */
module arithmetic_logic_unit
    import alu_pkg::*;
(
    input logic [63:0] alu_a,
    input logic [63:0] alu_b,
    input alu_op_t alu_op,
    output logic [63:0] alu_out
);
    logic signed [63:0] signed_alu_a;
    logic [5:0] shift_amount;

    assign signed_alu_a = alu_a;
    assign shift_amount = alu_b[5:0];

    always_comb case (alu_op)
        ADD: alu_out = alu_a + alu_b;
        SUB: alu_out = alu_a - alu_b;
        BIT_AND: alu_out = alu_a & alu_b;
        BIT_OR:  alu_out = alu_a | alu_b;
        BIT_XOR: alu_out = alu_a ^ alu_b;
        BIT_NOT: alu_out = ~alu_a;
        SLL:     alu_out = alu_a << shift_amount;
        SRL:     alu_out = alu_a >> shift_amount;
        SLA:     alu_out = alu_a <<< shift_amount;
        SRA:     alu_out = signed_alu_a >>> shift_amount;
        default: alu_out = 0;
    endcase
endmodule
