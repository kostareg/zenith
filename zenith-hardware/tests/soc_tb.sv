`timescale 1ns / 1ps

import zenith_instructions::*;
import soc_pkg::*;

// processor running from block RAM, reaching every device on the bus
module soc_tb #(
    parameter bit finish_on_done = 1'b1
);

    reg clock = 0;
    always #5 clock = ~clock;

    localparam int unsigned RAM_BYTES = 1 << 20;
    localparam int CLKS_PER_BIT = 16;
    localparam logic [63:0] ROM_WORD = 64'h1122_3344_5566_7788;

    logic reset = 1'b1;
    logic ps2_clock = 1'b1, ps2_data = 1'b1;
    logic uart_rx = 1'b1;
    logic uart_tx;
    logic sd_clk, sd_mosi, sd_cs_n;
    logic sd_miso = 1'b1;           // no card
    logic fb_enable;
    logic fb_vblank = 1'b0;         // no display
    bus_pkg::bus_req_t ram_req;
    bus_pkg::bus_rsp_t ram_rsp = '0;
    int failures = 0;

    soc #(.RAM_BYTES(RAM_BYTES), .UART_CLKS_PER_BIT(CLKS_PER_BIT)) dut (.*);

    int words = 0;

    task automatic emit(input logic [31:0] instruction);
        dut.block_ram.ram.mem[words / 2][32 * (words % 2) +: 32] = instruction;
        words++;
    endtask

    task automatic i_type(input logic [6:0] opcode, input int field1, input int field2, input int imm);
        emit({15'(imm), 5'(field2), 5'(field1), opcode});
    endtask

    task automatic r_type(input logic [6:0] opcode, input int rd, input int rs1, input int rs2);
        emit({10'd0, 5'(rs2), 5'(rs1), 5'(rd), opcode});
    endtask

    // wait for bit 0 of the status register at base
    task automatic poll_ready(input int base);
        i_type(INSTR_L32, 3, base, 0);
        r_type(INSTR_AND, 3, 3, 13);
        i_type(INSTR_BEQ, 3, 0, -8);
    endtask

    task automatic check_register(input string name, input int index, input logic [63:0] expected);
        if (dut.processor.rf.registers[index] !== expected) begin
            $error("%s failed: r%0d expected=0x%016h actual=0x%016h",
                name, index, expected, dut.processor.rf.registers[index]);
            failures++;
        end
    endtask

    task automatic ps2_send_byte(input logic [7:0] scan_code);
        logic [10:0] frame;
        frame = {1'b1, ~(^scan_code), scan_code, 1'b0};
        for (int i = 0; i < 11; i++) begin
            ps2_data = frame[i];
            repeat (2) @(posedge clock);
            ps2_clock = 1'b0;
            repeat (4) @(posedge clock);
            ps2_clock = 1'b1;
            repeat (4) @(posedge clock);
        end
    endtask

    task automatic uart_send_byte(input logic [7:0] value);
        logic [9:0] frame;
        frame = {1'b1, value, 1'b0};
        for (int i = 0; i < 10; i++) begin
            uart_rx = frame[i];
            repeat (CLKS_PER_BIT) @(posedge clock);
        end
    endtask

    logic [7:0] sent_byte = 'x;
    initial begin
        @(negedge reset);
        @(negedge uart_tx);
        repeat (CLKS_PER_BIT / 2) @(posedge clock);
        for (int i = 0; i < 8; i++) begin
            repeat (CLKS_PER_BIT) @(posedge clock);
            sent_byte[i] = uart_tx;
        end
    end

    initial begin
        logic [31:0] first_word;

        for (int i = 0; i < 32; i++)
            dut.processor.rf.registers[i] = 64'd0;
        dut.rom.mem[0] = ROM_WORD;

        // r10 = keyboard, r11 = UART, r12 = ROM, r13 = 1, r17 = unmapped
        i_type(INSTR_ADDI, 10, 0, -1536);
        i_type(INSTR_MULI, 10, 10, 4096);
        i_type(INSTR_ADDI, 11, 10, 4096);
        i_type(INSTR_ADDI, 12, 0, -4096);
        i_type(INSTR_MULI, 12, 12, 4096);
        i_type(INSTR_MULI, 12, 12, 16);
        i_type(INSTR_ADDI, 13, 0, 1);
        i_type(INSTR_ADDI, 17, 0, 8192);
        i_type(INSTR_MULI, 17, 17, 8192);

        // RAM: its last word, and nothing past the end
        i_type(INSTR_ADDI, 1, 0, 1024);
        i_type(INSTR_MULI, 1, 1, 1024);
        i_type(INSTR_S64, 13, 1, -8);
        i_type(INSTR_L64, 18, 1, -8);
        i_type(INSTR_S64, 13, 1, 0);
        i_type(INSTR_L64, 19, 1, 0);
        i_type(INSTR_L32, 21, 0, 0);

        // ROM ignores writes, unmapped addresses read zero
        i_type(INSTR_L64, 14, 12, 0);
        i_type(INSTR_S64, 0, 12, 0);
        i_type(INSTR_L64, 15, 12, 0);
        i_type(INSTR_ADDI, 16, 0, 77);
        i_type(INSTR_S64, 13, 17, 0);
        i_type(INSTR_L64, 16, 17, 0);

        // keyboard: enable, and a write missing the low byte changes nothing
        i_type(INSTR_ADDI, 4, 0, 8);
        i_type(INSTR_S32, 4, 10, 0);
        i_type(INSTR_S8, 0, 10, 1);
        i_type(INSTR_L32, 2, 10, 0);
        poll_ready(10);
        i_type(INSTR_L32, 4, 10, 8);        // FIFO count
        i_type(INSTR_L32, 5, 10, 4);        // pops the event
        i_type(INSTR_L32, 6, 10, 8);

        // UART: send back the next byte
        poll_ready(11);
        i_type(INSTR_L32, 7, 11, 4);
        i_type(INSTR_ADDI, 8, 7, 1);
        i_type(INSTR_S8, 8, 11, 8);
        i_type(INSTR_ADDI, 20, 0, 1);       // done
        i_type(INSTR_BEQ, 0, 0, 0);
        first_word = dut.block_ram.ram.mem[0][31:0];

        repeat (3) @(posedge clock);
        @(negedge clock) reset = 1'b0;

        for (int i = 0; dut.processor.rf.registers[2] !== 64'd8 && i < 5000; i++)
            @(posedge clock);
        ps2_send_byte(8'h1C);
        uart_send_byte(8'h41);
        for (int i = 0; dut.processor.rf.registers[20] !== 64'd1 && i < 5000; i++)
            @(posedge clock);
        repeat (20 * CLKS_PER_BIT) @(posedge clock);

        check_register("program ran to the end", 20, 64'd1);
        check_register("last word of RAM", 18, 64'd1);
        check_register("past the end of RAM", 19, 64'd0);
        check_register("no aliasing in RAM", 21, 64'($signed(first_word)));
        check_register("ROM read", 14, ROM_WORD);
        check_register("ROM ignores writes", 15, ROM_WORD);
        check_register("unmapped reads zero", 16, 64'd0);
        check_register("keyboard still enabled", 2, 64'd8);
        check_register("one key event", 4, 64'd1);
        check_register("key event", 5, 64'h0001_0004);
        check_register("event was popped", 6, 64'd0);
        check_register("received byte", 7, 64'h41);
        if (sent_byte !== 8'h42) begin
            $error("sent byte failed: expected=0x42 actual=0x%02h", sent_byte);
            failures++;
        end

        if (failures == 0)
            $display("All SoC tests passed.");
        else
            $fatal(1, "%0d SoC test(s) failed.", failures);

        if (finish_on_done)
            $finish;
    end

endmodule
