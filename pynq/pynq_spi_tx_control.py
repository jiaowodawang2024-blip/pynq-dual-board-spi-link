#!/usr/bin/env python3
"""PYNQ MMIO control helper for the two-FPGA SPI link TX demo.

Copy this file next to the Vivado-exported .bit/.hwh files on the PYNQ board.
The .bit and .hwh should share the same basename so Overlay.ip_dict contains
the AXI-Lite IP address map.
"""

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

CTRL_START_TEST = 1 << 0
CTRL_CLEAR_STATS = 1 << 1
CTRL_SW_RESET = 1 << 2

STATUS_BUSY = 1 << 0
STATUS_TEST_DONE = 1 << 1
STATUS_ERROR = 1 << 2
STATUS_WAITING_ACK = 1 << 3


DEFAULT_IP_CANDIDATES = (
    "pynq_spi_link_tx_top_0",
    "spi_link_tx_top_0",
    "axi_spi_link_tx_0",
    "pynq_spi_link_tx_top",
)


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
        }

    def print_status(self):
        decoded = self.decode_status()
        print(
            "STATUS raw=0x{raw:08X} busy={busy} done={test_done} "
            "error={error} waiting_ack={waiting_ack}".format(**decoded)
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
            "over_time_limit={over_time_limit_cnt}".format(**cnt)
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
        max_retry=3,
        spi_clock_div=200,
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
        spi_clock_div=200,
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
            max_retry=max_retry,
            spi_clock_div=spi_clock_div,
            timeout_cfg=timeout_cfg,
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
        clock_div_values=(200, 100, 50, 20, 10, 5, 2),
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
    ctrl = load_controller()
    ctrl.run_test(payload_len=16, packet_num=10, spi_clock_div=200)
