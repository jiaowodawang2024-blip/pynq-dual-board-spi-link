# Hardware Debugging

## RX Programming

Connect Vivado Hardware Manager to the RX board only, then run:

```text
vivado -mode batch -source scripts/debug/program_rx_with_ltx.tcl
```

The script defaults to `artifacts/rx/fpga_rx_board_top.bit` and `.ltx`.
Override them with `RX_BIT_FILE` and `RX_LTX_FILE` environment variables.

## Register Access

Read RX counters:

```text
vivado -mode batch -source scripts/debug/rx_read_regs.tcl
```

Clear RX state and counters:

```text
vivado -mode batch -source scripts/debug/rx_clear_stats.tcl
```

## ILA Capture

Trigger on `CS_N` low:

```text
vivado -mode batch -source scripts/debug/rx_arm_ila_cs.tcl
```

Capture immediately:

```text
vivado -mode batch -source scripts/debug/rx_ila_trigger_now.tcl
```

CSV files are written to `build/captures/`.

## Established Failure Signatures

- `LAST_RX_STATUS=0x00000500`: TX sampled `0x00` instead of ACK. The corrected
  TX waits for the final SPI byte to finish before starting ACK turnaround.
- repeated `0x1F` after restarting TX packet ID at zero: RX sequence state was
  not at a run boundary. Current RX supports a 360-packet boundary reset,
  duplicate ACK, and valid packet-0 resynchronization.
