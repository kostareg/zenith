`timescale 1ns / 1ps

package alu_pkg;
    typedef enum logic [3:0] {
        ADD     = 4'b0000,
        SUB     = 4'b0001,
        BIT_AND = 4'b0010,
        BIT_OR  = 4'b0011,
        BIT_XOR = 4'b0100,
        BIT_NOT = 4'b0101,
        SLL     = 4'b0110,
        SRL     = 4'b0111,
        SLA     = 4'b1000,
        SRA     = 4'b1001
    } alu_op_t;
endpackage
