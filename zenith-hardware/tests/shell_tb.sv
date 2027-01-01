`timescale 1ns / 1ps

import soc_pkg::*;

// from reset to the kernel shell: the boot ROM loads the kernel from the card, commands are
// typed over the PS/2 lines, and the output is read from the copy the shell sends over the UART.
// There is no display here, and the 1 MiB of RAM does not reach the framebuffer, so what is drawn is discarded.
// Run from zenith-hardware, after make has built build/loader.hex and build/sd.
module shell_tb;

    reg clock = 0;
    always #4 clock = ~clock;       // 125 MHz, as on the board

    localparam int CLKS_PER_BIT = 8;

    logic reset = 1'b1;
    logic ps2_clock = 1'b1, ps2_data = 1'b1;
    logic uart_rx = 1'b1;
    logic uart_tx;
    logic sd_clk, sd_mosi, sd_miso, sd_cs_n;
    logic fb_enable;
    logic fb_vblank = 1'b0;         // no display
    bus_pkg::bus_req_t ram_req;
    bus_pkg::bus_rsp_t ram_rsp = '0;

    soc #(
        .RAM_BYTES(1 << 20),
        .ROM_FILE("build/loader.hex"),
        .RESET_PC(ROM_BASE),
        .UART_CLKS_PER_BIT(CLKS_PER_BIT),
        .SD_POWER_UP(100)
    ) dut (.*);

    sd_card_model card (.*);

    string output_text = "";
    always begin
        logic [7:0] value;
        @(negedge uart_tx);
        repeat (CLKS_PER_BIT / 2) @(posedge clock);
        for (int i = 0; i < 8; i++) begin
            repeat (CLKS_PER_BIT) @(posedge clock);
            value[i] = uart_tx;
        end
        repeat (CLKS_PER_BIT) @(posedge clock);
        output_text = $sformatf("%s%c", output_text, value);
    end

    // waits for the output to be as long as expected, then compares
    task automatic expect_output(input string expected);
        for (int i = 0; output_text.len() < expected.len() && i < 100_000_000; i++)
            @(posedge clock);
        if (output_text != expected)
            $fatal(1, "expected \"%s\", got \"%s\" (pc=0x%016h)", expected, output_text, dut.processor.pc);
    endtask

    task automatic ps2_send_byte(input logic [7:0] scan_code);
        logic [10:0] frame;
        frame = {1'b1, ~(^scan_code), scan_code, 1'b0};
        for (int i = 0; i < 11; i++) begin
            ps2_data = frame[i];
            repeat (8) @(posedge clock);
            ps2_clock = 1'b0;
            repeat (16) @(posedge clock);
            ps2_clock = 1'b1;
            repeat (8) @(posedge clock);
        end
    endtask

    // presses and releases a key (scan code set 2), then gives the shell time to draw it
    task automatic type_key(input logic [7:0] scan_code);
        ps2_send_byte(scan_code);
        ps2_send_byte(8'hF0);
        ps2_send_byte(scan_code);
        repeat (500_000) @(posedge clock);
    endtask

    initial begin
        string text;

        card.open("build/sd/disk.img");
        repeat (5) @(posedge clock);
        reset = 1'b0;

        text = "Zenith. Type help for the commands.\n$ ";
        expect_output(text);

        // ls bin/deep
        type_key(8'h4B); type_key(8'h1B); type_key(8'h29);
        type_key(8'h32); type_key(8'h43); type_key(8'h31); type_key(8'h4A);
        type_key(8'h23); type_key(8'h24); type_key(8'h24); type_key(8'h4D);
        type_key(8'h5A);
        text = {text, "ls bin/deep\nPATTERN.TXT  5000\n$ "};
        expect_output(text);

        // run bin/grand.zlf
        type_key(8'h2D); type_key(8'h3C); type_key(8'h31); type_key(8'h29);
        type_key(8'h32); type_key(8'h43); type_key(8'h31); type_key(8'h4A);
        type_key(8'h34); type_key(8'h2D); type_key(8'h1C); type_key(8'h31); type_key(8'h23);
        type_key(8'h49); type_key(8'h1A); type_key(8'h4B); type_key(8'h2B);
        type_key(8'h5A);
        text = {text, "run bin/grand.zlf\ngrandchild 4321 done\n"};
        expect_output(text);

        if (card.failures != 0) $fatal(1, "%0d card check(s) failed.", card.failures);
        $display("All shell tests passed.");
        $finish;
    end
endmodule
