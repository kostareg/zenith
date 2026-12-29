# Schematic review before layout (checkpoint A)

## What changed

- **FPGA:** XC7K70T to XC7K160T, same FBG676 footprint. The K70T has no I/O in bank 32. The free Vivado edition builds a test bitstream for the K160T.
- **DDR3:** banks 32 (DQ 0-31), 33 (address, control, clock) and 34 (DQ 32-63), all at 1.5 V. Pins come from the MIG generator ([mig/mig_a_k160t.prj](mig/mig_a_k160t.prj), [mig/ddr3_pinout_k160t.xdc](mig/ddr3_pinout_k160t.xdc)). Controller speed is unchanged (DDR3-1000).
- **Clock:** one 200 MHz LVDS oscillator (Y1), AC coupled into AB11/AC11. The design buffers it and feeds both the system and reference clock inputs of the controller (see [mig/board_pins.xdc](mig/board_pins.xdc)).
- **Other pins:** VGA, SD, PS/2, UART and the module's SPD bus are on 3.3 V banks ([mig/board_pins.xdc](mig/board_pins.xdc)).
- **5 V input:** a second USB-C socket (USB2, power only). A TPS2121 switch (U17) uses it when present and otherwise the data socket, blocks back-feeding, and cuts off either input above about 5.9 V. The data socket input is used only if the source advertises 3 A (U18, U19).
- **1.0 V regulator:** TPS54618 (U11) with external compensation, sized for the FPGA's bulk capacitors. My loop model gives about 14 kHz crossover and 70 to 83 degrees phase margin.
- **Power:** new 1.0 V, 1.8 V, 1.5 V rails and VTT/VREF. Order: 1.0 V, then 1.8 V, then 1.5 V and 3.3 V, chained through power-good.
- **Configuration:** 128 Mbit QSPI flash (master SPI, M[2:0]=001), PROGRAM button.
- **Decoupling:** UG483 table 2-3 for the FPGA, plus capacitors at the module socket and logic chips.
- **Unused transceivers:** grounded or left open as UG476 table 5-7 says.

Checked: every FPGA ball and new part pin in the netlist matches the intended table, and old connections between other parts are unchanged.
ERC still reports: 4 loose text labels (already there), 23 "input not driven" on passive parts whose library pins are typed as inputs, and pin-type warnings from library symbols and grounded FPGA pins.

## Power budget (my estimate, not from Xilinx Power Estimator)

| Rail | Load | Power |
|---|---|---|
| 1.0 V | FPGA core, 2 A | 2.0 W |
| 1.8 V | FPGA auxiliary, 0.4 A | 0.7 W |
| 1.5 V + VTT | module and DDR3 banks, 2.3 A | 3.5 W |
| 3.3 V | FPGA I/O, flash, USB bridge, SD, 1 A | 3.3 W |
| 5 V direct | VGA, PS/2 | 1.0 W |

With converter losses this is about **12 W, or 2.4 A at 5 V**. Power it from a 3 A source on USB2. The USB-C sockets have only the 5.1 kohm resistors, so they do not check how much the source offers.

## Open points

1. **Regulator check:** the 1.0 V loop figures come from a simplified model (nominal capacitor values, datasheet gains). Measure load-step response on the first board.
2. **USB power:** U18 (LM393) watches the data socket's CC pins and lets U17 pass its power only when the source advertises 3 A. On a weaker port (a plain computer USB port) the board stays unpowered from that socket; plug a 3 A supply into the power socket and use the data socket for data. U17 still limits at about 4.5 A.
3. **Oscillator:** pinout checked against Epson's datasheet (X1G0042410024); the footprint is now Epson's recommended land pattern, and its supply is filtered by FB1 and 10 µF plus 100 nF.
4. **Not done:** signal and power integrity simulation. Have someone experienced review before ordering.
5. **RTL:** `design/board_top.sv` connects the clock and DDR3. The processor is not in it: `memory_controller.sv` has its body commented out, so a design containing it cannot be implemented.
6. **Layout of the new sheets:** parts are on a plain grid, connected by named labels.

## New parts

Stock was checked only against the local JLCPCB database copy.

| Value | Qty | LCSC | Footprint | References |
|---|---|---|---|---|
| 100n | 37 | C1525 | C_0402_1005Metric | C25, C30, C34, C38, C49, C51, C52, C53, C54, C78, C79, C80, C81, C82, C83, C84, C85, C86, C89, C90, C92, C93, C94, C95, C96, C97, C98, C99, C100, C101, C102, C103, C104, C105, C106, C203, C204 |
| 100u | 2 | C90143 | C_1210_3225Metric | C63, C77 |
| 10n | 8 | C15195 | C_0402_1005Metric | C55, C56, C57, C58, C59, C60, C200, C202 |
| 10u | 7 | C15850 | C_0805_2012Metric | C28, C29, C44, C45, C87, C88, C91 |
| 1n | 1 | C1523 | C_0402_1005Metric | C43 |
| 1u | 2 | C52923 | C_0402_1005Metric | C33, C107 |
| 22u | 10 | C45783 | C_0805_2012Metric | C22, C23, C24, C32, C35, C36, C37, C46, C47, C48 |
| 330p | 1 | C106206 | C_0402_1005Metric | C201 |
| 330u | 2 | C116744 | CP_EIA-7343-31_Kemet-D | C61, C62 |
| 3n3 | 1 | C26404 | C_0402_1005Metric | C31 |
| 47u | 12 | C77101 | C_1210_3225Metric | C26, C27, C39, C40, C41, C42, C67, C68, C69, C74, C75, C76 |
| 4u7 | 10 | C98195 | C_0805_2012Metric | C50, C64, C65, C66, C70, C71, C72, C73, C205, C206 |
| 1uH | 3 | C602028 | IND-SMD_L4.0-W4.0 | L3, L4, L5 |
| 100R | 1 | C25076 | R_0402_1005Metric | R54 |
| 100k | 4 | C25741 | R_0402_1005Metric | R33, R35, R36, R39 |
| 10k | 10 | C25744 | R_0402_1005Metric | R40, R41, R55, R56, R57, R58, R203, R209, R211, R213 |
| 124k | 1 | C2933070 | R_0402_1005Metric | R34 |
| 16k9 | 1 | C2929989 | R_0402_1005Metric | R205 |
| 1k | 4 | C11702 | R_0402_1005Metric | R50, R51, R52, R53 |
| 200k | 1 | C25764 | R_0402_1005Metric | R204 |
| 20k | 2 | C25765 | R_0402_1005Metric | R38, R201 |
| 22k1 | 1 | C163478 | R_0402_1005Metric | R214 |
| 2k55 | 1 | C2998047 | R_0402_1005Metric | R202 |
| 30k | 3 | C25776 | R_0402_1005Metric | R37, R200, R208 |
| 330R | 1 | C25104 | R_0402_1005Metric | R49 |
| 45k3 | 2 | C2933099 | R_0402_1005Metric | R210, R212 |
| 4k7 | 8 | C25900 | R_0402_1005Metric | R42, R43, R44, R45, R46, R47, R48, R63 |
| 5k1 | 2 | C25905 | R_0402_1005Metric | R206, R207 |
| 80R6 | 4 | C25134 | R_0402_1005Metric | R59, R60, R61, R62 |
| PROGRAM | 1 | C49393646 | SW-SMD_4P-L5.2-W5.2-P3.70-LS6.4_UK-B0233XX | SW2 |
| 5V power | 1 | C456012 | TYPE-C-SMD_TYPE-C-6P_1 | USB2 |
| TPS2121 | 1 | C485916 | VQFN-HR-12_L2.5-W2.0-P0.50-BL | U17 |
| TPS51200DRC | 1 | C34771 | VSON-10-1EP_3x3mm_P0.5mm_EP1.65x2.4mm | U15 |
| TPS54618 | 1 | C183201 | WQFN-16_L3.0-W3.0-P0.50-BL-EP | U11 |
| TPS566238P | 1 | C2876603 | QFN-9_L2.0-W1.5-P0.50-TL_TPS566238PRQFR | U13 |
| TPS62130A | 1 | C337502 | VQFN-16-1EP_3x3mm_P0.5mm_EP1.68x1.68mm_ThermalVias | U14 |
| W25Q128JVSIQ | 1 | C97521 | SOIC-8_5.3x5.3mm_P1.27mm | U16 |
| 200MHz LVDS | 1 | C1988851 | zenith-pcba:OSC_Epson_SG3225_6pin | Y1 |
| LM393 | 1 | C7955 | SOIC-8 | U18 |
| TL431 | 1 | C23892 | SOT-23 | U19 |
| 600R@100MHz ferrite | 1 | C1002 | 0603 | FB1 |

U18 and U19 also add passives: R300 to R305 and C300 to C302 around the USB current check, and C303 (10 µF) after FB1.
