#!/usr/bin/env python3
"""Single-packet TX-side diagnostic for the SPI link demo.

Run this on the PYNQ TX board from the directory containing:
  - spi_link_tx_pynq.bit
  - spi_link_tx_pynq.hwh
  - pynq_spi_tx_control.py
"""

from pynq_spi_tx_control import (
    CORE_CLK_HZ,
    DEFAULT_SPI_CLOCK_DIV,
    estimate_spi_sclk_hz,
    load_controller,
)


def main():
    ctrl = load_controller("spi_link_tx_pynq.bit")

    print("\n== initial registers ==")
    ctrl.dump_regs()

    print("\n== single packet test ==")
    print(
        "clock: core_clk_hz={} spi_clock_div={} estimated_sclk_hz={:.3f}".format(
            CORE_CLK_HZ,
            DEFAULT_SPI_CLOCK_DIV,
            estimate_spi_sclk_hz(DEFAULT_SPI_CLOCK_DIV),
        )
    )
    status, counters, metrics = ctrl.run_test(
        payload_len=16,
        packet_num=1,
        pattern_type=0x00,
        retry_enable=False,
        max_retry=0,
        spi_clock_div=DEFAULT_SPI_CLOCK_DIV,
        timeout_cfg=100000,
        timeout_s=5.0,
        clear=True,
    )

    print("\n== final registers ==")
    ctrl.dump_regs()

    print("\n== summary ==")
    print("status={}".format(status))
    print("counters={}".format(counters))
    print("metrics={}".format(metrics))


if __name__ == "__main__":
    main()
