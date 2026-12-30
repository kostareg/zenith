# Routed board notes

Board: 128 x 114 mm, 8 layers, JLC08161H-2116 stackup.
Layers: F.Cu signal, In1 GND, In2 signal, In3 GND, In4 power, In5 signal, In6 GND, B.Cu signal.

## Check results (kicad-cli, error severity)
- 0 unconnected, 0 schematic parity issues, no shorts or clearance errors.
- 4 hole clearance errors: USB1 pads to its own locating holes (0.14 and 0.18 mm, rule 0.2 mm).
  This is the footprint's geometry. Compare with the connector drawing or ask the fab.
- The locating holes of USB1 and CN1 were changed to non-plated on the board only, not in the library.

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
- Vias 0.45/0.2 mm, minimum track and gap 0.1 mm.
- Parts on both sides.

## Not verified
Have someone experienced review this before ordering.
- No signal or power integrity simulation. Impedance values are estimates, not from the fab's calculator.
- Routed by script. Power planes and regulator current paths need a visual review: the plane regions
  are generated, and regulator copper is only as wide as the router could fit.
- Some power, reference and clock traces cross the In4 power layer.
- Some passives moved during routing, including FPGA termination, reference and DCI resistors.
  Check their distance to the FPGA.
- Card slot direction is unchecked.
