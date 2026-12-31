`timescale 1ns / 1ps

// the block device against the card model, driven like the processor drives it.
// Run from zenith-hardware, after make has built build/sd/pattern.img.
module sd_card_tb;
    import bus_pkg::*;

    reg clock = 0;
    always #5 clock = ~clock;       // 100 MHz

    logic reset = 1'b1;
    logic sd_clk, sd_mosi, sd_miso, sd_cs_n;
    bus_req_t reg_req = '0, buffer_req = '0;
    bus_rsp_t reg_rsp, buffer_rsp;
    int failures = 0;

    localparam int SECTORS = 16;

    // 400 kHz while starting is 125 cycles for half a period
    sd_card #(
        .SLOW_HALF(125), .FAST_HALF(5), .POWER_UP(100), .START_TRIES(10), .TOKEN_TRIES(1000)
    ) dut (.*);

    sd_card_model card (.*);

    task automatic access(
        input bit to_buffer, input bit write, input logic [63:0] addr,
        input logic [63:0] wdata, input logic [7:0] strb, output logic [63:0] rdata
    );
        bus_req_t request;
        request = '{valid: 1'b1, write: write, addr: addr, wdata: wdata, strb: strb};
        @(negedge clock);
        if (to_buffer) buffer_req = request; else reg_req = request;
        @(negedge clock);
        rdata = to_buffer ? buffer_rsp.rdata : reg_rsp.rdata;
        if (!(to_buffer ? buffer_rsp.valid : reg_rsp.valid)) $fatal(1, "no response");
        reg_req = '0;
        buffer_req = '0;
    endtask

    task automatic read_status(output logic [63:0] status);
        access(0, 0, 64'd8, 0, 8'h0F, status);
    endtask

    task automatic wait_idle(output logic [63:0] status);
        for (int i = 0; i < 1_000_000; i++) begin
            read_status(status);
            if (!status[0]) return;
        end
        $fatal(1, "the card stayed busy");
    endtask

    task automatic expect_status(input string name, input logic [63:0] expected);
        logic [63:0] status;
        wait_idle(status);
        if (status !== expected) begin
            $error("%s: status %0d, expected %0d", name, status, expected);
            failures++;
        end
    endtask

    task automatic read_sector(input int number);
        logic [63:0] ignored;
        access(0, 1, 64'd0, 64'(number), 8'h0F, ignored);
        access(0, 1, 64'd0, {32'd1, 32'd0}, 8'hF0, ignored);
    endtask

    // byte i of sector s of the image is (s * 7 + i) % 251
    task automatic check_buffer(input string name, input int number);
        logic [63:0] word;
        for (int w = 0; w < 64; w++) begin
            access(1, 0, 64'(8 * w), 0, 8'hFF, word);
            for (int b = 0; b < 8; b++)
                if (word[8 * b +: 8] !== 8'((number * 7 + 8 * w + b) % 251)) begin
                    $error("%s: sector %0d byte %0d is %0d", name, number, 8 * w + b, word[8 * b +: 8]);
                    failures++;
                    return;
                end
        end
    endtask

    task automatic restart(input bit inserted, input bit high_capacity, input bit version_2);
        reset = 1'b1;
        card.inserted = inserted;
        card.high_capacity = high_capacity;
        card.version_2 = version_2;
        card.reset();
        repeat (5) @(negedge clock);
        reset = 1'b0;
    endtask

    task automatic test_card(input string name, input bit high_capacity, input bit version_2);
        logic [63:0] status, ignored;

        restart(1, high_capacity, version_2);
        read_status(status);
        if (status !== 64'd1) begin $error("%s: not busy after reset", name); failures++; end
        expect_status(name, 64'd4);

        foreach (card.command[i]) card.command[i] = 0;
        for (int i = 0; i < 3; i++) begin
            int number;
            number = i == 0 ? 0 : i == 1 ? 9 : SECTORS - 1;
            read_sector(number);
            read_status(status);
            if (status !== 64'd5) begin $error("%s: not busy while reading", name); failures++; end
            // ignored while busy
            access(0, 1, 64'd0, 64'd3, 8'h0F, ignored);
            expect_status(name, 64'd4);
            check_buffer(name, number);
            access(0, 0, 64'd0, 0, 8'h0F, ignored);
            if (ignored !== 64'(number)) begin $error("%s: sector changed while busy", name); failures++; end
        end

        read_sector(SECTORS);
        expect_status({name, " past the end"}, 64'd6);
        read_sector(2);
        expect_status({name, " after an error"}, 64'd4);
        check_buffer(name, 2);
    endtask

    initial begin
        card.open("build/sd/pattern.img");

        test_card("SDHC", 1, 1);
        test_card("SDSC", 0, 1);
        test_card("version 1", 0, 0);

        card.ignored_resets = 3;
        test_card("slow to reset", 1, 1);

        restart(0, 1, 1);
        expect_status("no card", 64'd0);
        read_sector(0);
        expect_status("read without a card", 64'd2);

        if (failures + card.failures == 0)
            $display("All SD card tests passed.");
        else
            $fatal(1, "%0d SD card test(s) failed.", failures + card.failures);
        $finish;
    end
endmodule
