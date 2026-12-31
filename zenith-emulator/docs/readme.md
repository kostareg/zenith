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

`tests/fat32_test.sh` builds the toolchain and runs the FAT32 and program loading tests. It needs `mkfs.fat` and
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
