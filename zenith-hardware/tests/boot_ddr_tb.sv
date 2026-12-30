`timescale 1ns / 1ps

// boot_tb with main memory behind the AXI bridge, as on the board
module boot_ddr_tb;
    boot_tb #(.EXTERNAL_RAM(1'b1)) boot();
endmodule
