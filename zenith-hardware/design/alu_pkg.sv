`timescale 1ns / 1ps

package alu_pkg;
    typedef enum logic [3:0] {
        ADD     = 4'b0000,
        SUB     = 4'b0001,
        MUL     = 4'b0010,
        DIV     = 4'b0011,
        BIT_AND = 4'b0100,
        BIT_OR  = 4'b0101,
        BIT_XOR = 4'b0110,
        BIT_NOT = 4'b0111,
        SLL     = 4'b1000,
        SRL     = 4'b1001,
        SLA     = 4'b1010,
        SRA     = 4'b1011
    } alu_op_t;
endpackage
