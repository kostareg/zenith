`timescale 1ns / 1ps

import bus_pkg::*;

module axi_bridge_tb #(
    parameter bit finish_on_done = 1'b1
);

    reg clock = 0;
    always #5 clock = ~clock;

    logic reset = 1'b1;
    logic start = 1'b0, write = 1'b0;
    logic [63:0] addr = 64'd0, wdata = 64'd0, rdata;
    logic [1:0] width = 2'b00;
    logic done;
    bus_req_t bus_req;
    bus_rsp_t bus_rsp;
    logic axi_awvalid, axi_awready, axi_wvalid, axi_wready, axi_bvalid, axi_bready;
    logic axi_arvalid, axi_arready, axi_rvalid, axi_rready;
    logic [29:0] axi_awaddr, axi_araddr;
    logic [511:0] axi_wdata, axi_rdata;
    logic [63:0] axi_wstrb;
    logic [3:0] axi_arid = '0, axi_rid;
    logic [7:0] axi_arlen = '0;
    logic axi_rlast;
    int failures = 0;

    // addresses come from the processor's load/store unit
    load_store_unit lsu (.*);
    axi_bridge dut (.*);
    axi_memory_model memory (.*);

    // a few 64-byte words at the start and at the very end of the 1 GiB
    localparam int BYTES = 256;
    localparam logic [63:0] TOP = 64'h4000_0000 - 64'(BYTES);
    logic [7:0] model [0:1][0:BYTES-1];

    task automatic access(input logic is_write, input int region, input int offset,
            input logic [1:0] access_width, input logic [63:0] value);
        @(negedge clock);
        start = 1'b1;
        write = is_write;
        addr = (region == 1 ? TOP : 64'd0) + 64'(offset);
        width = access_width;
        wdata = value;
        @(negedge clock);
        start = 1'b0;
        for (int cycles = 0; !done; cycles++) begin
            if (cycles == 500) $fatal(1, "access at 0x%016h never finished", addr);
            @(negedge clock);
        end
    endtask

    initial begin
        repeat (3) @(posedge clock);
        @(negedge clock) reset = 1'b0;

        for (int region = 0; region < 2; region++)
            for (int i = 0; i < BYTES; i += 8) begin
                access(1'b1, region, i, 2'b11, 64'h0101_0101_0101_0101 * 64'(i + region));
                for (int b = 0; b < 8; b++) model[region][i + b] = 8'(i + region);
            end

        for (int i = 0; i < 3000; i++) begin
            int region, offset, bytes;
            logic [1:0] w;
            logic [63:0] value, expected;
            region = $urandom_range(0, 1);
            w = 2'($urandom_range(0, 3));
            bytes = 1 << w;
            offset = $urandom_range(0, BYTES - bytes);
            value = {$urandom(), $urandom()};
            if ($urandom_range(0, 1) == 1) begin
                access(1'b1, region, offset, w, value);
                for (int b = 0; b < bytes; b++) model[region][offset + b] = value[8*b +: 8];
            end else begin
                access(1'b0, region, offset, w, 64'd0);
                for (int b = 0; b < 8; b++)
                    expected[8*b +: 8] = b < bytes ? model[region][offset + b]
                        : {8{model[region][offset + bytes - 1][7]}};
                if (rdata !== expected) begin
                    $error("load at region %0d offset %0d width %0d: expected=0x%016h actual=0x%016h",
                        region, offset, w, expected, rdata);
                    failures++;
                end
            end
        end

        if (failures == 0)
            $display("All AXI bridge tests passed.");
        else
            $fatal(1, "%0d AXI bridge test(s) failed.", failures);

        if (finish_on_done)
            $finish;
    end

endmodule
