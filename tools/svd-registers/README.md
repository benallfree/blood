# svd-registers

Generates a chip's register package from the CMSIS-SVD file its maker publishes. It wrote
[`pkg/nrf52840`](../../pkg/nrf52840/README.md).

It sits outside the root workspace. From the root of a checkout:

```sh
work=$(mktemp -d)
cp -R pkg/xml tools/svd-registers "$work"
echo 'Workspace { members: ["xml", "svd-registers"] }' > "$work/workspace.blood"
(cd "$work" && blood test svd-registers/ && blood build svd_registers.main -o svd_registers)
"$work/svd_registers" path/to/nrf52840.svd nrf52840 pkg/nrf52840
```

It writes one file for each kind of device and removes none, so delete the old generated files first
when a newer SVD file drops a kind.

It leaves out whatever the file marks as deprecated, the single bit of a task or event register, and a field without named values that
covers its whole register. It stops with an error at two definitions with the same name and at an
access kind it doesn't know.
