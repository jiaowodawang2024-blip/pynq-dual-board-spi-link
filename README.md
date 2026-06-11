# PYNQ Dual-Board SPI Link

Vivado 2020.1 project for a two-PYNQ-Z2 SPI link test. The TX FPGA sends
deterministic packets as SPI master. The RX FPGA validates packet structure,
sequence, payload, and CRC16, then returns ACK (`0x79`) or NACK (`0x1F`).

## Repository Layout

- `rtl/`: synthesizable TX/RX link RTL and board wrappers
- `sim/`: self-checking two-board RTL simulation
- `pynq/`: PYNQ MMIO controller, timing tests, stress tests, and notebook
- `vivado/`: portable project creation/build Tcl, constraints, BD, and IP config
- `scripts/debug/`: RX programming, register-read, and ILA capture Tcl
- `artifacts/`: verified TX and RX programming files
- `docs/`: protocol, hardware, and module history

## Hardware Connection

Connect the matching Arduino-header pins on the two PYNQ-Z2 boards:

| Signal | TX pin | RX pin |
|---|---|---|
| `CS_N` | F16 | F16 |
| `SCLK` | H15 | H15 |
| `MOSI` | T12 | T12 |
| `MISO` | W15 | W15 |
| `GND` | GND | GND |

The TX board is controlled by PYNQ Python through AXI-Lite. The RX board uses
VIO for register access and ILA for link capture.

## Packet and Retry Behavior

Each packet contains a 7-byte header, payload, and two CRC16-CCITT bytes. The
standard timing test uses 15 payload bytes, so each frame is 24 bytes.

The FPGA handles ACK/NACK and retry decisions without CPU intervention:

1. Python configures the entire run and pulses `START`.
2. TX sends all configured packets and handles retries in hardware.
3. Python polls only `STATUS.test_done`, nominally every 100 us.
4. Python reads counters after the run completes.

The standard run contains 360 successful packets. RX automatically resets its
run sequence state after 360 ACKed unique packets while retaining statistics.

See [docs/protocol.md](docs/protocol.md) for packet and register details.

## Simulation

Run the self-checking Icarus regression:

```bash
./sim/run_sim.sh
```

The expected final line is:

```text
PASS
```

The regression covers clean packets, payload/CRC errors, retry, timeout, ACK
timing diagnostics, and the 360-frame timing case.

## Vivado Projects

Requirements:

- Vivado 2020.1
- PYNQ-Z2 / `xc7z020clg400-1`

Create projects without running synthesis:

```text
vivado -mode batch -source vivado/scripts/create_tx_project.tcl
vivado -mode batch -source vivado/scripts/create_rx_project.tcl
```

Build bitstreams:

```text
vivado -mode batch -source vivado/scripts/build_tx.tcl
vivado -mode batch -source vivado/scripts/build_rx.tcl
```

Generated projects and output products are written below `build/vivado/` and
are intentionally ignored by Git.

## PYNQ Use

Copy these files to the TX PYNQ notebook directory:

```text
artifacts/tx/spi_link_tx_pynq.bit
artifacts/tx/spi_link_tx_pynq.hwh
pynq/pynq_spi_tx_control.py
pynq/pynq_spi_timing_tests.py
pynq/pynq_spi_tx_control.ipynb
```

The notebook includes:

- one 360-frame baseline
- one 360-frame hardware timing check
- 720 repeated 360-frame stress runs

The default polling interval is `0.0001` seconds. This controls how often
Python checks whether the whole run has completed; it does not control packet
spacing or per-ACK retry decisions.

## Prebuilt Artifacts

The repository includes verified TX `.bit/.hwh` and RX `.bit/.ltx` files.
Run:

```bash
sha256sum -c artifacts/SHA256SUMS
```

These artifacts correspond to the RTL and hardware debug configuration
validated on June 7, 2026.
