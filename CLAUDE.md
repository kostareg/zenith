# Zenith

A 64-bit CPU and tensor accelerator, built across the whole stack. The goal is to run a small quantized
language model (such as SmolLM) on it unaided. It is primarily a learning project. The specification is
`docs/v0.1.0.md`; progress is tracked in the table in `docs/readme.md`.

## Layout

| Directory | Contents |
|---|---|
| `zenith-hardware` | SystemVerilog CPU and SoC (Von Neumann, with tensor instructions specified) |
| `zenith-pcba` | KiCad board: Kintex-7 XC7K160T-FBG676, DDR3 SO-DIMM, VGA, PS/2, SD, USB |
| `zenith-emulator` | C++ emulator, native and WebAssembly |
| `zenith-assembler`, `zenith-compiler` | Assembler, and a C-like language (Zenith C) compiling to it |
| `zenith-kernel`, `zenith-libc` | Minimal kernel and standard library, in Zenith C |
| `zenith-web` | Web front end for the WebAssembly emulator |

## Building and testing

- `nix develop` provides CMake, Ninja, Bun, emsdk, PeakRDL and Verilator. Vivado and KiCad are separate.
- Assembler, compiler, emulator: in the directory, `cmake --preset native-debug && cmake --build --preset native-debug`,
  then `ctest --test-dir build/native-debug --output-on-failure` where there are tests.
- Hardware: in `zenith-hardware`, `make test` (Verilator) and `make build` (Vivado batch, checks timing).
- CI is in `.github/workflows` and runs on pushes to `main` and on pull requests.

## Hardware state (2026-12-31)

- The CPU runs programs from DDR3 through an AXI bridge to the memory controller, on its 125 MHz user clock.
  A boot ROM loads `KERNEL.ZLF`, a shell, from the FAT32 card into memory at 0x80000; the stack grows down from there.
  `tools/make_card.sh` writes a card image. The shell copies its output to the UART, for tests without a display.
- VGA: 1920x1080 at 60 Hz from a framebuffer in the top of DDR3 (from 0x3FA11400), cleared by hardware at reset.
- Peripherals in RTL: PS/2 keyboard (scan code set 2 to USB HID codes), UART, and a read-only block device
  on an SD card in SPI mode. Unmapped addresses read zero. There are no traps yet; divide by zero leaves `rd` unchanged, as in the emulator.
- Multiply and divide take several cycles. The emulator's memory is 1 MiB.
- `board_top`, with the SD controller and VGA, meets timing in Vivado. Nothing has run on a physical board.
- Tensor instructions run in the emulator and in RTL simulation (`design/tensor_unit.sv`). `tld`/`tsd` take 16
  accesses of 8 bytes, far too slow for a model; a full-width DDR3 path is the next step. Zenith C cannot emit them.
  `tests/programs/tensor.zasm` and its expected bytes are shared by the RTL and emulator tests.
- Not in RTL: system instructions, mouse, SD writes.
- `zenith-libc` reads FAT32 (`fat32.h`) and runs programs from the card (`exec.h`); test both with
  `zenith-emulator/tests/fat32_test.sh`, and in simulation with `make test`.

## PCB state

- Placed and routed on 8 layers (128 x 114 mm). DRC: no unconnected items, clearance or hole errors; other
  warnings remain. DDR3 is length matched. Read `zenith-pcba/docs/routing.md` and `schematic-review.md` before
  ordering: no signal or power simulation was done (power drops are script estimates), and it was routed by script.
- Pin assignments are in `zenith-pcba/docs/mig/` and `zenith-hardware/constraints/board.xdc`; keep them in step.
- Do not hand-edit KiCad files as text.

## Recent work

- **PCB:** completed the schematic (power rails, configuration, clocks, DDR3 on the XC7K160T), then placed
  and routed the board.
- **RTL SoC (`ak/rtl-soc`, merged):** Verilator tests and batch build; memory bus and block RAM; multi-cycle
  multiply and divide; boot ROM, UART and keyboard; DDR3 execution; PS/2 decoding.
