`timescale 1ns / 1ps

import bus_pkg::*;

module load_store_tb #(
    parameter bit finish_on_done = 1'b1
);

    reg clock = 0;
    always #5 clock = ~clock;

    logic reset = 1'b1;
    logic start = 1'b0;
    logic write = 1'b0;
    logic [63:0] addr = 64'd0;
    logic [1:0] width = 2'b00;
    logic [63:0] wdata = 64'd0;
    logic done;
    logic [63:0] rdata;
    bus_req_t bus_req;
    bus_rsp_t bus_rsp;
    int failures = 0;

    localparam int unsigned BYTES = 256;
    logic [7:0] model [0:BYTES-1];

    load_store_unit dut (.*);
    random_latency_mem #(.BYTES(BYTES)) mem (.clock, .bus_req, .bus_rsp);

    task automatic access(
        input logic is_write,
        input int address,
        input logic [1:0] access_width,
        input logic [63:0] value
    );
        int cycles;
        begin
            @(negedge clock);
            start = 1'b1;
            write = is_write;
            addr = 64'(address);
            width = access_width;
            wdata = value;
            @(negedge clock);
            start = 1'b0;
            for (cycles = 0; !done && cycles < 100; cycles++)
                @(negedge clock);
            if (!done) $fatal(1, "access at %0d never finished", address);
        end
    endtask

    task automatic store(input int address, input logic [1:0] access_width, input logic [63:0] value);
        access(1'b1, address, access_width, value);
        for (int i = 0; i < (1 << access_width); i++)
            model[address + i] = value[8*i +: 8];
    endtask

    task automatic check_load(
        input string name,
        input int address,
        input logic [1:0] access_width,
        input logic [63:0] expected
    );
        access(1'b0, address, access_width, 64'd0);
        if (rdata !== expected) begin
            $error("%s failed: address=%0d width=%0d expected=0x%016h actual=0x%016h",
                name, address, access_width, expected, rdata);
            failures++;
        end
    endtask

    function automatic logic [63:0] expected_load(input int address, input logic [1:0] access_width);
        logic [63:0] value;
        int bytes;
        bytes = 1 << access_width;
        for (int i = 0; i < 8; i++)
            value[8*i +: 8] = i < bytes ? model[address + i] : {8{model[address + bytes - 1][7]}};
        return value;
    endfunction

    initial begin
        for (int i = 0; i < BYTES; i++) begin
            model[i] = 8'd0;
            mem.bytes[i] = 8'd0;
        end
        repeat (3) @(posedge clock);
        @(negedge clock) reset = 1'b0;

        store(64, 2'b11, 64'h0123_4567_89AB_CDEF);
        check_load("low byte is sign extended", 64, 2'b00, 64'hFFFF_FFFF_FFFF_FFEF);
        check_load("low halfword is sign extended", 64, 2'b01, 64'hFFFF_FFFF_FFFF_CDEF);
        check_load("low word is sign extended", 64, 2'b10, 64'hFFFF_FFFF_89AB_CDEF);
        check_load("positive word", 68, 2'b10, 64'h0000_0000_0123_4567);
        check_load("doubleword", 64, 2'b11, 64'h0123_4567_89AB_CDEF);

        store(80, 2'b11, 64'hFFFF_FFFF_FFFF_FFFF);
        store(80, 2'b00, 64'h12);
        check_load("8-bit store keeps the rest", 80, 2'b11, 64'hFFFF_FFFF_FFFF_FF12);
        store(82, 2'b01, 64'h3456);
        check_load("16-bit store keeps neighbours", 80, 2'b11, 64'hFFFF_FFFF_3456_FF12);
        store(84, 2'b10, 64'hA1B2_C3D4);
        check_load("32-bit store keeps the rest", 80, 2'b11, 64'hA1B2_C3D4_3456_FF12);

        store(101, 2'b11, 64'h8877_6655_4433_2211);
        check_load("misaligned doubleword", 101, 2'b11, 64'h8877_6655_4433_2211);
        check_load("first word of it", 96, 2'b11, 64'h3322_1100_0000_0000);
        check_load("second word of it", 104, 2'b11, 64'h0000_0088_7766_5544);
        store(119, 2'b01, 64'hBEEF);
        check_load("halfword across words", 119, 2'b01, 64'hFFFF_FFFF_FFFF_BEEF);

        // every width at every offset, against a byte array
        for (int i = 0; i < 2000; i++) begin
            logic [1:0] w;
            int a;
            w = 2'($urandom_range(0, 3));
            a = $urandom_range(0, BYTES - 16);
            if ($urandom_range(0, 1) == 1) store(a, w, {$urandom(), $urandom()});
            else check_load("random", a, w, expected_load(a, w));
        end

        if (failures == 0)
            $display("All load/store tests passed.");
        else
            $fatal(1, "%0d load/store test(s) failed.", failures);

        if (finish_on_done)
            $finish;
    end

endmodule
