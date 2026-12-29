# nrf52840

The device registers of Nordic's nRF52840 by name, with their bit fields, named values and interrupt
numbers, for programs built with `--target nrf52840`.

```blood
let port = nrf52840.gpio.P0
port.pin_cnf(11).set(nrf52840.gpio.PIN_CNF_PULL, nrf52840.gpio.PIN_CNF_PULL_PULLUP)
port.dirset().write(1 << 13)
if port.in_().read() >> 11 & 1 == 0 { port.outset().write(1 << 13) }
```

The package holds only names and numbers. Reading or writing a register needs `std.Unsafe`, so the
program's own package declares `ffi: Ffi {}`. [`examples/nrf52-blink/`](../../examples/nrf52-blink/README.md)
is a complete program.

## Finding a name

Each kind of device has a namespace, such as `gpio`, `timer` or `uarte`. The names are Nordic's:

| In Nordic's documentation | Here |
|---|---|
| `P1` | `nrf52840.gpio.P1` |
| `P0.OUTSET` | `gpio.P0.outset()` |
| `P0.PIN_CNF[13]` | `gpio.P0.pin_cnf(13)` |
| `UARTE0.PSEL.TXD` | `uarte.UARTE0.psel_txd()` |
| Field `PULL` of `PIN_CNF` | `gpio.PIN_CNF_PULL` |
| Value `Pullup` of that field | `gpio.PIN_CNF_PULL_PULLUP` |
| Fields `PIN0` to `PIN31` of `OUT` | `gpio.out_pin(0)` to `gpio.out_pin(31)` |
| Field `BAUDRATE` of `BAUDRATE` | `uarte.BAUDRATE` |
| The interrupt of `RTC1` | `rtc.RTC1_IRQ` |

`P0.IN` is `in_()`, because `in` is a word of the language. Whatever Nordic marks as deprecated is left out. An index that is too large traps.

## Reading and writing

A register is a `std.ffi.mmio.Register`, `ReadOnly` or `WriteOnly`, so writing one that can only be
read does not compile.

- `write(word)` writes the whole register. Join fields with `|`:
  `PIN_CNF_DIR.of(PIN_CNF_DIR_OUTPUT) | PIN_CNF_DRIVE.of(PIN_CNF_DRIVE_H0H1)`.
- `set(field, value)` changes one field and writes the others back as it read them. Don't use it on a
  register where writing a 1 has an effect, such as `OUTSET` or `INTENCLR`.
- `field.get(word)` takes a field out of a word that `read()` returned.
- `addr()` is the register's address, for PPI.

Write 1 to a `tasks_` register to start the task. An `events_` register reads 1 once the event has
happened; write 0 to clear it.

## Where the files come from

[`tools/svd-registers`](../../tools/svd-registers/README.md) generates every file here except the
tests from `mdk/nrf52840.svd` in [nrfx](https://github.com/NordicSemiconductor/nrfx) (git blob
`ccacbbc0684474cb922c4318dfb85cfe055ad71d`). To change one, change the generator and run it again.
