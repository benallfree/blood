# Build targets

Pass a short name or an LLVM triple to `--target` on `blood build`, `blood run` or `blood profile`.
Each target is defined in `compiler/targets/builtin/` and listed in
[`registry.blood`](../compiler/targets/registry.blood).

## Supported targets

| Short name | Canonical LLVM triple | Outputs (`--emit`) | Status |
| --- | --- | --- | --- |
| `macos-arm64` | `aarch64-apple-darwin` | `exe`, `cdylib`, `staticlib`, `dylib`, `ir` | Tested in CI (macOS 15.0 floor); release binary |
| `macos-x64` | `x86_64-apple-darwin` | `exe`, `cdylib`, `dylib`, `ir` | Cross-compile only (15.0 floor; no `staticlib`, no CI) |
| `linux-x64` | `x86_64-unknown-linux-gnu` | `exe`, `cdylib`, `staticlib`, `dylib`, `ir` | Tested in CI (Ubuntu 24.04); release binary |
| `linux-arm64` | `aarch64-unknown-linux-gnu` | `exe`, `cdylib`, `staticlib`, `dylib`, `ir` | Release CI (cross-built, QEMU-smoked) |
| *(triple only)* | `x86_64-unknown-linux-musl` | `exe`, `staticlib`, `ir` | Cross-compile (needs `musl-dev` or `BLOOD_MUSL_SYSROOT`) |
| *(triple only)* | `aarch64-unknown-linux-musl` | `exe`, `staticlib`, `ir` | Cross-compile (needs `musl-dev` or `BLOOD_MUSL_SYSROOT`) |
| `windows-x64` | `x86_64-pc-windows-msvc` | `exe`, `cdylib`, `dylib`, `ir` | Experimental; tested in CI (`windows.yml`) |
| `windows-arm64` | `aarch64-pc-windows-msvc` | `exe`, `cdylib`, `dylib`, `ir` | Experimental, cross-compile only (ABI checks only) |
| `wasm32-unknown` | `wasm32-unknown-unknown` | `exe`, `cdylib`, `ir` | Tested in CI (`ui-preview`); needs `wasm-ld` |
| `wasm32-wasi` | `wasm32-wasip1` | `exe`, `cdylib`, `ir` | Cross-compile (no syscalls linked); needs `wasm-ld` |
| `ios-arm64` | `arm64-apple-ios17.4` | `staticlib`, `ir` | Cross-compile on macOS (Xcode SDK) |
| `ios-sim-arm64` | `arm64-apple-ios17.4-simulator` | `staticlib`, `ir` | Cross-compile on macOS (Xcode SDK) |
| `maccatalyst-arm64` | `arm64-apple-ios17.4-macabi` | `staticlib`, `ir` | Cross-compile on macOS (Xcode SDK) |
| `tvos-arm64` | `arm64-apple-tvos17.4` | `staticlib`, `ir` | Cross-compile on macOS (Xcode SDK) |
| `tvos-sim-arm64` | `arm64-apple-tvos17.4-simulator` | `staticlib`, `ir` | Cross-compile on macOS (Xcode SDK) |
| `visionos-arm64` | `arm64-apple-xros1.1` | `staticlib`, `ir` | Cross-compile on macOS (Xcode SDK) |
| `visionos-sim-arm64` | `arm64-apple-xros1.1-simulator` | `staticlib`, `ir` | Cross-compile on macOS (Xcode SDK) |
| `watchos-arm64` | `arm64-apple-watchos26.0` | `staticlib`, `ir` | Cross-compile on macOS (Xcode SDK; 26.0+ only) |
| `watchos-sim-arm64` | `arm64-apple-watchos10.4-simulator` | `staticlib`, `ir` | Cross-compile on macOS (Xcode SDK) |
| `android-arm64` | `aarch64-unknown-linux-android28` | `exe`, `cdylib`, `dylib`, `ir` | Cross-compile (Android NDK API 28+, no `staticlib`) |
| `nrf52805` | `thumbv7em-nrf52805-none-eabi` | `exe`, `ir` | Bare metal; start-up tested in QEMU, not on hardware; needs `ld.lld` |
| `nrf52810` | `thumbv7em-nrf52810-none-eabi` | `exe`, `ir` | Bare metal; start-up tested in QEMU, not on hardware; needs `ld.lld` |
| `nrf52811` | `thumbv7em-nrf52811-none-eabi` | `exe`, `ir` | Bare metal; start-up tested in QEMU, not on hardware; needs `ld.lld` |
| `nrf52820` | `thumbv7em-nrf52820-none-eabi` | `exe`, `ir` | Bare metal; start-up tested in QEMU, not on hardware; needs `ld.lld` |
| `nrf52832` | `thumbv7em-nrf52832-none-eabihf` | `exe`, `ir` | Bare metal; start-up tested in QEMU, not on hardware; needs `ld.lld` |
| `nrf52833` | `thumbv7em-nrf52833-none-eabihf` | `exe`, `ir` | Bare metal; start-up tested in QEMU, not on hardware; needs `ld.lld` |
| `nrf52840` | `thumbv7em-nrf52840-none-eabihf` | `exe`, `ir` | Bare metal; start-up tested in QEMU, and programs run on a RAK4631 board; needs `ld.lld` |

## Other accepted spellings

- **WebAssembly aliases:** `wasm32` maps to `wasm32-unknown-unknown`; `wasi` and `wasip1` map to `wasm32-wasip1`.
- **Linux triples:** Vendor tokens from `clang -dumpmachine`, `amd64`, and `arm64` are accepted.
- **Apple triples:** Omitted or newer versions normalize to the floor (macOS 15.0 / `darwin24`); lower `macos`/`macosx`, `darwin<N>` and Apple app versions are refused. Override macOS with `MACOSX_DEPLOYMENT_TARGET` ([defaults](blood-defaults.md#macos-version)). `arm64_32`, `arm64e` and 32-bit Apple targets are unsupported.
- **Android triples:** `android` defaults to API 28; `android<N>` is accepted for `N >= 28`. Set `ANDROID_NDK_HOME`, `ANDROID_HOME` or `BLOOD_CC` when linking.

## Notes

- `staticlib` works only for arm64 Apple and Linux ELF (glibc/musl) targets.
- Linux glibc cross-builds: if Clang lacks a sysroot, set `BLOOD_CC` to a wrapper named `clang` or `<triple>-clang` (no `.sh` suffix) passing `--target=<triple> --sysroot=<dir>` (optional `-B<gcc-dir>`).
- Linux musl isolates `c_sources` via `-nostdlibinc -isystem` (`musl-dev`, native musl, or `BLOOD_MUSL_SYSROOT`); `--emit ir` is host-free.
- Apple app targets (iOS, Mac Catalyst, tvOS, visionOS, watchOS) emit only `staticlib` and `ir`.
- `dylib` (`--emit dylib`) is a hot-reload image paired with a native `--export-rt` host built by the same Blood version.
- WebAssembly links (`exe`, `cdylib`; not `ir`) need `wasm32` Clang and `wasm-ld`; on macOS, `brew install llvm lld` or set `BLOOD_CC`/`BLOOD_WASM_LD`.
- The nRF52 targets link a complete flash image with `ld.lld` (on macOS, `brew install lld`) and write Intel HEX beside the ELF: `app.elf` and `app.hex`. By default the image starts at address 0, so it replaces a bootloader or SoftDevice.
  - RAM holds the stack at the bottom, an eighth of it, then data, then a heap that fills the rest. `nrf52832` is the 512 KiB part (xxAA). A trap or a fault stops the core; `__blood_last_trap` holds the trap for a debugger.
  - Start-up applies Nordic's errata fixes for production silicon and copies `UICR.APPROTECT` to `APPROTECT.DISABLE`, which later revisions need before a debugger can connect.
  - `std.ffi.mmio` reads and writes device registers, and [`nrf52840`](../pkg/nrf52840/README.md) names that chip's. `std.ffi.irq` enables interrupts and sleeps until one is pending; they stay masked, so the program handles each one in its own loop.
  - `bare_metal: Link { ld_flags: [..] }` in the package's `ffi` moves the image. It takes `--defsym=NAME=NUMBER` for `__blood_flash_start` (a multiple of 512), `__blood_flash_end`, `__blood_ram_start`, `__blood_ram_end`, `__blood_stack_bytes`, and `__blood_reset_on_trap` (1 restarts the chip after a trap or fault). An image that starts above address 0 on an nRF52820, 833 or 840 also gets a UF2 file, `app.uf2`, for a USB bootloader.
  - The runtime computes `f64` in software, and `f32` too on the nRF52805, 810, 811 and 820, which have no FPU. No nRF52 has vector registers, so a `simd` value is worked on byte by byte; [`std.cpu.has_vectors()`](../std/cpu/lib.blood) is `false` there, and the code behind it is left out of the image. So is `std.cpu.has_large_stack()`, and the sort functions then work without large tables on the stack. Interrupt handler functions, calls into a SoftDevice, by-value C records and OS services such as files and threads are not supported.
  - [`examples/nrf52-blink/`](../examples/nrf52-blink/README.md) is a complete program.
- See [`guide/ffi.md`](guide/ffi.md) for C library, Apple SDK and WebAssembly details, and [`windows-bootstrap.md`](windows-bootstrap.md) for Windows builds.
