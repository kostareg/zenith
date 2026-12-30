`timescale 1ns / 1ps

import bus_pkg::*;
import zenith_instructions::*;

// processor running from block RAM, including its upper end and beyond
module soc_tb #(
    parameter bit finish_on_done = 1'b1
);

    reg clock = 0;
    always #5 clock = ~clock;

    logic reset = 1'b1;
    bus_req_t trace;
    int failures = 0;

    localparam int unsigned RAM_BYTES = 1 << 20;
    soc #(.RAM_BYTES(RAM_BYTES)) dut (.*);

    function automatic logic [31:0] i_type(input logic [6:0] opcode, input int field1, input int field2, input int imm);
        return {15'(imm), 5'(field2), 5'(field1), opcode};
    endfunction

    task automatic check_register(input string name, input int index, input logic [63:0] expected);
        if (dut.processor.rf.registers[index] !== expected) begin
            $error("%s failed: r%0d expected=0x%016h actual=0x%016h",
                name, index, expected, dut.processor.rf.registers[index]);
            failures++;
        end
    endtask

    initial begin
        logic [31:0] program_words [10];

        program_words = '{
            i_type(INSTR_ADDI, 1, 0, 1024),
            i_type(INSTR_MULI, 1, 1, 1024),     // r1 = RAM_BYTES
            i_type(INSTR_ADDI, 2, 0, 1234),
            i_type(INSTR_S64, 2, 1, -8),        // last word of RAM
            i_type(INSTR_L64, 3, 1, -8),
            i_type(INSTR_S64, 2, 1, 0),         // past the end: ignored
            i_type(INSTR_L64, 4, 1, 0),         // past the end: zero
            i_type(INSTR_L32, 5, 0, 0),         // address 0 not overwritten
            i_type(INSTR_ADDI, 6, 0, 1),
            i_type(INSTR_BEQ, 0, 0, 0)
        };
        for (int i = 0; i < 10; i++)
            dut.ram.mem[i / 2][32 * (i % 2) +: 32] = program_words[i];
        for (int i = 0; i < 32; i++)
            dut.processor.rf.registers[i] = 64'd0;

        repeat (3) @(posedge clock);
        @(negedge clock) reset = 1'b0;
        repeat (500) @(posedge clock);

        check_register("last word", 3, 64'd1234);
        check_register("past the end reads zero", 4, 64'd0);
        check_register("no aliasing", 5, 64'(program_words[0]));
        check_register("program ran to the end", 6, 64'd1);

        if (failures == 0)
            $display("All SoC tests passed.");
        else
            $fatal(1, "%0d SoC test(s) failed.", failures);

        if (finish_on_done)
            $finish;
    end

endmodule
