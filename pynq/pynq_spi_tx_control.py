#!/usr/bin/env python3
"""PYNQ MMIO control helper for the two-FPGA SPI link TX demo.

Copy this file next to the Vivado-exported .bit/.hwh files on the PYNQ board.
The .bit and .hwh should share the same basename so Overlay.ip_dict contains
the AXI-Lite IP address map.
"""

import argparse
import sys
import time

try:
    from pynq import Overlay, MMIO
except ImportError:  # Allows importing on a PC for syntax inspection.
    Overlay = None
    MMIO = None


CTRL_OFFSET = 0x00
CFG0_OFFSET = 0x04
CFG1_OFFSET = 0x08
CFG2_OFFSET = 0x0C
SPI_CFG_OFFSET = 0x10
TIMEOUT_CFG_OFFSET = 0x14
STATUS_OFFSET = 0x18

TX_PACKET_CNT_OFFSET = 0x20
TX_ATTEMPT_CNT_OFFSET = 0x24
ACK_CNT_OFFSET = 0x28
NACK_CNT_OFFSET = 0x2C
TIMEOUT_CNT_OFFSET = 0x30
RETRY_CNT_OFFSET = 0x34
MAX_RETRY_FAIL_CNT_OFFSET = 0x38
CURRENT_PACKET_ID_OFFSET = 0x3C
LAST_FAIL_PACKET_ID_OFFSET = 0x40
LAST_RX_STATUS_OFFSET = 0x44
LAST_TEST_CYCLES_OFFSET = 0x48
MAX_TEST_CYCLES_OFFSET = 0x4C
OVER_TIME_LIMIT_CNT_OFFSET = 0x50
TX_BUFFER_LEVEL_OFFSET = 0x54
TX_BUFFER_SPACE_OFFSET = 0x58
LAST_RESPONSE_CODE_OFFSET = 0x5C

CTRL_START_TEST = 1 << 0
CTRL_CLEAR_STATS = 1 << 1
CTRL_SW_RESET = 1 << 2
CTRL_BUILD_PACKET = 1 << 3
CTRL_SEND_ONCE = 1 << 4
CTRL_ACCEPT_PACKET = 1 << 5
CTRL_RETRY_PACKET = 1 << 6
CTRL_DROP_PACKET = 1 << 7
CTRL_POLL_RESPONSE = 1 << 8

STATUS_BUSY = 1 << 0
STATUS_TEST_DONE = 1 << 1
STATUS_ERROR = 1 << 2
STATUS_WAITING_ACK = 1 << 3
STATUS_PACKET_READY = 1 << 4
STATUS_PACKET_SENT = 1 << 5
STATUS_RESULT_READY = 1 << 6
STATUS_ACK_OK = 1 << 7
STATUS_NACK = 1 << 8
STATUS_TIMEOUT = 1 << 9
STATUS_BUSY_RESPONSE = 1 << 10
STATUS_INVALID_RESPONSE = 1 << 11
STATUS_BUILD_BUSY = 1 << 12
STATUS_SEND_BUSY = 1 << 13
STATUS_POLL_BUSY = 1 << 14
STATUS_CPU_MANAGED = 1 << 15


DEFAULT_IP_CANDIDATES = (
    "pynq_spi_link_tx_top_0",
    "spi_link_tx_top_0",
    "axi_spi_link_tx_0",
    "pynq_spi_link_tx_top",
)

CORE_CLK_HZ = 200_000_000
DEFAULT_SPI_CLOCK_DIV = 1


def _parse_int(value):
    return int(value, 0)


def estimate_spi_sclk_hz(spi_clock_div, core_clk_hz=CORE_CLK_HZ):
    div_limit = max(int(spi_clock_div), 1)
    return float(core_clk_hz) / float(2 * (div_limit + 1))


class SpiLinkTxController:
    """MMIO driver for pynq_spi_link_tx_top / spi_link_tx_top registers."""

    def __init__(
        self,
        bitfile="spi_link_tx_pynq.bit",
        ip_name=None,
        base_addr=None,
        addr_range=0x10000,
        download=True,
    ):
        if Overlay is None or MMIO is None:
            raise RuntimeError("This script must run on PYNQ with pynq installed")

        self.overlay = Overlay(bitfile, download=download)
        self.ip_name = ip_name
        self.base_addr = base_addr
        self.addr_range = addr_range

        print("Available overlay IP:")
        for name, info in self.overlay.ip_dict.items():
            phys = info.get("phys_addr", None)
            rng = info.get("addr_range", None)
            print("  {}: phys_addr={}, addr_range={}".format(name, phys, rng))

        if self.base_addr is None:
            self.ip_name, self.base_addr, self.addr_range = self._find_ip(ip_name)
        else:
            print("Using manual BASE_ADDR=0x{:08X}, RANGE=0x{:X}".format(
                self.base_addr, self.addr_range
            ))

        self.mmio = MMIO(self.base_addr, self.addr_range)
        print("MMIO ready: base=0x{:08X}, range=0x{:X}, ip={}".format(
            self.base_addr, self.addr_range, self.ip_name or "manual"
        ))

    def _find_ip(self, ip_name):
        ip_dict = self.overlay.ip_dict
        candidates = (ip_name,) if ip_name else DEFAULT_IP_CANDIDATES

        for candidate in candidates:
            if candidate and candidate in ip_dict:
                info = ip_dict[candidate]
                return candidate, info["phys_addr"], info.get("addr_range", 0x10000)

        for name, info in ip_dict.items():
            lname = name.lower()
            if "spi" in lname and "tx" in lname:
                return name, info["phys_addr"], info.get("addr_range", 0x10000)

        raise RuntimeError(
            "Could not find SPI TX AXI-Lite IP in overlay.ip_dict. "
            "Pass ip_name='...' or base_addr=0x... manually."
        )

    def read_reg(self, offset):
        return int(self.mmio.read(offset)) & 0xFFFFFFFF

    def write_reg(self, offset, value):
        self.mmio.write(offset, int(value) & 0xFFFFFFFF)

    def pulse_ctrl(self, mask):
        self.write_reg(CTRL_OFFSET, mask)

    def clear_stats(self):
        self.pulse_ctrl(CTRL_CLEAR_STATS)

    def sw_reset(self):
        self.pulse_ctrl(CTRL_SW_RESET)

    def decode_status(self, status=None):
        if status is None:
            status = self.read_reg(STATUS_OFFSET)
        return {
            "raw": status,
            "busy": bool(status & STATUS_BUSY),
            "test_done": bool(status & STATUS_TEST_DONE),
            "error": bool(status & STATUS_ERROR),
            "waiting_ack": bool(status & STATUS_WAITING_ACK),
            "packet_ready": bool(status & STATUS_PACKET_READY),
            "packet_sent": bool(status & STATUS_PACKET_SENT),
            "result_ready": bool(status & STATUS_RESULT_READY),
            "ack_ok": bool(status & STATUS_ACK_OK),
            "nack": bool(status & STATUS_NACK),
            "timeout": bool(status & STATUS_TIMEOUT),
            "busy_response": bool(status & STATUS_BUSY_RESPONSE),
            "invalid_response": bool(status & STATUS_INVALID_RESPONSE),
            "build_busy": bool(status & STATUS_BUILD_BUSY),
            "send_busy": bool(status & STATUS_SEND_BUSY),
            "poll_busy": bool(status & STATUS_POLL_BUSY),
            "cpu_managed": bool(status & STATUS_CPU_MANAGED),
        }

    def print_status(self):
        decoded = self.decode_status()
        print(
            "STATUS raw=0x{raw:08X} busy={busy} done={test_done} "
            "error={error} waiting_ack={waiting_ack} packet_ready={packet_ready} "
            "packet_sent={packet_sent} result_ready={result_ready} "
            "ack_ok={ack_ok} nack={nack} timeout={timeout} "
            "busy_resp={busy_response} invalid_resp={invalid_response} "
            "cpu_managed={cpu_managed}".format(**decoded)
        )
        return decoded

    def counters(self):
        return {
            "tx_packet_cnt": self.read_reg(TX_PACKET_CNT_OFFSET),
            "tx_attempt_cnt": self.read_reg(TX_ATTEMPT_CNT_OFFSET),
            "ack_cnt": self.read_reg(ACK_CNT_OFFSET),
            "nack_cnt": self.read_reg(NACK_CNT_OFFSET),
            "timeout_cnt": self.read_reg(TIMEOUT_CNT_OFFSET),
            "retry_cnt": self.read_reg(RETRY_CNT_OFFSET),
            "max_retry_fail_cnt": self.read_reg(MAX_RETRY_FAIL_CNT_OFFSET),
            "current_packet_id": self.read_reg(CURRENT_PACKET_ID_OFFSET) & 0xFFFF,
            "last_fail_packet_id": self.read_reg(LAST_FAIL_PACKET_ID_OFFSET) & 0xFFFF,
            "last_rx_status": self.read_reg(LAST_RX_STATUS_OFFSET),
            "last_test_cycles": self.read_reg(LAST_TEST_CYCLES_OFFSET),
            "max_test_cycles": self.read_reg(MAX_TEST_CYCLES_OFFSET),
            "over_time_limit_cnt": self.read_reg(OVER_TIME_LIMIT_CNT_OFFSET),
            "tx_buffer_level": self.read_reg(TX_BUFFER_LEVEL_OFFSET) & 0x1FFF,
            "tx_buffer_space": self.read_reg(TX_BUFFER_SPACE_OFFSET) & 0x1FFF,
            "last_response_code": self.read_reg(LAST_RESPONSE_CODE_OFFSET) & 0xFF,
        }

    def print_counters(self):
        cnt = self.counters()
        print(
            "TX packets={tx_packet_cnt} attempts={tx_attempt_cnt} "
            "ack={ack_cnt} nack={nack_cnt} timeout={timeout_cnt} "
            "retry={retry_cnt} max_fail={max_retry_fail_cnt} "
            "current_id={current_packet_id} last_fail_id={last_fail_packet_id} "
            "last_rx_status=0x{last_rx_status:08X} "
            "last_test_cycles={last_test_cycles} max_test_cycles={max_test_cycles} "
            "over_time_limit={over_time_limit_cnt} "
            "tx_buf_level={tx_buffer_level} tx_buf_space={tx_buffer_space} "
            "last_resp=0x{last_response_code:02X}".format(**cnt)
        )
        return cnt

    def compute_link_metrics(self, counters, payload_len, retry_enable=False):
        packet_bits = (7 + int(payload_len) + 2) * 8
        tx_packets = max(int(counters["tx_packet_cnt"]), 1)
        tx_attempts = max(int(counters["tx_attempt_cnt"]), 1)
        attempt_errors = int(counters["nack_cnt"]) + int(counters["timeout_cnt"])

        per = float(attempt_errors) / float(tx_packets)
        raw_attempt_error_rate = float(attempt_errors) / float(tx_attempts)
        final_packet_fail_rate = (
            float(counters["max_retry_fail_cnt"]) / float(tx_packets)
            if retry_enable else per
        )
        retry_rate = float(counters["retry_cnt"]) / float(tx_packets)
        ber_base = final_packet_fail_rate if retry_enable else per
        estimated_ber = ber_base / float(max(packet_bits, 1))

        return {
            "packet_bits": packet_bits,
            "per": per,
            "raw_attempt_error_rate": raw_attempt_error_rate,
            "final_packet_fail_rate": final_packet_fail_rate,
            "retry_rate": retry_rate,
            "estimated_ber": estimated_ber,
        }

    def print_metrics(self, metrics, retry_enable=False):
        if retry_enable:
            print(
                "raw_attempt_error_rate={raw_attempt_error_rate:.6e} "
                "final_packet_fail_rate={final_packet_fail_rate:.6e} "
                "retry_rate={retry_rate:.6e} "
                "estimated_BER={estimated_ber:.6e} packet_bits={packet_bits}".format(**metrics)
            )
        else:
            print(
                "PER={per:.6e} estimated_BER={estimated_ber:.6e} "
                "packet_bits={packet_bits}".format(**metrics)
            )

    def dump_regs(self):
        regs = {
            "CTRL": CTRL_OFFSET,
            "CFG0": CFG0_OFFSET,
            "CFG1": CFG1_OFFSET,
            "CFG2": CFG2_OFFSET,
            "SPI_CFG": SPI_CFG_OFFSET,
            "TIMEOUT_CFG": TIMEOUT_CFG_OFFSET,
            "STATUS": STATUS_OFFSET,
            "TX_PACKET_CNT": TX_PACKET_CNT_OFFSET,
            "TX_ATTEMPT_CNT": TX_ATTEMPT_CNT_OFFSET,
            "ACK_CNT": ACK_CNT_OFFSET,
            "NACK_CNT": NACK_CNT_OFFSET,
            "TIMEOUT_CNT": TIMEOUT_CNT_OFFSET,
            "RETRY_CNT": RETRY_CNT_OFFSET,
            "MAX_RETRY_FAIL_CNT": MAX_RETRY_FAIL_CNT_OFFSET,
            "CURRENT_PACKET_ID": CURRENT_PACKET_ID_OFFSET,
            "LAST_FAIL_PACKET_ID": LAST_FAIL_PACKET_ID_OFFSET,
            "LAST_RX_STATUS": LAST_RX_STATUS_OFFSET,
            "LAST_TEST_CYCLES": LAST_TEST_CYCLES_OFFSET,
            "MAX_TEST_CYCLES": MAX_TEST_CYCLES_OFFSET,
            "OVER_TIME_LIMIT_CNT": OVER_TIME_LIMIT_CNT_OFFSET,
            "TX_BUFFER_LEVEL": TX_BUFFER_LEVEL_OFFSET,
            "TX_BUFFER_SPACE": TX_BUFFER_SPACE_OFFSET,
            "LAST_RESPONSE_CODE": LAST_RESPONSE_CODE_OFFSET,
        }
        values = {}
        for name, offset in regs.items():
            values[name] = self.read_reg(offset)
            print("{:<20s} [0x{:02X}] = 0x{:08X}".format(name, offset, values[name]))
        return values

    def configure_test(
        self,
        payload_len=16,
        packet_num=10,
        pattern_type=0x00,
        retry_enable=False,
        cpu_managed_enable=False,
        max_retry=3,
        spi_clock_div=DEFAULT_SPI_CLOCK_DIV,
        timeout_cfg=100000,
    ):
        if payload_len < 0 or payload_len > 0xFFFF:
            raise ValueError("payload_len must fit in 16 bits")
        if packet_num < 0 or packet_num > 0xFFFF:
            raise ValueError("packet_num must fit in 16 bits")
        if pattern_type < 0 or pattern_type > 0xFF:
            raise ValueError("pattern_type must fit in 8 bits")
        if max_retry < 0 or max_retry > 0xF:
            raise ValueError("max_retry must fit in 4 bits")
        if spi_clock_div < 0 or spi_clock_div > 0xFFFF:
            raise ValueError("spi_clock_div must fit in 16 bits")

        cfg2 = (
            (pattern_type & 0xFF)
            | ((1 if retry_enable else 0) << 8)
            | ((1 if cpu_managed_enable else 0) << 9)
            | ((max_retry & 0xF) << 12)
        )
        self.write_reg(CFG0_OFFSET, payload_len & 0xFFFF)
        self.write_reg(CFG1_OFFSET, packet_num & 0xFFFF)
        self.write_reg(CFG2_OFFSET, cfg2)
        self.write_reg(SPI_CFG_OFFSET, spi_clock_div & 0xFFFF)
        self.write_reg(TIMEOUT_CFG_OFFSET, timeout_cfg & 0xFFFFFFFF)

    def start_test(self):
        status = self.decode_status()
        if status["busy"]:
            raise RuntimeError("TX is busy; refusing to pulse START")
        self.pulse_ctrl(CTRL_START_TEST)

    def wait_done(self, timeout_s=10.0, poll_interval_s=0.0001, verbose=False):
        t0 = time.monotonic()
        while True:
            status = self.decode_status()
            if verbose:
                print(status)
            if status["test_done"]:
                return status
            if time.monotonic() - t0 > timeout_s:
                raise TimeoutError("Timed out waiting for STATUS.test_done")
            time.sleep(poll_interval_s)

    def run_test(
        self,
        payload_len=16,
        packet_num=10,
        pattern_type=0x00,
        retry_enable=False,
        max_retry=3,
        spi_clock_div=DEFAULT_SPI_CLOCK_DIV,
        timeout_cfg=100000,
        timeout_s=10.0,
        poll_interval_s=0.0001,
        clear=True,
    ):
        if clear:
            self.clear_stats()
        self.configure_test(
            payload_len=payload_len,
            packet_num=packet_num,
            pattern_type=pattern_type,
            retry_enable=retry_enable,
            cpu_managed_enable=False,
            max_retry=max_retry,
            spi_clock_div=spi_clock_div,
            timeout_cfg=timeout_cfg,
        )
        print(
            "TX clock: core_clk_hz={} spi_clock_div={} estimated_sclk_hz={:.3f}".format(
                CORE_CLK_HZ, spi_clock_div, estimate_spi_sclk_hz(spi_clock_div)
            )
        )
        self.print_status()
        self.start_test()
        status = self.wait_done(timeout_s=timeout_s, poll_interval_s=poll_interval_s)
        counters = self.print_counters()
        metrics = self.compute_link_metrics(counters, payload_len, retry_enable)
        self.print_metrics(metrics, retry_enable)
        return status, counters, metrics

    def run_sweep(
        self,
        clock_div_values=(1, 2, 5, 10, 20, 50, 100, 200),
        payload_len=16,
        packet_num=1000,
        pattern_type=0x00,
        retry_enable=False,
        max_retry=3,
        timeout_cfg=100000,
    ):
        results = []
        for div in clock_div_values:
            print("\n=== SPI clock_div={} ===".format(div))
            status, counters, metrics = self.run_test(
                payload_len=payload_len,
                packet_num=packet_num,
                pattern_type=pattern_type,
                retry_enable=retry_enable,
                max_retry=max_retry,
                spi_clock_div=div,
                timeout_cfg=timeout_cfg,
                timeout_s=max(10.0, packet_num * 0.02),
                clear=True,
            )
            print(
                "div={:<5d} packets={:<8d} attempts={:<8d} ack={:<8d} "
                "nack={:<8d} timeout={:<8d} retry={:<8d} max_fail={:<8d} "
                "PER={:.6e} raw_attempt_error_rate={:.6e} "
                "final_packet_fail_rate={:.6e} retry_rate={:.6e} "
                "estimated_BER={:.6e}".format(
                    div,
                    counters["tx_packet_cnt"],
                    counters["tx_attempt_cnt"],
                    counters["ack_cnt"],
                    counters["nack_cnt"],
                    counters["timeout_cnt"],
                    counters["retry_cnt"],
                    counters["max_retry_fail_cnt"],
                    metrics["per"],
                    metrics["raw_attempt_error_rate"],
                    metrics["final_packet_fail_rate"],
                    metrics["retry_rate"],
                    metrics["estimated_ber"],
                )
            )
            results.append((div, status, counters, metrics))
        return results

    def configure_cpu_managed(
        self,
        payload_len=16,
        packet_num=10,
        pattern_type=0x00,
        max_retry=3,
        spi_clock_div=DEFAULT_SPI_CLOCK_DIV,
        timeout_cfg=100000,
        clear=True,
    ):
        self.configure_test(
            payload_len=payload_len,
            packet_num=packet_num,
            pattern_type=pattern_type,
            retry_enable=False,
            cpu_managed_enable=True,
            max_retry=max_retry,
            spi_clock_div=spi_clock_div,
            timeout_cfg=timeout_cfg,
        )
        if clear:
            self.clear_stats()

    def _wait_status_mask(self, mask, timeout_s=1.0, poll_interval_s=0.0):
        t0 = time.monotonic()
        while True:
            status = self.read_reg(STATUS_OFFSET)
            if status & mask:
                return status
            if time.monotonic() - t0 > timeout_s:
                raise TimeoutError(
                    "Timed out waiting for status mask 0x{:08X}, last status=0x{:08X}".format(
                        mask, status
                    )
                )
            if poll_interval_s > 0:
                time.sleep(poll_interval_s)

    def build_packet(self, timeout_s=1.0, poll_interval_s=0.0):
        status = self.decode_status()
        if status["busy"] or status["packet_ready"]:
            raise RuntimeError("TX is busy or packet buffer is still occupied")
        self.pulse_ctrl(CTRL_BUILD_PACKET)
        return self._wait_status_mask(STATUS_PACKET_READY, timeout_s, poll_interval_s)

    def send_once(self, timeout_s=1.0, poll_interval_s=0.0):
        status = self.decode_status()
        if not status["packet_ready"]:
            raise RuntimeError("No packet_ready buffer to send")
        if status["send_busy"]:
            raise RuntimeError("TX send path is busy")
        self.pulse_ctrl(CTRL_SEND_ONCE)
        return self._wait_status_mask(STATUS_PACKET_SENT, timeout_s, poll_interval_s)

    def poll_response(self, timeout_s=1.0, poll_interval_s=0.0):
        status = self.decode_status()
        if not status["packet_sent"]:
            raise RuntimeError("No sent packet result to poll")
        if status["poll_busy"]:
            raise RuntimeError("TX response poll path is busy")
        self.pulse_ctrl(CTRL_POLL_RESPONSE)
        return self._wait_status_mask(STATUS_RESULT_READY, timeout_s, poll_interval_s)

    def poll_response_fresh(self, timeout_s=1.0, poll_interval_s=0.0):
        status = self.decode_status()
        if not status["packet_sent"]:
            raise RuntimeError("No sent packet result to poll")
        if status["poll_busy"]:
            raise RuntimeError("TX response poll path is busy")

        initial_result_ready = status["result_ready"]
        self.pulse_ctrl(CTRL_POLL_RESPONSE)

        # A CPU-managed poll is only three SPI bytes. At high SPI rates Python
        # can miss the short result_ready low pulse between two BUSY responses.
        # In that case the old and new BUSY status are indistinguishable at
        # MMIO granularity, but returning the settled post-poll status is the
        # right behavior for the software retry loop.
        if initial_result_ready:
            settle_s = poll_interval_s if poll_interval_s > 0 else 0.0001
            time.sleep(settle_s)
            t0 = time.monotonic()
            while True:
                raw_status = self.read_reg(STATUS_OFFSET)
                if (raw_status & STATUS_RESULT_READY) and not (raw_status & STATUS_POLL_BUSY):
                    return raw_status
                if time.monotonic() - t0 > timeout_s:
                    raise TimeoutError(
                        "Timed out waiting for settled response, last status=0x{:08X}".format(
                            raw_status
                        )
                    )
                if poll_interval_s > 0:
                    time.sleep(poll_interval_s)

        saw_result_clear = not initial_result_ready
        t0 = time.monotonic()
        while True:
            raw_status = self.read_reg(STATUS_OFFSET)
            if raw_status & STATUS_RESULT_READY:
                if saw_result_clear:
                    return raw_status
            else:
                saw_result_clear = True

            if time.monotonic() - t0 > timeout_s:
                raise TimeoutError(
                    "Timed out waiting for fresh response, last status=0x{:08X}".format(
                        raw_status
                    )
                )
            if poll_interval_s > 0:
                time.sleep(poll_interval_s)

    def retry_packet(self, timeout_s=1.0, poll_interval_s=0.0):
        status = self.decode_status()
        if not status["packet_ready"] or not status["result_ready"]:
            raise RuntimeError("No completed packet result to retry")
        self.pulse_ctrl(CTRL_RETRY_PACKET)
        return self._wait_status_mask(STATUS_PACKET_SENT, timeout_s, poll_interval_s)

    def accept_packet(self):
        self.pulse_ctrl(CTRL_ACCEPT_PACKET)

    def drop_packet(self):
        self.pulse_ctrl(CTRL_DROP_PACKET)

    def run_cpu_managed_packets(
        self,
        payload_len=16,
        packet_num=10,
        pattern_type=0x00,
        max_retry=3,
        spi_clock_div=DEFAULT_SPI_CLOCK_DIV,
        timeout_cfg=100000,
        per_packet_timeout_s=1.0,
        poll_interval_s=0.0,
        clear=True,
        verbose=False,
    ):
        self.configure_cpu_managed(
            payload_len=payload_len,
            packet_num=packet_num,
            pattern_type=pattern_type,
            max_retry=max_retry,
            spi_clock_div=spi_clock_div,
            timeout_cfg=timeout_cfg,
            clear=clear,
        )
        print(
            "TX CPU-managed clock: core_clk_hz={} spi_clock_div={} "
            "estimated_sclk_hz={:.3f}".format(
                CORE_CLK_HZ, spi_clock_div, estimate_spi_sclk_hz(spi_clock_div)
            )
        )

        software_retry_cnt = 0
        software_fail_cnt = 0
        t_start = time.monotonic()

        for packet_idx in range(int(packet_num)):
            self.build_packet(timeout_s=per_packet_timeout_s, poll_interval_s=poll_interval_s)
            attempt = 0
            while True:
                if attempt == 0:
                    self.send_once(
                        timeout_s=per_packet_timeout_s,
                        poll_interval_s=poll_interval_s,
                    )
                else:
                    self.retry_packet(
                        timeout_s=per_packet_timeout_s,
                        poll_interval_s=poll_interval_s,
                    )
                raw_status = self.poll_response(
                    timeout_s=per_packet_timeout_s,
                    poll_interval_s=poll_interval_s,
                )
                status = self.decode_status(raw_status)
                if verbose:
                    print("packet={} attempt={} status={}".format(packet_idx, attempt, status))
                if status["ack_ok"]:
                    self.accept_packet()
                    break
                if status["nack"] or status["timeout"] or status["invalid_response"]:
                    if attempt < int(max_retry):
                        software_retry_cnt += 1
                        attempt += 1
                        continue
                    software_fail_cnt += 1
                    self.drop_packet()
                    break
                if status["busy_response"]:
                    continue
                raise RuntimeError("Unexpected TX result status=0x{:08X}".format(raw_status))

        counters = self.print_counters()
        metrics = self.compute_link_metrics(counters, payload_len, retry_enable=True)
        metrics["software_retry_cnt"] = software_retry_cnt
        metrics["software_fail_cnt"] = software_fail_cnt
        metrics["elapsed_s"] = time.monotonic() - t_start
        self.print_metrics(metrics, retry_enable=True)
        print(
            "software_retry_cnt={} software_fail_cnt={} elapsed_s={:.6f}".format(
                software_retry_cnt, software_fail_cnt, metrics["elapsed_s"]
            )
        )
        return self.decode_status(), counters, metrics

    def run_720x4_cpu_managed(
        self,
        rounds=720,
        frames_per_round=4,
        payload_len=90,
        pattern_type=0x00,
        max_retry=3,
        spi_clock_div=1,
        timeout_cfg=100000,
        per_packet_timeout_s=1.0,
        poll_interval_s=0.0,
        deadline_ms=7.0,
        clear=True,
        reset_before_run=True,
        reset_sleep_s=0.001,
        progress_every=10,
        verbose=False,
        trace_timing=False,
        trace_slow_ms=7.0,
    ):
        rounds = int(rounds)
        frames_per_round = int(frames_per_round)
        payload_len = int(payload_len)
        total_packets = rounds * frames_per_round
        deadline_s = float(deadline_ms) / 1000.0

        if rounds <= 0:
            raise ValueError("rounds must be positive")
        if frames_per_round <= 0:
            raise ValueError("frames_per_round must be positive")
        if payload_len < 0 or payload_len > 0xFFFF:
            raise ValueError("payload_len must fit in 16 bits")

        if reset_before_run:
            print("TX reset before run: sw_reset sleep_s={:.6f}".format(float(reset_sleep_s)))
            self.sw_reset()
            time.sleep(float(reset_sleep_s))

        self.configure_cpu_managed(
            payload_len=payload_len,
            packet_num=total_packets,
            pattern_type=pattern_type,
            max_retry=max_retry,
            spi_clock_div=spi_clock_div,
            timeout_cfg=timeout_cfg,
            clear=clear,
        )

        print(
            "TX 720x4 CPU-managed: rounds={} frames_per_round={} "
            "payload_len={} total_packets={} core_clk_hz={} spi_clock_div={} "
            "estimated_sclk_hz={:.3f} deadline_ms={:.3f}".format(
                rounds,
                frames_per_round,
                payload_len,
                total_packets,
                CORE_CLK_HZ,
                spi_clock_div,
                estimate_spi_sclk_hz(spi_clock_div),
                float(deadline_ms),
            )
        )

        software_retry_cnt = 0
        software_fail_cnt = 0
        busy_response_cnt = 0
        nack_result_cnt = 0
        timeout_result_cnt = 0
        invalid_response_cnt = 0
        deadline_fail_rounds = 0
        slow_rounds = 0
        max_build_ms = 0.0
        max_send_ms = 0.0
        max_poll_ms = 0.0
        max_accept_ms = 0.0
        round_times_s = []
        t_start = time.monotonic()

        for round_idx in range(rounds):
            t_round = time.monotonic()
            round_trace = [] if trace_timing else None
            for frame_idx in range(frames_per_round):
                packet_idx = round_idx * frames_per_round + frame_idx
                t_packet_start = time.monotonic()
                t_op = t_packet_start
                self.build_packet(
                    timeout_s=per_packet_timeout_s,
                    poll_interval_s=poll_interval_s,
                )
                build_ms = (time.monotonic() - t_op) * 1000.0
                max_build_ms = max(max_build_ms, build_ms)
                attempt = 0
                t_op = time.monotonic()
                self.send_once(
                    timeout_s=per_packet_timeout_s,
                    poll_interval_s=poll_interval_s,
                )
                send_ms = (time.monotonic() - t_op) * 1000.0
                max_send_ms = max(max_send_ms, send_ms)
                t_packet = time.monotonic()
                poll_ms_total = 0.0
                poll_count = 0
                packet_busy_count = 0
                accept_ms = 0.0
                final_raw_status = 0

                while True:
                    t_op = time.monotonic()
                    raw_status = self.poll_response_fresh(
                        timeout_s=per_packet_timeout_s,
                        poll_interval_s=poll_interval_s,
                    )
                    poll_elapsed_ms = (time.monotonic() - t_op) * 1000.0
                    poll_ms_total += poll_elapsed_ms
                    poll_count += 1
                    max_poll_ms = max(max_poll_ms, poll_elapsed_ms)
                    final_raw_status = raw_status
                    status = self.decode_status(raw_status)
                    if verbose:
                        print(
                            "round={} frame={} packet={} attempt={} status={}".format(
                                round_idx, frame_idx, packet_idx, attempt, status
                            )
                        )

                    if status["ack_ok"]:
                        t_op = time.monotonic()
                        self.accept_packet()
                        accept_ms = (time.monotonic() - t_op) * 1000.0
                        max_accept_ms = max(max_accept_ms, accept_ms)
                        break

                    if status["busy_response"]:
                        busy_response_cnt += 1
                        packet_busy_count += 1
                        if time.monotonic() - t_packet > per_packet_timeout_s:
                            self.drop_packet()
                            raise TimeoutError(
                                "Timed out polling BUSY response for packet {}".format(
                                    packet_idx
                                )
                            )
                        continue

                    if status["nack"] or status["timeout"] or status["invalid_response"]:
                        if status["nack"]:
                            nack_result_cnt += 1
                        if status["timeout"]:
                            timeout_result_cnt += 1
                        if status["invalid_response"]:
                            invalid_response_cnt += 1
                        if attempt < int(max_retry):
                            software_retry_cnt += 1
                            attempt += 1
                            t_op = time.monotonic()
                            self.retry_packet(
                                timeout_s=per_packet_timeout_s,
                                poll_interval_s=poll_interval_s,
                            )
                            retry_send_ms = (time.monotonic() - t_op) * 1000.0
                            send_ms += retry_send_ms
                            max_send_ms = max(max_send_ms, retry_send_ms)
                            t_packet = time.monotonic()
                            continue
                        software_fail_cnt += 1
                        self.drop_packet()
                        break

                    raise RuntimeError("Unexpected TX result status=0x{:08X}".format(raw_status))

                packet_ms = (time.monotonic() - t_packet_start) * 1000.0
                max_send_ms = max(max_send_ms, send_ms)
                max_poll_ms = max(max_poll_ms, poll_ms_total)
                if round_trace is not None:
                    round_trace.append({
                        "round_idx": round_idx,
                        "frame_idx": frame_idx,
                        "packet_idx": packet_idx,
                        "build_ms": build_ms,
                        "send_ms": send_ms,
                        "poll_ms_total": poll_ms_total,
                        "poll_count": poll_count,
                        "busy_count": packet_busy_count,
                        "accept_ms": accept_ms,
                        "packet_ms": packet_ms,
                        "status_raw": final_raw_status,
                    })

            elapsed_s = time.monotonic() - t_round
            round_times_s.append(elapsed_s)
            if elapsed_s > deadline_s:
                deadline_fail_rounds += 1
            elapsed_ms = elapsed_s * 1000.0
            if elapsed_ms > float(trace_slow_ms):
                slow_rounds += 1

            if trace_timing:
                round_build_ms = sum(item["build_ms"] for item in round_trace)
                round_send_ms = sum(item["send_ms"] for item in round_trace)
                round_poll_ms = sum(item["poll_ms_total"] for item in round_trace)
                round_accept_ms = sum(item["accept_ms"] for item in round_trace)
                round_busy_count = sum(item["busy_count"] for item in round_trace)
                print(
                    "TX timing round={} round_ms={:.3f} build_ms={:.3f} "
                    "send_ms={:.3f} poll_ms={:.3f} accept_ms={:.3f} "
                    "poll_count={} busy_count={}".format(
                        round_idx,
                        elapsed_ms,
                        round_build_ms,
                        round_send_ms,
                        round_poll_ms,
                        round_accept_ms,
                        sum(item["poll_count"] for item in round_trace),
                        round_busy_count,
                    )
                )
                if elapsed_ms > float(trace_slow_ms):
                    for item in round_trace:
                        print(
                            "TX timing detail round={round_idx} frame={frame_idx} "
                            "packet={packet_idx} build_ms={build_ms:.3f} "
                            "send_ms={send_ms:.3f} poll_ms_total={poll_ms_total:.3f} "
                            "poll_count={poll_count} busy_count={busy_count} "
                            "accept_ms={accept_ms:.3f} packet_ms={packet_ms:.3f} "
                            "status_raw=0x{status_raw:08X}".format(**item)
                        )

            if progress_every and (
                ((round_idx + 1) % int(progress_every) == 0) or
                (round_idx + 1 == rounds)
            ):
                print(
                    "TX progress round={}/{} last_round_ms={:.3f} "
                    "deadline_fail_rounds={}".format(
                        round_idx + 1,
                        rounds,
                        elapsed_s * 1000.0,
                        deadline_fail_rounds,
                    )
                )

        counters = self.print_counters()
        metrics = self.compute_link_metrics(counters, payload_len, retry_enable=True)
        total_elapsed_s = time.monotonic() - t_start
        max_round_s = max(round_times_s) if round_times_s else 0.0
        avg_round_s = sum(round_times_s) / float(len(round_times_s) or 1)
        metrics.update({
            "rounds": rounds,
            "frames_per_round": frames_per_round,
            "packet_num": total_packets,
            "payload_len": payload_len,
            "deadline_ms": float(deadline_ms),
            "deadline_fail_rounds": deadline_fail_rounds,
            "max_round_ms": max_round_s * 1000.0,
            "avg_round_ms": avg_round_s * 1000.0,
            "elapsed_s": total_elapsed_s,
            "software_retry_cnt": software_retry_cnt,
            "software_fail_cnt": software_fail_cnt,
            "busy_response_cnt": busy_response_cnt,
            "nack_result_cnt": nack_result_cnt,
            "timeout_result_cnt": timeout_result_cnt,
            "invalid_response_cnt": invalid_response_cnt,
            "max_build_ms": max_build_ms,
            "max_send_ms": max_send_ms,
            "max_poll_ms": max_poll_ms,
            "max_accept_ms": max_accept_ms,
            "slow_rounds": slow_rounds,
        })
        final_pass = (
            int(counters["tx_packet_cnt"]) == total_packets and
            software_fail_cnt == 0 and
            deadline_fail_rounds == 0
        )
        metrics["final_pass"] = final_pass
        self.print_metrics(metrics, retry_enable=True)
        print(
            "TX 720x4 summary: packets={} rounds={} deadline_fail_rounds={} "
            "max_round_ms={:.3f} avg_round_ms={:.3f} elapsed_s={:.6f} "
            "software_retry_cnt={} software_fail_cnt={} busy_response_cnt={} "
            "nack_result_cnt={} timeout_result_cnt={} invalid_response_cnt={} "
            "max_build_ms={:.3f} max_send_ms={:.3f} max_poll_ms={:.3f} "
            "max_accept_ms={:.3f} slow_rounds={} "
            "final_pass={}".format(
                total_packets,
                rounds,
                deadline_fail_rounds,
                metrics["max_round_ms"],
                metrics["avg_round_ms"],
                total_elapsed_s,
                software_retry_cnt,
                software_fail_cnt,
                busy_response_cnt,
                nack_result_cnt,
                timeout_result_cnt,
                invalid_response_cnt,
                max_build_ms,
                max_send_ms,
                max_poll_ms,
                max_accept_ms,
                slow_rounds,
                final_pass,
            )
        )
        return self.decode_status(), counters, metrics

    def run_720x8_cpu_managed(self, *args, **kwargs):
        return self.run_720x4_cpu_managed(*args, **kwargs)

def load_controller(
    bitfile="spi_link_tx_pynq.bit",
    ip_name=None,
    base_addr=None,
    addr_range=0x10000,
    download=True,
):
    return SpiLinkTxController(
        bitfile=bitfile,
        ip_name=ip_name,
        base_addr=base_addr,
        addr_range=addr_range,
        download=download,
    )


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="PYNQ SPI link TX control")
    parser.add_argument("--bitfile", default="spi_link_tx_pynq.bit")
    parser.add_argument("--ip-name", default=None)
    parser.add_argument("--base-addr", type=_parse_int, default=None)
    parser.add_argument("--addr-range", type=_parse_int, default=0x10000)
    parser.add_argument("--no-download", action="store_true")
    parser.add_argument("--run-720x4", action="store_true")
    parser.add_argument("--run-720x8", action="store_true", help=argparse.SUPPRESS)
    parser.add_argument("--rounds", type=int, default=720)
    parser.add_argument("--frames-per-round", type=int, default=4)
    parser.add_argument("--payload-len", type=int, default=90)
    parser.add_argument("--pattern-type", type=_parse_int, default=0x00)
    parser.add_argument("--max-retry", type=int, default=3)
    parser.add_argument("--spi-clock-div", type=int, default=DEFAULT_SPI_CLOCK_DIV)
    parser.add_argument("--timeout-cfg", type=_parse_int, default=100000)
    parser.add_argument("--per-packet-timeout-s", type=float, default=1.0)
    parser.add_argument("--poll-interval-s", type=float, default=0.0)
    parser.add_argument("--deadline-ms", type=float, default=7.0)
    parser.add_argument("--reset-before-run", dest="reset_before_run", action="store_true", default=True)
    parser.add_argument("--no-reset-before-run", dest="reset_before_run", action="store_false")
    parser.add_argument("--reset-sleep-s", type=float, default=0.001)
    parser.add_argument("--progress-every", type=int, default=10)
    parser.add_argument("--trace-timing", action="store_true")
    parser.add_argument("--trace-slow-ms", type=float, default=7.0)
    parser.add_argument("--verbose", action="store_true")
    args = parser.parse_args()

    ctrl = load_controller(
        bitfile=args.bitfile,
        ip_name=args.ip_name,
        base_addr=args.base_addr,
        addr_range=args.addr_range,
        download=not args.no_download,
    )
    if args.run_720x4 or args.run_720x8:
        _, _, metrics = ctrl.run_720x4_cpu_managed(
            rounds=args.rounds,
            frames_per_round=args.frames_per_round,
            payload_len=args.payload_len,
            pattern_type=args.pattern_type,
            max_retry=args.max_retry,
            spi_clock_div=args.spi_clock_div,
            timeout_cfg=args.timeout_cfg,
            per_packet_timeout_s=args.per_packet_timeout_s,
            poll_interval_s=args.poll_interval_s,
            deadline_ms=args.deadline_ms,
            reset_before_run=args.reset_before_run,
            reset_sleep_s=args.reset_sleep_s,
            progress_every=args.progress_every,
            verbose=args.verbose,
            trace_timing=args.trace_timing,
            trace_slow_ms=args.trace_slow_ms,
        )
        if not metrics["final_pass"]:
            sys.exit(1)
    else:
        ctrl.run_test(payload_len=16, packet_num=10, spi_clock_div=DEFAULT_SPI_CLOCK_DIV)
