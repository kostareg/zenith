# Board pins of zenith-pcba (XC7K160T-FBG676). DDR3 pins are constrained by the MIG IP.
# -quiet: ports that the top level does not declare yet are skipped.
set_property CFGBVS VCCO [current_design]
set_property CONFIG_VOLTAGE 3.3 [current_design]
set_property -quiet -dict {PACKAGE_PIN C16 IOSTANDARD LVCMOS33} [get_ports -quiet ps1_1]
set_property -quiet -dict {PACKAGE_PIN B16 IOSTANDARD LVCMOS33} [get_ports -quiet ps1_5]
set_property -quiet -dict {PACKAGE_PIN A18 IOSTANDARD LVCMOS33} [get_ports -quiet ps2_1]
set_property -quiet -dict {PACKAGE_PIN A19 IOSTANDARD LVCMOS33} [get_ports -quiet ps2_5]
set_property -quiet -dict {PACKAGE_PIN K25 IOSTANDARD LVCMOS33} [get_ports -quiet sd_clk]
set_property -quiet -dict {PACKAGE_PIN K26 IOSTANDARD LVCMOS33} [get_ports -quiet sd_cmd]
set_property -quiet -dict {PACKAGE_PIN R26 IOSTANDARD LVCMOS33} [get_ports -quiet sd_d0]
set_property -quiet -dict {PACKAGE_PIN P26 IOSTANDARD LVCMOS33} [get_ports -quiet sd_d1]
set_property -quiet -dict {PACKAGE_PIN M25 IOSTANDARD LVCMOS33} [get_ports -quiet sd_d2]
set_property -quiet -dict {PACKAGE_PIN L25 IOSTANDARD LVCMOS33} [get_ports -quiet sd_d3]
set_property -quiet -dict {PACKAGE_PIN P24 IOSTANDARD LVCMOS33} [get_ports -quiet sd_det]
set_property -quiet -dict {PACKAGE_PIN V22 IOSTANDARD LVCMOS33} [get_ports -quiet spd_scl]
set_property -quiet -dict {PACKAGE_PIN U22 IOSTANDARD LVCMOS33} [get_ports -quiet spd_sda]
set_property -quiet -dict {PACKAGE_PIN N24 IOSTANDARD LVCMOS33} [get_ports -quiet uart_rx]
set_property -quiet -dict {PACKAGE_PIN N26 IOSTANDARD LVCMOS33} [get_ports -quiet uart_tx]
set_property -quiet -dict {PACKAGE_PIN H13 IOSTANDARD LVCMOS33} [get_ports -quiet vga_b0]
set_property -quiet -dict {PACKAGE_PIN J11 IOSTANDARD LVCMOS33} [get_ports -quiet vga_b1]
set_property -quiet -dict {PACKAGE_PIN G10 IOSTANDARD LVCMOS33} [get_ports -quiet vga_g0]
set_property -quiet -dict {PACKAGE_PIN G9 IOSTANDARD LVCMOS33} [get_ports -quiet vga_g1]
set_property -quiet -dict {PACKAGE_PIN J13 IOSTANDARD LVCMOS33} [get_ports -quiet vga_g2]
set_property -quiet -dict {PACKAGE_PIN J10 IOSTANDARD LVCMOS33} [get_ports -quiet vga_hs]
set_property -quiet -dict {PACKAGE_PIN H9 IOSTANDARD LVCMOS33} [get_ports -quiet vga_r0]
set_property -quiet -dict {PACKAGE_PIN H8 IOSTANDARD LVCMOS33} [get_ports -quiet vga_r1]
set_property -quiet -dict {PACKAGE_PIN G14 IOSTANDARD LVCMOS33} [get_ports -quiet vga_scl]
set_property -quiet -dict {PACKAGE_PIN H12 IOSTANDARD LVCMOS33} [get_ports -quiet vga_sda]
set_property -quiet -dict {PACKAGE_PIN H14 IOSTANDARD LVCMOS33} [get_ports -quiet vga_vs]

# 200 MHz oscillator (Y1), LVDS, AC coupled. The controller takes a buffered clock:
#   IBUFDS (DIFF_TERM="FALSE") -> BUFG -> both sys_clk_i and clk_ref_i of mig_7series_0.
# design/board_top.sv does this.
set_property -quiet -dict {PACKAGE_PIN AB11 IOSTANDARD DIFF_SSTL15} [get_ports -quiet sys_clk_p]
set_property -quiet -dict {PACKAGE_PIN AC11 IOSTANDARD DIFF_SSTL15} [get_ports -quiet sys_clk_n]
create_clock -quiet -period 5.000 [get_ports -quiet sys_clk_p]

# the card drives DAT0 only while it is selected
set_property -quiet PULLUP true [get_ports -quiet sd_d0]
set_false_path -quiet -from [get_ports -quiet sd_d0]
set_false_path -quiet -to [get_ports -quiet {sd_clk sd_cmd sd_d3}]

# serial and PS/2 lines have no timing relationship to the clock; the design synchronises its inputs
set_false_path -quiet -from [get_ports -quiet {uart_rx ps1_1 ps1_5}]
set_false_path -quiet -to [get_ports -quiet uart_tx]

# VGA: 148.5 MHz pixels. The display has no timing relationship to the FPGA's clocks.
set_property -quiet SLEW FAST [get_ports -quiet vga_*]
set_false_path -quiet -to [get_ports -quiet {vga_r0 vga_r1 vga_g0 vga_g1 vga_g2 vga_b0 vga_b1 vga_hs vga_vs}]

# Crossings between the controller's user clock and the pixel clock go through synchronisers
# and Gray-coded pointers: bound their delay instead of timing them. The clocks exist only
# once the controller is in the netlist, so synthesis skips these.
set_max_delay -quiet -datapath_only 6.700 \
    -from [get_clocks -quiet -of_objects [get_pins -quiet ddr3/ui_clk]] \
    -to [get_clocks -quiet -of_objects [get_pins -quiet pixel_mmcm/CLKOUT0]]
set_max_delay -quiet -datapath_only 6.700 \
    -from [get_clocks -quiet -of_objects [get_pins -quiet pixel_mmcm/CLKOUT0]] \
    -to [get_clocks -quiet -of_objects [get_pins -quiet ddr3/ui_clk]]
