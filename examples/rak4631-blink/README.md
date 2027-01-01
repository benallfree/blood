# Blink the LEDs of a RAK4631

RAKwireless's RAK4631 module is an nRF52840 with a UF2 bootloader. `rak4631/` is a package that describes it as a build
target, and `blink/` is a program that alternates the green and blue LEDs on a WisBlock base board.

From the root of a Blood checkout, copy both and the chip's register package into a workspace of their own and build there:

```sh
work=$(mktemp -d)
cp -R pkg/nrf52840 examples/rak4631-blink/rak4631 examples/rak4631-blink/blink "$work"
echo 'Workspace { members: ["nrf52840", "rak4631", "blink"] }' > "$work/workspace.blood"
cd "$work"
blood build --target rak4631 blinky.main -o blink.elf
```

This needs `ld.lld` (on macOS, `brew install lld`). To put the program on the board, press its reset button twice quickly
and copy `blink.uf2` to the USB drive that appears.

The program goes from `0x26000` to `0xED000` in flash and uses RAM from `0x20006000`. That leaves room for Adafruit's
bootloader with SoftDevice S140 v6.

| File | What it shows |
|---|---|
| `rak4631/package.blood` | The board as a target: its chip, and the memory its bootloader leaves free |
| `rak4631/board.blood` | The names of the LED pins |
| `blink/main.blood` | Using both |

[`docs/microcontrollers.md`](../../docs/microcontrollers.md) has the rules for describing a board or a chip.
