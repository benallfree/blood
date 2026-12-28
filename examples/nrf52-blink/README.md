# Blink an LED on an nRF52840

A program for Nordic's nRF52840 with no operating system and no heap. It toggles pin P0.13, which
is LED1 on the PCA10056 development kit. For another board, change `LED` in `main.blood`.

```sh
cd examples/nrf52-blink
blood build --target nrf52840 -o blink.elf
```

This needs `ld.lld` (on macOS, `brew install lld`). It writes `blink.elf` for a debugger and
`blink.hex` for a flash tool. Both hold a complete image that starts at address 0, so flashing one
replaces any bootloader or SoftDevice on the chip.

To keep a bootloader, tell the linker where your part of flash and RAM starts. Boards with Adafruit's
UF2 bootloader and SoftDevice S140 v6 use these addresses; other versions differ, so check yours:

```blood
ffi: Ffi {
    bare_metal: Link {
        ld_flags: ["--defsym=__blood_flash_start=0x26000", "--defsym=__blood_ram_start=0x20006000"]
    }
}
```

The build then also writes `blink.uf2`, which you copy to the board's USB drive.

| File | What it shows |
|---|---|
| `package.blood` | `ffi: Ffi {}`, which lets the program use `std.Unsafe` |
| `main.blood` | Register writes with `std.ffi.mmio` |
