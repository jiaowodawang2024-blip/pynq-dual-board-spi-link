# PYNQ Dual-Board SPI Link

Vivado 2020.1 project for a two-PYNQ-Z2 SPI link test. The TX FPGA sends SPI
packets as master. In the current dual-board ARQ flow, software manages the
stop-and-wait decision loop: TX hardware builds/sends a packet and polls the
RX response, while RX hardware validates and stages each candidate packet for
software to ACK_COMMIT, ACK_ONLY, NACK_DROP, or BUSY_HOLD.

## Repository Layout

- `rtl/`: synthesizable TX/RX link RTL and board wrappers
- `sim/`: self-checking two-board RTL simulation
- `pynq/`: PYNQ MMIO controllers, timing tests, stress tests, and notebook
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

The TX and RX PYNQ wrappers expose AXI-Lite register access. The RX wrapper
also exposes committed payload bytes through AXI-Lite read/pop registers at
`0x80/0x84` for software-driven experiments.

## Packet and ARQ Behavior

Each packet contains a 7-byte header, payload, and two CRC16-CCITT bytes. The
legacy automatic timing test uses 15 payload bytes, so each frame is 24 bytes.

CPU-managed ARQ uses an explicit response poll:

1. TX software enables CPU-managed mode, builds a packet, and sends it once.
2. RX captures a valid candidate into a 1024-byte candidate buffer.
3. RX software decides `ACK_COMMIT`, `ACK_ONLY`, `NACK_DROP`, or `BUSY_HOLD`.
4. TX software sends `POLL_RESPONSE` and accepts, retries, or drops the packet.
5. `ACK_COMMIT` copies payload bytes into the RX 4096-byte output FIFO.

The TX CPU-managed staging buffer is 4096 bytes. The current packet protocol
keeps a 1024-byte maximum payload so the RX candidate buffer can validate and
commit one packet atomically.

The legacy automatic test mode is still present for regression. In that mode,
RX maintains packet sequence state and returns immediate ACK/NACK bytes.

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
timing diagnostics, the 360-frame timing case, and focused CPU-managed ARQ
cases. The focused ARQ run also covers 720-byte batch delivery, software retry,
invalid response/drop, and RX 4KB FIFO backpressure.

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
pynq/pynq_spi_rx_control.py
pynq/pynq_spi_timing_tests.py
pynq/pynq_spi_tx_control.ipynb
```

The TX notebook includes the legacy automatic tests:

- one 360-frame baseline
- one 360-frame hardware timing check
- 720 repeated 360-frame stress runs

For CPU-managed experiments, use `pynq_spi_tx_control.py` on the TX board and
`pynq_spi_rx_control.py` on the RX board. TX `poll_response()` is a real SPI
poll command, not just a status read. RX `read_payload()` drains committed
payload bytes through the AXI-Lite wrapper.

## Prebuilt Artifacts

The repository includes verified TX `.bit/.hwh` and RX `.bit/.ltx` files.
Run:

```bash
sha256sum -c artifacts/SHA256SUMS
```

These artifacts correspond to the RTL and hardware debug configuration
validated on June 7, 2026.
