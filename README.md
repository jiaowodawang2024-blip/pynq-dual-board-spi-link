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
keeps the payload read/pop register addresses at `0x80/0x84` for interface
compatibility, but the current candidate-only timing workaround leaves payload
readback disabled.

## Packet and ARQ Behavior

Each packet contains a 7-byte header, payload, and two CRC16-CCITT bytes. The
legacy automatic timing test uses 15 payload bytes, so each frame is 24 bytes.

CPU-managed ARQ uses an explicit response poll:

1. TX software enables CPU-managed mode, builds a packet, and sends it once.
2. RX captures a valid candidate into a 1024-byte candidate buffer.
3. RX software decides `ACK_COMMIT`, `ACK_ONLY`, `NACK_DROP`, or `BUSY_HOLD`.
4. TX software sends `POLL_RESPONSE` and accepts, retries, or drops the packet.
5. In the current candidate-only timing workaround, `ACK_COMMIT` accepts the
   candidate and returns ACK without copying payload bytes into an output FIFO.

The TX CPU-managed staging buffer is 4096 bytes. The current packet protocol
keeps a 1024-byte maximum payload so the RX candidate buffer can validate one
packet atomically. A legacy committed payload FIFO RTL block is retained for a
future payload-readback restoration, but it is not instantiated by RX top.

The legacy automatic test mode is still present for regression. In that mode,
RX maintains packet sequence state and returns immediate ACK/NACK bytes.

See [docs/protocol.md](docs/protocol.md) for packet and register details.

## Simulation

Run the self-checking mk_sim/VCS regression:

```bash
./sim/run_sim.sh
```

The expected final line is:

```text
PASS
```

The regression covers clean packets, payload/CRC errors, retry, timeout, ACK
timing diagnostics, the 360-frame timing case, and focused CPU-managed ARQ
cases. The focused ARQ run also covers 720-byte candidate acceptance, software
retry, invalid response/drop, and disabled payload-readback status.

The simulation entrypoints are wrappers around in-tree mk_sim projects:

```bash
./sim/run_sim.sh
./sim/run_cpu_managed_sim.sh
SIM_TARGET=com_view ./sim/run_cpu_managed_sim.sh
```

The mk_sim projects live under `mk_sim/`. The wrapper scripts refresh mk_sim
local copies from the canonical RTL and testbench sources in `rtl/` and `sim/`,
then run `make find` before invoking the requested target. Run these from the
Fujitsu/VCS environment, or push to Fujitsu before running and pull generated
logs/results back afterward.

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

Copy these files to the TX/RX PYNQ notebook directories as needed:

```text
artifacts/tx/spi_link_tx_pynq.bit
artifacts/tx/spi_link_tx_pynq.hwh
artifacts/rx/spi_link_rx_pynq.bit
artifacts/rx/spi_link_rx_pynq.hwh
pynq/pynq_spi_tx_control.py
pynq/pynq_spi_rx_control.py
pynq/pynq_spi_tx_control.ipynb
pynq/pynq_spi_rx_control.ipynb
```

The final CPU-managed dual-board test is 720 rounds, 8 frames per round, a
90-byte payload per frame, and a 7 ms deadline per round. Start the RX
candidate-only receiver first, then run the TX 720x8 loop. The final pass
criteria are `deadline_fail_rounds=0` on both boards, TX
`software_fail_cnt=0`, and RX `ack_commit_cnt=5760` with
`payload_read_disabled=True`.

The command-line equivalents are:

```bash
python3 pynq_spi_rx_control.py --run-720x8
python3 pynq_spi_tx_control.py --run-720x8
```

TX `poll_response()` is a real SPI poll command, not just a status read. The
old `pynq_spi_timing_tests.py` and `tx_retry_360_timing.py` 360-frame automatic
flows are retained only as legacy/debug helpers.

## Prebuilt Artifacts

The repository includes verified TX `.bit/.hwh` and RX `.bit/.ltx` files.
Run:

```bash
sha256sum -c artifacts/SHA256SUMS
```

These artifacts correspond to the RTL and hardware debug configuration
validated on June 7, 2026.
