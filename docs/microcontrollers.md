# Microcontrollers

Blood builds programs for Cortex-M4, Cortex-M0 and Cortex-M0+ chips with no operating system. It has targets for seven nRF52
chips, and a package can describe other chips and boards.

## nRF52 targets

| Short name | Canonical LLVM triple | Tested in |
| --- | --- | --- |
| `nrf52805` | `thumbv7em-nrf52805-none-eabi` | QEMU |
| `nrf52810` | `thumbv7em-nrf52810-none-eabi` | QEMU |
| `nrf52811` | `thumbv7em-nrf52811-none-eabi` | QEMU |
| `nrf52820` | `thumbv7em-nrf52820-none-eabi` | QEMU |
| `nrf52832` | `thumbv7em-nrf52832-none-eabihf` | QEMU |
| `nrf52833` | `thumbv7em-nrf52833-none-eabihf` | QEMU |
| `nrf52840` | `thumbv7em-nrf52840-none-eabihf` | QEMU, and on a RAK4631 board |

Their outputs are `exe` and `ir`.

## Images

- The nRF52 targets link a complete flash image with `ld.lld` (on macOS, `brew install lld`) and write Intel HEX beside the ELF: `app.elf` and `app.hex`. By default the image starts at address 0, so it replaces a bootloader or SoftDevice.
- RAM holds the stack at the bottom, an eighth of the chip's RAM, then data, then a heap that fills the rest. `nrf52832` is the 512 KiB part (xxAA). A trap or a fault stops the core; `__blood_last_trap` holds the trap for a debugger.
- Start-up applies Nordic's errata fixes for production silicon and copies `UICR.APPROTECT` to `APPROTECT.DISABLE`, which later revisions need before a debugger can connect.
- `std.ffi.mmio` reads and writes device registers, and [`nrf52840`](../pkg/nrf52840/README.md) names that chip's. `std.ffi.irq` enables interrupts and sleeps until one is pending; they stay masked, so the program handles each one in its own loop.
- `bare_metal: Link { ld_flags: [..] }` in the package's `ffi` moves the image. It takes `--defsym=NAME=NUMBER` for `__blood_flash_start` (a multiple of 512), `__blood_flash_end`, `__blood_ram_start`, `__blood_ram_end`, `__blood_stack_bytes`, and `__blood_reset_on_trap` (1 restarts the chip after a trap or fault). An image that starts above address 0 on an nRF52820, 833 or 840 also gets a UF2 file, `app.uf2`, for a USB bootloader.
- The runtime computes `f64` in software, and `f32` too on the nRF52805, 810, 811 and 820, which have no FPU. No nRF52 has vector registers, so a `simd` value is worked on byte by byte; [`std.cpu.has_vectors()`](../std/cpu/lib.blood) is `false` there, and the code behind it is left out of the image. So is `std.cpu.has_large_stack()`, and the sort functions then work without large tables on the stack. Interrupt handler functions, calls into a SoftDevice, by-value C records and OS services such as files and threads are not supported.
- [`examples/nrf52-blink/`](../examples/nrf52-blink/README.md) is a complete program.

## Targets from a package

A package can describe a microcontroller that Blood has no target for, when Blood has its core. This is all of a package for ST's
STM32F405:

```blood
Package {
    name: "stm32f405"
    targets: [
        Target {
            name: "stm32f405"
            cpu: .CortexM4F
            flash: Memory { origin: 0x0800_0000, bytes: 0x10_0000 }
            ram: Memory { origin: 0x2000_0000, bytes: 0x2_0000 }
            interrupts: 82
        },
    ]
}
```

A project that has this package as a workspace member or a dependency builds for the chip with
`blood build --target stm32f405`. The triple is `thumbv7em-stm32f405-none-eabihf`, with the target's name in the middle.
The outputs are `exe` and `ir`, and the [notes on images](#images) apply, apart from Nordic's fixes. The compiler
reads the description and runs no code from the package.

| Field | Meaning |
| --- | --- |
| `name` | A lowercase letter, then lowercase letters, digits or `_`. Blood's own target names and words used in triples are refused, and so is a name that two packages describe. |
| `cpu` | `.CortexM4F` for a Cortex-M4 with the single-precision FPU, `.CortexM4` for one without it, or `.CortexM0Plus` for a Cortex-M0 or Cortex-M0+ |
| `flash`, `ram` | `Memory { origin, bytes }`. The vector table is at the start of flash. Give one contiguous block of RAM. |
| `interrupts` | How many interrupts the chip has after the 16 core exceptions, at most 112, or 32 on a Cortex-M0 or Cortex-M0+ |
| `uf2_family` | Optional. The chip's UF2 family ID, for a UF2 file when the image starts above `flash.origin` |
| `startup` | Optional. Register writes to make right after reset, in order, before any RAM is set up |
| `revision` | Optional. Where the chip keeps its silicon revision, for writes that only some revisions need |

The two larger cores are tested in QEMU on an nRF52 and an STM32F405, and `.CortexM0Plus` on a micro:bit, whose nRF51822 has
a Cortex-M0. That core has no instructions for division, 64-bit products or atomic changes, so the runtime does them in
software, atomic changes with interrupts masked. An RP2040 needs a boot block with a checksum at the start of its flash,
which Blood does not write.

A board names the target it is built on, and the part of the memory that its bootloader leaves to the program:

```blood
Target {
    name: "rak4631"
    base: "nrf52840"
    flash: Memory { origin: 0x2_6000, bytes: 0xC_7000 }
    ram: Memory { origin: 0x2000_6000, bytes: 0x3_A000 }
}
```

`base` is one of Blood's microcontrollers or a target from a package, which can have a `base` too. It supplies everything
else, so `name`, `flash` and `ram` are the only other fields. A range that is left out stays as it is in the base, and
every range has to be inside the chip's memory. `--defsym` still moves an image. [`examples/rak4631-blink/`](../examples/rak4631-blink/README.md)
has a complete board package.

Numbers are decimal or `0x` literals. Each entry of `startup` is a `Write { change, from, to }`. The optional `from` and
`to` are the first and last revision that gets it, and they need `revision: Revision { at: ADDRESS }`. `change` is one of:

| Change | Effect |
| --- | --- |
| `.Set { to, value }` | Writes `value` to the register at `to` |
| `.SetBits { to, bits }` | Sets `bits` and keeps the others |
| `.Copy { to, from, mask, shift }` | Reads `from`, keeps the bits in `mask`, shifts them right by `shift` and writes the result |
| `.CopyWords { to, from, count }` | Copies `count` 32-bit words |
| `.KeepOnly { to, bits }` | When any of `bits` is set, writes `~bits`; for flags that a 1 bit clears |

`Revision` also takes `blank: Blank { when_blank, at, shift, mask }`, for parts whose revision register can be empty: when
the word at `when_blank` is `0xFFFF_FFFF`, the revision is the word at `at`, shifted right by `shift`, with the bits in
`mask`.
