#!/usr/bin/env python3
"""360-frame retry timing test for the SPI link TX demo.

Run this on the PYNQ TX board from the directory containing:
  - spi_link_tx_pynq.bit
  - spi_link_tx_pynq.hwh
  - pynq_spi_tx_control.py

The frame is configured as 24 bytes total:
  7-byte header + 15-byte payload + 2-byte CRC.
"""

import time

from pynq_spi_tx_control import (
    CORE_CLK_HZ,
    DEFAULT_SPI_CLOCK_DIV,
    estimate_spi_sclk_hz,
    load_controller,
)


PAYLOAD_LEN = 15
PACKET_NUM = 360
CHECKPOINT_FRAME = 260
PATTERN_TYPE = 0x00
RETRY_ENABLE = True
MAX_RETRY = 3
SPI_CLOCK_DIV = DEFAULT_SPI_CLOCK_DIV
TIMEOUT_CFG = 100000
TEST_TIMEOUT_S = 30.0
POLL_INTERVAL_S = 0.0001


def wait_checkpoint_and_done(ctrl):
    """Wait for frame checkpoint and final test_done.

    CURRENT_PACKET_ID is the next frame ID while the test is running. Therefore
    current_id >= 260 means frame IDs 0..259 have completed result handling.
    """
    t_start = time.monotonic()
    t_checkpoint = None

    while True:
        status = ctrl.decode_status()
        counters = ctrl.counters()
        now = time.monotonic()

        if t_checkpoint is None and counters["current_packet_id"] >= CHECKPOINT_FRAME:
            t_checkpoint = now

        if status["test_done"]:
            return status, counters, t_start, t_checkpoint, now

        if now - t_start > TEST_TIMEOUT_S:
            raise TimeoutError(
                "Timed out waiting for 360-frame test_done; "
                "last current_packet_id={}".format(counters["current_packet_id"])
            )

        time.sleep(POLL_INTERVAL_S)


def main():
    ctrl = load_controller("spi_link_tx_pynq.bit")

    print("== 360-frame retry timing test ==")
    print(
        "config: payload_len={} total_frame_bytes={} packet_num={} "
        "retry_enable={} max_retry={} core_clk_hz={} spi_clock_div={} "
        "estimated_sclk_hz={:.3f} timeout_cfg={}".format(
            PAYLOAD_LEN,
            7 + PAYLOAD_LEN + 2,
            PACKET_NUM,
            RETRY_ENABLE,
            MAX_RETRY,
            CORE_CLK_HZ,
            SPI_CLOCK_DIV,
            estimate_spi_sclk_hz(SPI_CLOCK_DIV),
            TIMEOUT_CFG,
        )
    )

    ctrl.clear_stats()
    ctrl.configure_test(
        payload_len=PAYLOAD_LEN,
        packet_num=PACKET_NUM,
        pattern_type=PATTERN_TYPE,
        retry_enable=RETRY_ENABLE,
        max_retry=MAX_RETRY,
        spi_clock_div=SPI_CLOCK_DIV,
        timeout_cfg=TIMEOUT_CFG,
    )

    ctrl.print_status()
    ctrl.start_test()
    status, _, t_start, t_checkpoint, t_done = wait_checkpoint_and_done(ctrl)

    counters = ctrl.print_counters()
    metrics = ctrl.compute_link_metrics(counters, PAYLOAD_LEN, RETRY_ENABLE)
    ctrl.print_metrics(metrics, RETRY_ENABLE)

    elapsed_total_s = t_done - t_start
    elapsed_to_260_s = None if t_checkpoint is None else t_checkpoint - t_start

    print("== timing ==")
    if elapsed_to_260_s is None:
        print("elapsed_to_260_s=None checkpoint was not observed before test_done")
    else:
        print("elapsed_to_260_s={:.9f}".format(elapsed_to_260_s))
    print("elapsed_total_s={:.9f}".format(elapsed_total_s))
    print(
        "timing_note=elapsed_to_260_s is measured by Python polling; "
        "nominal poll_interval_s={:.6f}".format(POLL_INTERVAL_S)
    )

    print("== summary ==")
    print("status={}".format(status))
    print("counters={}".format(counters))
    print("metrics={}".format(metrics))
    print(
        "timing={{'elapsed_to_260_s': {}, 'elapsed_total_s': {:.9f}, "
        "'poll_interval_s': {:.6f}}}".format(
            None if elapsed_to_260_s is None else "{:.9f}".format(elapsed_to_260_s),
            elapsed_total_s,
            POLL_INTERVAL_S,
        )
    )
    return status, counters, metrics, {
        "elapsed_to_260_s": elapsed_to_260_s,
        "elapsed_total_s": elapsed_total_s,
        "poll_interval_s": POLL_INTERVAL_S,
    }


if __name__ == "__main__":
    main()
