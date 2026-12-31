# Routed board notes

Board: 128 x 114 mm, 8 layers, JLC08161H-2116 stackup.
Layers: F.Cu signal, In1 GND, In2 signal, In3 GND, In4 power, In5 signal, In6 GND, B.Cu signal.

## Check results (kicad-cli, all severities)
- 0 unconnected, no shorts, clearance, hole clearance or hole-to-hole violations.
- USB1: pads A4, A9, B1 and B12 are 0.1 mm shorter than GCT's recommended layout at the locating-hole end,
  to keep 0.2 mm hole clearance.
- Warnings remain, among them dangling vias and track ends, one isolated copper island and silkscreen overlaps.
- The locating holes of CN1 were changed to non-plated on the board only, not in the library.

## Power copper
Estimated with a resistance model of the copper, using the loads in [schematic-review.md](schematic-review.md).
It is not a power integrity simulation.

| Net | Drop at the load | Notes |
|---|---|---|
| VCC1.0 | 13 mV | pours on F.Cu and B.Cu beside the In4 plane |
| VTT | 9 mV | B.Cu and F.Cu pours; U15 VOSNS has its own inner-layer track from CN1 |
| VCC5.0 | 21 mV | |
| VBUS_USB, VBUS_EXT | 162, 120 mV | about 15 C track rise at 2.4 A |

Single vias still carry about 0.8 to 1.3 A on VBUS_USB, VBUS_EXT, VCC5.0 (at U17) and VTT, where there is no
room for more.

## DDR3 length matching (includes FPGA package delay; 6.85 ps/mm inner, 6.0 ps/mm outer)
| Group | Delay (ps) | Spread (ps) |
|---|---|---|
| Byte lane 0 | 524-528 | 4 |
| Byte lane 1 | 449-450 | 1 |
| Byte lane 2 | 441-442 | 1 |
| Byte lane 3 | 484-485 | 1 |
| Byte lane 4 | 463-464 | 1 |
| Byte lane 5 | 420-424 | 4 |
| Byte lane 6 | 476-477 | 1 |
| Byte lane 7 | 495-496 | 1 |
| Address, command, clock | 531 | 0 |

## Order options
- Filled and capped vias (some vias sit in pads).
- Vias 0.45/0.2 mm (two of 0.6/0.3 mm), minimum track and gap 0.1 mm.
- Parts on both sides.

## Not verified
Have someone experienced review this before ordering.
- No signal or power integrity simulation. Impedance values are estimates, not from the fab's calculator.
- Routed by script. Power planes, pours and regulator layouts still need a visual review.
- Some power, reference and clock traces cross the In4 power layer.
- Some passives moved during routing, including FPGA termination, reference and DCI resistors.
  Check their distance to the FPGA.
- Card slot direction is unchecked.
