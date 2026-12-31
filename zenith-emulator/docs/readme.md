# Zenith Emulator

This directory contains the C++ emulator for Zenith. It is organized as:

- `lib/zenith-emulator`: the reusable emulator library and public headers.
- `apps/zenith-emulator`: a native executable that links against the library.

## Native build

```bash
cmake --preset native-debug
cmake --build --preset native-debug
./build/native-debug/apps/zenith-emulator/zenith-emulator-app
```

Without arguments, the app executes instructions typed as hexadecimal. Given a Zelf program it runs it, printing what
the program sends over the UART, until it halts. `--disk` attaches an image to the [block device](../../docs/v0.1.0.md#block-device):

```bash
zenith-emulator-app --disk disk.img program.zlf
```

To boot as the hardware does, give it the boot ROM (assembled from `zenith-hardware/boot/loader.zasm`) and a card
image (see `tools/make_card.sh`). The app has no screen: it prints what the kernel sends over the UART, and `--type`
types on the keyboard. To use the screen and keyboard, boot the image in `zenith-web`.

```bash
zenith-assembler-app -o loader.zlf zenith-hardware/boot/loader.zasm
zenith-emulator-app --rom loader.zlf --disk card.img --type $'ls\nrun bin/hello.zlf\n'
```

`tests/fat32_test.sh` builds the toolchain and runs the FAT32, program loading and boot tests. It needs `mkfs.fat` and
`mtools`.

## WebAssembly build

Install and activate Emscripten first so the `EMSCRIPTEN` environment variable points at the SDK, then run:

```bash
emcmake cmake --preset wasm-debug
cmake --build --preset wasm-debug
cp ./build/wasm-debug/zenith-emulator.{js,wasm,d.ts} ../zenith-web/src/wasm/
```

The WebAssembly build emits `build/wasm-debug/zenith-emulator.js` and the paired `.wasm` binary. The generated module exports the embind `Emulator` class:

```ts
import createModule from "./zenith-emulator.js";

const module = await createModule();
const emulator = new module.Emulator();

emulator.reset();
emulator.step(0x04);
console.log(emulator.getRegisters());
console.log(module.Emulator.version());
```
