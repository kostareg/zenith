`timescale 1ns / 1ps

/**
 * @brief FPGA top level for zenith-pcba: clocks, processor and DDR3 controller.
 *        Pins are in constraints/board.xdc; DDR3 pins come from the MIG IP.
 *        The processor boots from ROM and runs from the 1 GiB of DDR3, at 125 MHz.
 */
module board_top
    import bus_pkg::*;
    import soc_pkg::*;
(
    input  logic        ps1_1,     // keyboard data (PS/2 socket PS1, pin 1)
    input  logic        ps1_5,     // keyboard clock (pin 5)
    input  logic        uart_rx,
    output logic        uart_tx,
    output logic        sd_clk,    // SD card in SPI mode: clock, CMD, DAT0 and DAT3
    output logic        sd_cmd,
    input  logic        sd_d0,
    output logic        sd_d3,
    input  logic        sys_clk_p,
    input  logic        sys_clk_n,
    inout  wire  [63:0] ddr3_dq,
    inout  wire  [7:0]  ddr3_dqs_p,
    inout  wire  [7:0]  ddr3_dqs_n,
    output wire  [13:0] ddr3_addr,
    output wire  [2:0]  ddr3_ba,
    output wire         ddr3_ras_n,
    output wire         ddr3_cas_n,
    output wire         ddr3_we_n,
    output wire         ddr3_reset_n,
    output wire  [0:0]  ddr3_ck_p,
    output wire  [0:0]  ddr3_ck_n,
    output wire  [0:0]  ddr3_cke,
    output wire  [0:0]  ddr3_cs_n,
    output wire  [7:0]  ddr3_dm,
    output wire  [0:0]  ddr3_odt
);
    // one 200 MHz oscillator feeds both controller clock inputs
    wire clock_in, clock_200;
    IBUFDS #(.DIFF_TERM("FALSE"), .IBUF_LOW_PWR("FALSE")) clock_ibuf (.I(sys_clk_p), .IB(sys_clk_n), .O(clock_in));
    BUFG clock_bufg (.I(clock_in), .O(clock_200));

    // the board has no reset button: hold the controller in reset briefly after configuration
    logic [15:0] reset_count = '0;
    logic reset_n = 1'b0;
    always_ff @(posedge clock_200) begin
        if (&reset_count) reset_n <= 1'b1;
        else reset_count <= reset_count + 1'b1;
    end

    wire ui_clk, ui_reset, mmcm_locked, init_calib_complete;
    logic axi_reset_n;
    always_ff @(posedge ui_clk) axi_reset_n <= mmcm_locked & ~ui_reset;

    // The processor runs on the controller's 125 MHz user clock, and starts once the DDR3
    // is calibrated. The reset gates block RAM enables, so it must be synchronous.
    (* ASYNC_REG = "TRUE" *) logic [3:0] cpu_reset_shift = '1;
    logic cpu_reset;
    assign cpu_reset = cpu_reset_shift[3];
    always_ff @(posedge ui_clk)
        cpu_reset_shift <= {cpu_reset_shift[2:0], !(mmcm_locked && init_calib_complete && !ui_reset)};

    bus_req_t ram_req;
    bus_rsp_t ram_rsp;
    soc #(
        .RAM_BYTES(1 << 30),
        .EXTERNAL_RAM(1'b1),
        .ROM_FILE("loader.hex"),
        .RESET_PC(ROM_BASE)
    ) system (
        .clock(ui_clk),
        .reset(cpu_reset),
        .ps2_clock(ps1_5),
        .ps2_data(ps1_1),
        .uart_rx(uart_rx),
        .uart_tx(uart_tx),
        .sd_clk(sd_clk),
        .sd_mosi(sd_cmd),
        .sd_miso(sd_d0),
        .sd_cs_n(sd_d3),
        .ram_req(ram_req),
        .ram_rsp(ram_rsp)
    );

    wire         axi_awvalid, axi_awready, axi_wvalid, axi_wready, axi_bvalid, axi_bready;
    wire         axi_arvalid, axi_arready, axi_rvalid, axi_rready;
    wire [29:0]  axi_awaddr, axi_araddr;
    wire [511:0] axi_wdata, axi_rdata;
    wire [63:0]  axi_wstrb;
    axi_bridge bridge (
        .clock(ui_clk),
        .reset(cpu_reset),
        .bus_req(ram_req),
        .bus_rsp(ram_rsp),
        .*
    );

    mig_7series_0 ddr3 (
        .ddr3_addr(ddr3_addr), .ddr3_ba(ddr3_ba), .ddr3_cas_n(ddr3_cas_n),
        .ddr3_ck_n(ddr3_ck_n), .ddr3_ck_p(ddr3_ck_p), .ddr3_cke(ddr3_cke),
        .ddr3_ras_n(ddr3_ras_n), .ddr3_reset_n(ddr3_reset_n), .ddr3_we_n(ddr3_we_n),
        .ddr3_dq(ddr3_dq), .ddr3_dqs_n(ddr3_dqs_n), .ddr3_dqs_p(ddr3_dqs_p),
        .ddr3_cs_n(ddr3_cs_n), .ddr3_dm(ddr3_dm), .ddr3_odt(ddr3_odt),
        .init_calib_complete(init_calib_complete),
        .ui_clk(ui_clk), .ui_clk_sync_rst(ui_reset), .mmcm_locked(mmcm_locked),
        .aresetn(axi_reset_n),
        .app_sr_req(1'b0), .app_ref_req(1'b0), .app_zq_req(1'b0),
        .app_sr_active(), .app_ref_ack(), .app_zq_ack(),
        .s_axi_awid('0), .s_axi_awaddr(axi_awaddr), .s_axi_awlen('0), .s_axi_awsize(3'b110),
        .s_axi_awburst(2'b01), .s_axi_awlock('0), .s_axi_awcache(4'b0011), .s_axi_awprot('0),
        .s_axi_awqos('0), .s_axi_awvalid(axi_awvalid), .s_axi_awready(axi_awready),
        .s_axi_wdata(axi_wdata), .s_axi_wstrb(axi_wstrb), .s_axi_wlast(1'b1),
        .s_axi_wvalid(axi_wvalid), .s_axi_wready(axi_wready),
        .s_axi_bid(), .s_axi_bresp(), .s_axi_bvalid(axi_bvalid), .s_axi_bready(axi_bready),
        .s_axi_arid('0), .s_axi_araddr(axi_araddr), .s_axi_arlen('0), .s_axi_arsize(3'b110),
        .s_axi_arburst(2'b01), .s_axi_arlock('0), .s_axi_arcache(4'b0011), .s_axi_arprot('0),
        .s_axi_arqos('0), .s_axi_arvalid(axi_arvalid), .s_axi_arready(axi_arready),
        .s_axi_rid(), .s_axi_rdata(axi_rdata), .s_axi_rresp(), .s_axi_rlast(),
        .s_axi_rvalid(axi_rvalid), .s_axi_rready(axi_rready),
        .sys_clk_i(clock_200), .clk_ref_i(clock_200), .sys_rst(reset_n)
    );
endmodule
