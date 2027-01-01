`timescale 1ns / 1ps

import soc_pkg::*;

// the whole system from reset: the boot ROM loads KERNEL.ZLF from the card and runs it.
// Run from zenith-hardware, after make has built build/loader.hex and build/sd.
module boot_tb #(
    parameter bit EXTERNAL_RAM = 1'b0
);

    reg clock = 0;
    always #5 clock = ~clock;

    localparam int CLKS_PER_BIT = 32;

    logic reset = 1'b1;
    logic ps2_clock = 1'b1, ps2_data = 1'b1;
    logic uart_rx = 1'b1;
    logic uart_tx;
    logic sd_clk, sd_mosi, sd_cs_n;
    logic sd_miso;
    logic fb_enable;
    logic fb_vblank = 1'b0;         // no display
    bus_pkg::bus_req_t ram_req;
    bus_pkg::bus_rsp_t ram_rsp;
    int failures = 0;

    soc #(
        .RAM_BYTES(EXTERNAL_RAM ? 1 << 30 : 1 << 20),
        .EXTERNAL_RAM(EXTERNAL_RAM),
        .ROM_FILE("build/loader.hex"),
        .RESET_PC(ROM_BASE),
        .UART_CLKS_PER_BIT(CLKS_PER_BIT),
        .SD_POWER_UP(100)
    ) dut (.*);

    sd_card_model card (.*);

    if (EXTERNAL_RAM) begin : ddr
        logic axi_awvalid, axi_awready, axi_wvalid, axi_wready, axi_bvalid, axi_bready;
        logic axi_arvalid, axi_arready, axi_rvalid, axi_rready;
        logic [29:0] axi_awaddr, axi_araddr;
        logic [511:0] axi_wdata, axi_rdata;
        logic [63:0] axi_wstrb;
        logic [3:0] axi_arid = '0, axi_rid;
        logic [7:0] axi_arlen = '0;
        logic axi_rlast;
        axi_bridge bridge (.clock, .reset, .bus_req(ram_req), .bus_rsp(ram_rsp), .*);
        axi_memory_model memory (.*);
    end else begin : no_ddr
        assign ram_rsp = '0;
    end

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

    task automatic run(input string image, input string expected);
        reset = 1'b1;
        card.reset();
        card.open(image);
        repeat (5) @(posedge clock);
        output_text = "";
        reset = 1'b0;

        for (int i = 0; output_text.len() < expected.len() && i < 20_000_000; i++)
            @(posedge clock);
        repeat (20 * CLKS_PER_BIT) @(posedge clock);

        if (output_text != expected) begin
            $error("%s: expected \"%s\", got \"%s\" (pc=0x%016h)", image, expected, output_text, dut.processor.pc);
            failures++;
        end
    endtask

    initial begin
        run("build/sd/hello.img", "Hello\n");
        run("build/sd/compiled.img", "fib 144 sum 328350 big 7\n");
        run("build/sd/empty.img", "no KERNEL.ZLF\n");

        if (failures + card.failures == 0)
            $display("All boot tests passed.");
        else
            $fatal(1, "%0d boot test(s) failed.", failures + card.failures);
        $finish;
    end

endmodule
