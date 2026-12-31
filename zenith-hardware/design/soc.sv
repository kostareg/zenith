`timescale 1ns / 1ps

/**
 * @brief processor, memories and peripherals
 *
 * @param RAM_BYTES         size of the RAM at address 0
 * @param EXTERNAL_RAM      reach the RAM over ram_req/ram_rsp instead of using block RAM
 * @param ROM_BYTES         size of the boot ROM
 * @param ROM_FILE          $readmemh file of 64-bit words for the boot ROM
 * @param RESET_PC          address of the first instruction
 * @param UART_CLKS_PER_BIT clock cycles per serial bit
 * @param SD_POWER_UP       clock cycles the SD card is given after reset
 */
module soc
    import bus_pkg::*;
    import soc_pkg::*;
#(
    parameter int unsigned RAM_BYTES = 1 << 20,
    parameter bit          EXTERNAL_RAM = 1'b0,
    parameter int unsigned ROM_BYTES = 4096,
    parameter              ROM_FILE = "",
    parameter logic [63:0] RESET_PC = 64'd0,
    parameter int unsigned UART_CLKS_PER_BIT = 125_000_000 / 115_200,
    parameter int unsigned SD_POWER_UP = 125_000
) (
    input  logic clock,
    input  logic reset,
    input  logic ps2_clock,
    input  logic ps2_data,
    input  logic uart_rx,
    output logic uart_tx,
    output logic sd_clk,
    output logic sd_mosi,
    input  logic sd_miso,
    output logic sd_cs_n,
    output bus_req_t ram_req,
    input  bus_rsp_t ram_rsp
);
    localparam int DEVICES = 6;
    localparam int RAM = 0, ROM = 1, KEYBOARD = 2, UART = 3, DISK = 4, DISK_BUFFER = 5;

    bus_req_t bus_req;
    bus_rsp_t bus_rsp;
    bus_req_t device_req [DEVICES];
    bus_rsp_t device_rsp [DEVICES];

    cpu #(.RESET_PC(RESET_PC)) processor (
        .clock(clock),
        .reset(reset),
        .bus_req(bus_req),
        .bus_rsp(bus_rsp)
    );

    bus_interconnect #(
        .DEVICES(DEVICES),
        // one entry per device, the first in the list is the highest index
        .BASE({DISK_BUFFER_BASE, DISK_BASE, UART_BASE, KEYBOARD_BASE, ROM_BASE, 64'd0}),
        .MASK({~64'h1FF, MMIO_MASK, MMIO_MASK, MMIO_MASK, ~64'(ROM_BYTES - 1), ~64'(RAM_BYTES - 1)})
    ) bus (
        .clock(clock),
        .reset(reset),
        .bus_req(bus_req),
        .bus_rsp(bus_rsp),
        .device_req(device_req),
        .device_rsp(device_rsp)
    );

    if (EXTERNAL_RAM) begin : external_ram
        assign ram_req = device_req[RAM];
        assign device_rsp[RAM] = ram_rsp;
    end else begin : block_ram
        assign ram_req = '0;
        bram #(.BYTES(RAM_BYTES)) ram (
            .clock(clock),
            .reset(reset),
            .bus_req(device_req[RAM]),
            .bus_rsp(device_rsp[RAM])
        );
    end

    bram #(.BYTES(ROM_BYTES), .READ_ONLY(1'b1), .INIT_FILE(ROM_FILE)) rom (
        .clock(clock),
        .reset(reset),
        .bus_req(device_req[ROM]),
        .bus_rsp(device_rsp[ROM])
    );

    logic kb_psel, kb_penable, kb_pwrite, kb_pready;
    logic [3:0] kb_paddr;
    logic [31:0] kb_pwdata, kb_prdata;
    bus_to_apb keyboard_bridge (
        .clock(clock),
        .reset(reset),
        .bus_req(device_req[KEYBOARD]),
        .bus_rsp(device_rsp[KEYBOARD]),
        .apb_psel(kb_psel),
        .apb_penable(kb_penable),
        .apb_pwrite(kb_pwrite),
        .apb_paddr(kb_paddr),
        .apb_pwdata(kb_pwdata),
        .apb_pready(kb_pready),
        .apb_prdata(kb_prdata)
    );
    keyboard kbd (
        .clock(clock),
        .reset(reset),
        .ps2_clock(ps2_clock),
        .ps2_data(ps2_data),
        .s_apb_psel(kb_psel),
        .s_apb_penable(kb_penable),
        .s_apb_pwrite(kb_pwrite),
        .s_apb_paddr(kb_paddr),
        .s_apb_pwdata(kb_pwdata),
        .s_apb_pready(kb_pready),
        .s_apb_prdata(kb_prdata),
        .s_apb_pslverr()
    );

    logic uart_psel, uart_penable, uart_pwrite, uart_pready;
    logic [3:0] uart_paddr;
    logic [31:0] uart_pwdata, uart_prdata;
    bus_to_apb uart_bridge (
        .clock(clock),
        .reset(reset),
        .bus_req(device_req[UART]),
        .bus_rsp(device_rsp[UART]),
        .apb_psel(uart_psel),
        .apb_penable(uart_penable),
        .apb_pwrite(uart_pwrite),
        .apb_paddr(uart_paddr),
        .apb_pwdata(uart_pwdata),
        .apb_pready(uart_pready),
        .apb_prdata(uart_prdata)
    );
    uart #(.CLKS_PER_BIT(UART_CLKS_PER_BIT)) serial (
        .clock(clock),
        .reset(reset),
        .rx(uart_rx),
        .tx(uart_tx),
        .s_apb_psel(uart_psel),
        .s_apb_penable(uart_penable),
        .s_apb_pwrite(uart_pwrite),
        .s_apb_paddr(uart_paddr),
        .s_apb_pwdata(uart_pwdata),
        .s_apb_pready(uart_pready),
        .s_apb_prdata(uart_prdata),
        .s_apb_pslverr()
    );

    sd_card #(.POWER_UP(SD_POWER_UP)) disk (
        .clock(clock),
        .reset(reset),
        .sd_clk(sd_clk),
        .sd_mosi(sd_mosi),
        .sd_miso(sd_miso),
        .sd_cs_n(sd_cs_n),
        .reg_req(device_req[DISK]),
        .reg_rsp(device_rsp[DISK]),
        .buffer_req(device_req[DISK_BUFFER]),
        .buffer_rsp(device_rsp[DISK_BUFFER])
    );
endmodule
