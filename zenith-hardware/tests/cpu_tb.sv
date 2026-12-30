`timescale 1ns / 1ps

import bus_pkg::*;
import zenith_instructions::*;

// arithmetic, loads and stores through the whole processor
module cpu_tb #(
    parameter bit finish_on_done = 1'b1
);

    reg clock = 0;
    always #5 clock = ~clock;

    logic reset = 1'b1;
    bus_req_t bus_req;
    bus_rsp_t bus_rsp;
    int failures = 0;
    int next_address = 0;

    localparam logic [63:0] RESET_PC = 64'h100;
    cpu #(.RESET_PC(RESET_PC)) dut (.*);
    random_latency_mem mem (.clock, .bus_req, .bus_rsp);

    task automatic emit(input logic [31:0] instruction);
        for (int i = 0; i < 4; i++)
            mem.bytes[next_address + i] = instruction[8*i +: 8];
        next_address += 4;
    endtask

    task automatic r_type(input logic [6:0] opcode, input int rd, input int rs1, input int rs2);
        emit({10'd0, 5'(rs2), 5'(rs1), 5'(rd), opcode});
    endtask

    task automatic i_type(input logic [6:0] opcode, input int field1, input int field2, input int imm);
        emit({15'(imm), 5'(field2), 5'(field1), opcode});
    endtask

    task automatic check_register(input string name, input int index, input logic [63:0] expected);
        if (dut.rf.registers[index] !== expected) begin
            $error("%s failed: r%0d expected=0x%016h actual=0x%016h",
                name, index, expected, dut.rf.registers[index]);
            failures++;
        end
    endtask

    initial begin
        int end_address;

        for (int i = 0; i < 4096; i++)
            mem.bytes[i] = 8'd0;
        for (int i = 0; i < 32; i++)
            dut.rf.registers[i] = 64'd0;

        next_address = int'(RESET_PC);
        i_type(INSTR_ADDI, 1, 0, 100);      // r1 = 100
        i_type(INSTR_ADDI, 2, 0, -7);       // r2 = -7
        r_type(INSTR_ADD, 3, 1, 2);
        r_type(INSTR_SUB, 4, 1, 2);
        r_type(INSTR_MUL, 5, 1, 2);
        r_type(INSTR_DIV, 6, 1, 2);
        r_type(INSTR_AND, 7, 1, 2);
        r_type(INSTR_OR, 8, 1, 2);
        r_type(INSTR_XOR, 9, 1, 2);
        r_type(INSTR_NOT, 10, 1, 0);
        i_type(INSTR_ADDI, 11, 0, 4);       // r11 = 4
        r_type(INSTR_SLL, 12, 2, 11);
        r_type(INSTR_SRL, 13, 2, 11);
        r_type(INSTR_SLA, 14, 2, 11);
        r_type(INSTR_SRA, 15, 2, 11);
        i_type(INSTR_MULI, 16, 1, -3);
        i_type(INSTR_DIVI, 17, 1, 3);
        i_type(INSTR_ADDI, 0, 1, 1);        // writes to z0 are dropped
        r_type(INSTR_ADD, 18, 0, 0);

        // stores of every width at 0x800, then loads; r2 holds ...FFF9
        i_type(INSTR_ADDI, 20, 0, 'h800);
        i_type(INSTR_S64, 2, 20, 0);
        i_type(INSTR_S8, 1, 20, 0);
        i_type(INSTR_S16, 1, 20, 2);
        i_type(INSTR_S32, 1, 20, 4);
        i_type(INSTR_L64, 21, 20, 0);
        i_type(INSTR_L8, 22, 20, 1);
        i_type(INSTR_L16, 23, 20, 2);
        i_type(INSTR_L32, 24, 20, 0);
        // misaligned, across an 8-byte boundary, with a negative offset
        i_type(INSTR_ADDI, 25, 20, 32);
        i_type(INSTR_S64, 2, 25, -5);
        i_type(INSTR_L64, 26, 25, -5);
        i_type(INSTR_L16, 27, 25, -5);
        i_type(INSTR_L64, 0, 20, 0);        // a load into z0 is dropped
        r_type(INSTR_ADD, 28, 0, 26);
        // dividing by zero leaves rd unchanged
        i_type(INSTR_ADDI, 29, 0, 55);
        r_type(INSTR_DIV, 29, 1, 0);
        i_type(INSTR_ADDI, 30, 0, 66);
        i_type(INSTR_DIVI, 30, 1, 0);
        i_type(INSTR_DIVI, 31, 1, -3);
        end_address = next_address;
        i_type(INSTR_BEQ, 0, 0, 0);         // self-loop

        repeat (3) @(posedge clock);
        @(negedge clock) reset = 1'b0;

        for (int cycles = 0; cycles < 5000; cycles++) begin
            @(posedge clock);
            #1;
            if (dut.instruction_pc === 64'(end_address)) break;
        end
        if (dut.instruction_pc !== 64'(end_address)) begin
            $error("program did not finish, pc=0x%016h", dut.pc);
            failures++;
        end

        check_register("div by zero", 29, 64'd55);
        check_register("divi by zero", 30, 64'd66);
        check_register("negative divi", 31, -64'sd33);
        check_register("add", 3, 64'd93);
        check_register("sub", 4, 64'd107);
        check_register("mul", 5, -64'sd700);
        check_register("div", 6, -64'sd14);
        check_register("and", 7, 64'd100 & -64'sd7);
        check_register("or", 8, 64'd100 | -64'sd7);
        check_register("xor", 9, 64'd100 ^ -64'sd7);
        check_register("not", 10, ~64'd100);
        check_register("sll", 12, 64'hFFFF_FFFF_FFFF_FF90);
        check_register("srl", 13, 64'h0FFF_FFFF_FFFF_FFFF);
        check_register("sla", 14, 64'hFFFF_FFFF_FFFF_FF90);
        check_register("sra", 15, 64'hFFFF_FFFF_FFFF_FFFF);
        check_register("muli", 16, -64'sd300);
        check_register("divi", 17, 64'd33);
        check_register("z0 reads zero", 18, 64'd0);
        check_register("stores of every width", 21, 64'h0000_0064_0064_FF64);
        check_register("l8", 22, 64'hFFFF_FFFF_FFFF_FFFF);
        check_register("l16", 23, 64'd100);
        check_register("l32", 24, 64'h0000_0000_0064_FF64);
        check_register("misaligned l64", 26, -64'sd7);
        check_register("misaligned l16", 27, -64'sd7);
        check_register("load into z0", 28, -64'sd7);

        if (failures == 0)
            $display("All processor tests passed.");
        else
            $fatal(1, "%0d processor test(s) failed.", failures);

        if (finish_on_done)
            $finish;
    end

endmodule
