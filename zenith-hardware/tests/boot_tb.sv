`timescale 1ns / 1ps

import soc_pkg::*;

// the whole system from reset: the boot ROM receives a program over the UART and runs it.
// Run from zenith-hardware, after make has built build/loader.hex and the programs.
module boot_tb;

    reg clock = 0;
    always #5 clock = ~clock;

    localparam int CLKS_PER_BIT = 32;

    logic reset = 1'b1;
    logic ps2_clock = 1'b1, ps2_data = 1'b1;
    logic uart_rx = 1'b1;
    logic uart_tx;
    int failures = 0;

    soc #(
        .ROM_FILE("build/loader.hex"),
        .RESET_PC(ROM_BASE),
        .UART_CLKS_PER_BIT(CLKS_PER_BIT)
    ) dut (.*);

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

    task automatic send_byte(input logic [7:0] value);
        logic [9:0] frame;
        frame = {1'b1, value, 1'b0};
        for (int i = 0; i < 10; i++) begin
            uart_rx = frame[i];
            repeat (CLKS_PER_BIT) @(posedge clock);
        end
    endtask

    task automatic run(input string path, input string expected);
        int file, value;

        reset = 1'b1;
        repeat (5) @(posedge clock);
        output_text = "";
        reset = 1'b0;

        file = $fopen(path, "rb");
        if (file == 0) $fatal(1, "cannot open %s", path);
        send_byte("x");     // noise, then a false start
        send_byte("Z");
        value = $fgetc(file);
        while (value != -1) begin
            send_byte(8'(value));
            value = $fgetc(file);
        end
        $fclose(file);

        for (int i = 0; output_text.len() < expected.len() && i < 5_000_000; i++)
            @(posedge clock);
        repeat (20 * CLKS_PER_BIT) @(posedge clock);

        if (output_text != expected) begin
            $error("%s: expected \"%s\", got \"%s\" (pc=0x%016h)", path, expected, output_text, dut.processor.pc);
            failures++;
        end
    endtask

    initial begin
        run("build/programs/hello.zelf", "Hello\n");
        run("build/programs/compiled.zelf", "fib 144 sum 328350 big 7\n");

        if (failures == 0)
            $display("All boot tests passed.");
        else
            $fatal(1, "%0d boot test(s) failed.", failures);
        $finish;
    end

endmodule
