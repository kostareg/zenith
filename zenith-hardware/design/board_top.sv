`timescale 1ns / 1ps

/**
 * @brief FPGA top level for zenith-pcba: clocks, processor and DDR3 controller.
 *        Pins are in constraints/board.xdc; DDR3 pins come from the MIG IP.
 *        The processor boots from ROM and runs from block RAM at 125 MHz. The
 *        DDR3 controller's AXI port is idle.
 */
module board_top
    import soc_pkg::*;
(
    input  logic        ps1_1,     // keyboard data (PS/2 socket PS1, pin 1)
    input  logic        ps1_5,     // keyboard clock (pin 5)
    input  logic        uart_rx,
    output logic        uart_tx,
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

    // 125 MHz for the processor, from a 1000 MHz VCO
    wire feedback, feedback_buffered, cpu_clock_unbuffered, cpu_clock, cpu_locked;
    MMCME2_BASE #(
        .CLKIN1_PERIOD(5.000),
        .CLKFBOUT_MULT_F(5.000),
        .CLKOUT0_DIVIDE_F(8.000)
    ) cpu_mmcm (
        .CLKIN1(clock_200),
        .CLKFBIN(feedback_buffered),
        .CLKFBOUT(feedback),
        .CLKOUT0(cpu_clock_unbuffered),
        .LOCKED(cpu_locked),
        .PWRDWN(1'b0),
        .RST(1'b0),
        .CLKFBOUTB(), .CLKOUT0B(), .CLKOUT1(), .CLKOUT1B(), .CLKOUT2(), .CLKOUT2B(),
        .CLKOUT3(), .CLKOUT3B(), .CLKOUT4(), .CLKOUT5(), .CLKOUT6()
    );
    BUFG feedback_bufg (.I(feedback), .O(feedback_buffered));
    BUFG cpu_clock_bufg (.I(cpu_clock_unbuffered), .O(cpu_clock));

    // release the processor's reset a few cycles after its clock is stable. The reset gates
    // block RAM enables, so it must be synchronous: an asynchronous one can corrupt them.
    (* ASYNC_REG = "TRUE" *) logic [3:0] cpu_reset_shift = '1;
    always_ff @(posedge cpu_clock) cpu_reset_shift <= {cpu_reset_shift[2:0], !cpu_locked};

    soc #(
        .ROM_FILE("loader.hex"),
        .RESET_PC(ROM_BASE)
    ) system (
        .clock(cpu_clock),
        .reset(cpu_reset_shift[3]),
        .ps2_clock(ps1_5),
        .ps2_data(ps1_1),
        .uart_rx(uart_rx),
        .uart_tx(uart_tx)
    );

    wire ui_clk, ui_reset, mmcm_locked, init_calib_complete;
    logic axi_reset_n;
    always_ff @(posedge ui_clk) axi_reset_n <= mmcm_locked & ~ui_reset;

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
        .s_axi_awid('0), .s_axi_awaddr('0), .s_axi_awlen('0), .s_axi_awsize('0),
        .s_axi_awburst('0), .s_axi_awlock('0), .s_axi_awcache('0), .s_axi_awprot('0),
        .s_axi_awqos('0), .s_axi_awvalid(1'b0), .s_axi_awready(),
        .s_axi_wdata('0), .s_axi_wstrb('0), .s_axi_wlast(1'b0), .s_axi_wvalid(1'b0), .s_axi_wready(),
        .s_axi_bid(), .s_axi_bresp(), .s_axi_bvalid(), .s_axi_bready(1'b1),
        .s_axi_arid('0), .s_axi_araddr('0), .s_axi_arlen('0), .s_axi_arsize('0),
        .s_axi_arburst('0), .s_axi_arlock('0), .s_axi_arcache('0), .s_axi_arprot('0),
        .s_axi_arqos('0), .s_axi_arvalid(1'b0), .s_axi_arready(),
        .s_axi_rid(), .s_axi_rdata(), .s_axi_rresp(), .s_axi_rlast(), .s_axi_rvalid(), .s_axi_rready(1'b1),
        .sys_clk_i(clock_200), .clk_ref_i(clock_200), .sys_rst(reset_n)
    );
endmodule
