`timescale 1ns / 1ps

// the address map, see docs/v0.1.0.md
package soc_pkg;
    localparam logic [63:0] ROM_BASE      = 64'hFFFF_FFFF_F000_0000;
    localparam logic [63:0] KEYBOARD_BASE = 64'hFFFF_FFFF_FFA0_0000;
    localparam logic [63:0] UART_BASE     = 64'hFFFF_FFFF_FFA0_1000;
    localparam logic [63:0] DISK_BASE     = 64'hFFFF_FFFF_FFA0_1100;
    localparam logic [63:0] DISK_BUFFER_BASE = 64'hFFFF_FFFF_FFA0_1200;
    localparam logic [63:0] FB_BASE       = 64'hFFFF_FFFF_FFA0_1400;
    // the pixels are the top of RAM, from the address in the low 30 bits of this one
    localparam logic [63:0] FB_PIXEL_BASE = 64'hFFFF_FFFF_FFA1_1400;
    localparam logic [31:0] FB_RESOLUTION = {16'd1080, 16'd1920};
    localparam logic [63:0] MMIO_MASK     = ~64'hF;   // four registers per device
endpackage
