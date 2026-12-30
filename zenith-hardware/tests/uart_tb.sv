`timescale 1ns / 1ps

module uart_tb #(
    parameter bit finish_on_done = 1'b1
);

    localparam int CLKS_PER_BIT = 16;
    localparam logic [3:0] STATUS = 4'h0, RX_DATA = 4'h4, TX_DATA = 4'h8;
    localparam logic [31:0] RX_READY = 32'h1, TX_READY = 32'h2, RX_OVERFLOW = 32'h4;

    reg clock = 0;
    always #5 clock = ~clock;

    logic reset = 1'b1;
    logic rx = 1'b1;
    logic tx;
    logic s_apb_psel = 1'b0, s_apb_penable = 1'b0, s_apb_pwrite = 1'b0;
    logic [3:0] s_apb_paddr = 4'h0;
    logic [31:0] s_apb_pwdata = 32'h0;
    logic s_apb_pready, s_apb_pslverr;
    logic [31:0] s_apb_prdata;
    int failures = 0;

    uart #(.CLKS_PER_BIT(CLKS_PER_BIT)) dut (.*);

    task automatic apb(input logic is_write, input logic [3:0] address, input logic [31:0] value,
            output logic [31:0] result);
        @(negedge clock);
        s_apb_psel = 1'b1;
        s_apb_pwrite = is_write;
        s_apb_paddr = address;
        s_apb_pwdata = value;
        @(negedge clock);
        s_apb_penable = 1'b1;
        #1;
        if (s_apb_pready !== 1'b1) $fatal(1, "no pready");
        result = s_apb_prdata;
        @(negedge clock);
        s_apb_psel = 1'b0;
        s_apb_penable = 1'b0;
    endtask

    task automatic check_read(input string name, input logic [3:0] address, input logic [31:0] expected);
        logic [31:0] actual;
        apb(1'b0, address, 32'd0, actual);
        if (actual !== expected) begin
            $error("%s failed: expected=0x%08h actual=0x%08h", name, expected, actual);
            failures++;
        end
    endtask

    task automatic write_register(input logic [3:0] address, input logic [31:0] value);
        logic [31:0] unused;
        apb(1'b1, address, value, unused);
    endtask

    // one frame on rx, with the given stop bit and length of a bit in clock cycles
    task automatic receive(input logic [7:0] value, input logic stop, input int bit_cycles);
        logic [9:0] frame;
        frame = {stop, value, 1'b0};
        for (int i = 0; i < 10; i++) begin
            rx = frame[i];
            repeat (bit_cycles) @(posedge clock);
        end
        rx = 1'b1;
        repeat (bit_cycles) @(posedge clock);
    endtask

    task automatic check_transmit(input logic [7:0] expected);
        logic [7:0] value;
        @(negedge tx);
        repeat (CLKS_PER_BIT / 2) @(posedge clock);
        if (tx !== 1'b0) begin $error("bad start bit"); failures++; end
        for (int i = 0; i < 8; i++) begin
            repeat (CLKS_PER_BIT) @(posedge clock);
            value[i] = tx;
        end
        repeat (CLKS_PER_BIT) @(posedge clock);
        if (tx !== 1'b1) begin $error("bad stop bit"); failures++; end
        if (value !== expected) begin
            $error("transmit failed: expected=0x%02h actual=0x%02h", expected, value);
            failures++;
        end
    endtask

    initial begin
        repeat (5) @(posedge clock);
        @(negedge clock) reset = 1'b0;
        repeat (5) @(posedge clock);

        check_read("idle status", STATUS, TX_READY);
        check_read("empty receive", RX_DATA, 32'h0);

        fork
            check_transmit(8'hA5);
            begin
                write_register(TX_DATA, 32'hA5);
                check_read("busy while sending", STATUS, 32'h0);
                write_register(TX_DATA, 32'h3C);    // ignored while busy
            end
        join
        repeat (2 * CLKS_PER_BIT) @(posedge clock);
        check_read("ready after sending", STATUS, TX_READY);
        if (tx !== 1'b1) begin $error("line should be idle"); failures++; end

        receive(8'h5A, 1'b1, CLKS_PER_BIT);
        check_read("byte waiting", STATUS, TX_READY | RX_READY);
        check_read("received byte", RX_DATA, 32'h5A);
        check_read("empty again", STATUS, TX_READY);

        // a baud rate 3% off either way is still received
        receive(8'hC3, 1'b1, CLKS_PER_BIT * 33 / 32);
        check_read("slow sender", RX_DATA, 32'hC3);

        receive(8'h11, 1'b0, CLKS_PER_BIT);
        check_read("bad stop bit is dropped", STATUS, TX_READY);

        rx = 1'b0;
        repeat (CLKS_PER_BIT / 4) @(posedge clock);
        rx = 1'b1;
        repeat (12 * CLKS_PER_BIT) @(posedge clock);
        check_read("glitch is ignored", STATUS, TX_READY);

        for (int i = 0; i < 17; i++)
            receive(8'(i), 1'b1, CLKS_PER_BIT);
        check_read("overflow", STATUS, TX_READY | RX_READY | RX_OVERFLOW);
        write_register(STATUS, RX_OVERFLOW);
        check_read("overflow cleared", STATUS, TX_READY | RX_READY);
        for (int i = 0; i < 16; i++)
            check_read("in order", RX_DATA, 32'(i));
        check_read("drained", STATUS, TX_READY);

        if (failures == 0)
            $display("All UART tests passed.");
        else
            $fatal(1, "%0d UART test(s) failed.", failures);

        if (finish_on_done)
            $finish;
    end

endmodule
