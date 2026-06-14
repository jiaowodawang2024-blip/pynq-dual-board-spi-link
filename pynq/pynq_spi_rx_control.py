#!/usr/bin/env python3
"""PYNQ MMIO control helper for the CPU-managed SPI link RX side."""

import time

try:
    from pynq import Overlay, MMIO
except ImportError:  # Allows importing on a PC for syntax inspection.
    Overlay = None
    MMIO = None


CTRL_OFFSET = 0x00
STATUS_OFFSET = 0x04
CFG2_OFFSET = 0x0C

RX_PACKET_CNT_OFFSET = 0x20
ACK_CNT_OFFSET = 0x24
NACK_CNT_OFFSET = 0x28
CRC_ERROR_CNT_OFFSET = 0x2C
HEADER_ERROR_CNT_OFFSET = 0x30
SEQ_ERROR_CNT_OFFSET = 0x34
PAYLOAD_ERROR_CNT_OFFSET = 0x38
BYTE_ERROR_CNT_OFFSET = 0x3C
BIT_ERROR_CNT_OFFSET = 0x40
LAST_PACKET_ID_OFFSET = 0x44
LAST_ERROR_PACKET_ID_OFFSET = 0x48
LAST_ERROR_TYPE_OFFSET = 0x4C
RUN_ACK_COUNT_OFFSET = 0x50
LIFETIME_ACK_COUNT_OFFSET = 0x54
PENDING_META_OFFSET = 0x58
PENDING_LEN_OFFSET = 0x5C
RX_FIFO_LEVEL_OFFSET = 0x60
RX_FIFO_SPACE_OFFSET = 0x64
RX_ACK_COMMIT_CNT_OFFSET = 0x68
RX_BUSY_DROP_CNT_OFFSET = 0x6C

RX_PAYLOAD_STATUS_OFFSET = 0x80
RX_PAYLOAD_DATA_OFFSET = 0x84

CTRL_CLEAR_STATS = 1 << 0
CTRL_SW_RESET = 1 << 1
CTRL_RUN_START = 1 << 2
CTRL_RUN_ABORT = 1 << 3
CTRL_ACK_COMMIT = 1 << 4
CTRL_ACK_ONLY = 1 << 5
CTRL_NACK_DROP = 1 << 6
CTRL_BUSY_HOLD = 1 << 7
CTRL_CLEAR_RESPONSE = 1 << 8

STATUS_RX_ACTIVE = 1 << 0
STATUS_RESP_ACK = 1 << 1
STATUS_RESP_NACK = 1 << 2
STATUS_RESP_BUSY = 1 << 3
STATUS_PENDING_HEADER_ERROR = 1 << 4
STATUS_PENDING_LENGTH_ERROR = 1 << 5
STATUS_PENDING_CRC_ERROR = 1 << 6
STATUS_POLL_MODE = 1 << 7
STATUS_RX_FIFO_NOT_EMPTY = 1 << 8
STATUS_PACKET_PENDING = 1 << 9
STATUS_PENDING_OK = 1 << 10
STATUS_RESPONSE_VALID = 1 << 11
STATUS_COMMIT_BUSY = 1 << 12
STATUS_RESPONSE_NO_SPACE = 1 << 13
STATUS_CPU_MANAGED = 1 << 14

CFG_CPU_MANAGED_ENABLE = 1 << 9

DEFAULT_IP_CANDIDATES = (
    "pynq_spi_link_rx_top_0",
    "spi_link_rx_top_0",
    "axi_spi_link_rx_0",
    "pynq_spi_link_rx_top",
)


class SpiLinkRxController:
    """MMIO driver for pynq_spi_link_rx_top / spi_link_rx_top registers."""

    def __init__(
        self,
        bitfile="spi_link_rx_pynq.bit",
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
            print("  {}: phys_addr={}, addr_range={}".format(
                name, info.get("phys_addr"), info.get("addr_range")
            ))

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
            if "spi" in lname and "rx" in lname:
                return name, info["phys_addr"], info.get("addr_range", 0x10000)

        raise RuntimeError(
            "Could not find SPI RX AXI-Lite IP in overlay.ip_dict. "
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

    def enable_cpu_managed(self, pattern_type=0):
        self.write_reg(CFG2_OFFSET, (int(pattern_type) & 0xFF) | CFG_CPU_MANAGED_ENABLE)

    def decode_status(self, status=None):
        if status is None:
            status = self.read_reg(STATUS_OFFSET)
        return {
            "raw": status,
            "rx_active": bool(status & STATUS_RX_ACTIVE),
            "response_ack": bool(status & STATUS_RESP_ACK),
            "response_nack": bool(status & STATUS_RESP_NACK),
            "response_busy": bool(status & STATUS_RESP_BUSY),
            "pending_header_error": bool(status & STATUS_PENDING_HEADER_ERROR),
            "pending_length_error": bool(status & STATUS_PENDING_LENGTH_ERROR),
            "pending_crc_error": bool(status & STATUS_PENDING_CRC_ERROR),
            "poll_mode": bool(status & STATUS_POLL_MODE),
            "rx_fifo_not_empty": bool(status & STATUS_RX_FIFO_NOT_EMPTY),
            "packet_pending": bool(status & STATUS_PACKET_PENDING),
            "pending_ok": bool(status & STATUS_PENDING_OK),
            "response_valid": bool(status & STATUS_RESPONSE_VALID),
            "commit_busy": bool(status & STATUS_COMMIT_BUSY),
            "response_no_space": bool(status & STATUS_RESPONSE_NO_SPACE),
            "cpu_managed": bool(status & STATUS_CPU_MANAGED),
        }

    def wait_packet_pending(self, timeout_s=1.0, poll_interval_s=0.0):
        return self._wait_status_mask(STATUS_PACKET_PENDING, timeout_s, poll_interval_s)

    def wait_response_valid(self, timeout_s=1.0, poll_interval_s=0.0):
        return self._wait_status_mask(STATUS_RESPONSE_VALID, timeout_s, poll_interval_s)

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

    def clear_response(self):
        self.pulse_ctrl(CTRL_CLEAR_RESPONSE)

    def ack_commit(self, timeout_s=1.0, poll_interval_s=0.0):
        self.pulse_ctrl(CTRL_ACK_COMMIT)
        return self.wait_response_valid(timeout_s, poll_interval_s)

    def ack_only(self, timeout_s=1.0, poll_interval_s=0.0):
        self.pulse_ctrl(CTRL_ACK_ONLY)
        return self.wait_response_valid(timeout_s, poll_interval_s)

    def nack_drop(self, timeout_s=1.0, poll_interval_s=0.0):
        self.pulse_ctrl(CTRL_NACK_DROP)
        return self.wait_response_valid(timeout_s, poll_interval_s)

    def busy_hold(self, timeout_s=1.0, poll_interval_s=0.0):
        self.pulse_ctrl(CTRL_BUSY_HOLD)
        return self.wait_response_valid(timeout_s, poll_interval_s)

    def payload_available(self):
        status = self.read_reg(RX_PAYLOAD_STATUS_OFFSET)
        return bool(status & 0x1), bool(status & 0x2)

    def read_payload_byte(self):
        value = self.read_reg(RX_PAYLOAD_DATA_OFFSET)
        return value & 0xFF, bool(value & 0x100)

    def read_payload(self, max_bytes=None, timeout_s=1.0, poll_interval_s=0.0):
        data = bytearray()
        t0 = time.monotonic()
        while max_bytes is None or len(data) < int(max_bytes):
            valid, last = self.payload_available()
            if valid:
                byte, last = self.read_payload_byte()
                data.append(byte)
                if last and max_bytes is None:
                    break
                continue
            if time.monotonic() - t0 > timeout_s:
                break
            if poll_interval_s > 0:
                time.sleep(poll_interval_s)
        return bytes(data)

    def counters(self):
        busy_drop = self.read_reg(RX_BUSY_DROP_CNT_OFFSET)
        return {
            "rx_packet_cnt": self.read_reg(RX_PACKET_CNT_OFFSET),
            "ack_cnt": self.read_reg(ACK_CNT_OFFSET),
            "nack_cnt": self.read_reg(NACK_CNT_OFFSET),
            "crc_error_cnt": self.read_reg(CRC_ERROR_CNT_OFFSET),
            "header_error_cnt": self.read_reg(HEADER_ERROR_CNT_OFFSET),
            "seq_error_cnt": self.read_reg(SEQ_ERROR_CNT_OFFSET),
            "payload_error_cnt": self.read_reg(PAYLOAD_ERROR_CNT_OFFSET),
            "byte_error_cnt": self.read_reg(BYTE_ERROR_CNT_OFFSET),
            "bit_error_cnt": self.read_reg(BIT_ERROR_CNT_OFFSET),
            "last_packet_id": self.read_reg(LAST_PACKET_ID_OFFSET) & 0xFFFF,
            "last_error_packet_id": self.read_reg(LAST_ERROR_PACKET_ID_OFFSET) & 0xFFFF,
            "last_error_type": self.read_reg(LAST_ERROR_TYPE_OFFSET),
            "run_ack_count": self.read_reg(RUN_ACK_COUNT_OFFSET) & 0xFFFF,
            "lifetime_ack_count": self.read_reg(LIFETIME_ACK_COUNT_OFFSET),
            "pending_meta": self.read_reg(PENDING_META_OFFSET),
            "pending_len": self.read_reg(PENDING_LEN_OFFSET) & 0xFFFF,
            "rx_fifo_level": self.read_reg(RX_FIFO_LEVEL_OFFSET) & 0x1FFF,
            "rx_fifo_space": self.read_reg(RX_FIFO_SPACE_OFFSET) & 0x1FFF,
            "rx_ack_commit_cnt": self.read_reg(RX_ACK_COMMIT_CNT_OFFSET),
            "rx_nack_drop_cnt": busy_drop & 0xFFFF,
            "rx_busy_hold_cnt": (busy_drop >> 16) & 0xFFFF,
        }

    def print_status(self):
        status = self.decode_status()
        print(
            "STATUS raw=0x{raw:08X} active={rx_active} pending={packet_pending} "
            "pending_ok={pending_ok} response_valid={response_valid} "
            "ack={response_ack} nack={response_nack} busy={response_busy} "
            "no_space={response_no_space} fifo_not_empty={rx_fifo_not_empty} "
            "cpu_managed={cpu_managed}".format(**status)
        )
        return status

    def print_counters(self):
        cnt = self.counters()
        print(
            "RX packets={rx_packet_cnt} ack={ack_cnt} nack={nack_cnt} "
            "crc_err={crc_error_cnt} header_err={header_error_cnt} "
            "fifo_level={rx_fifo_level} fifo_space={rx_fifo_space} "
            "ack_commit={rx_ack_commit_cnt} nack_drop={rx_nack_drop_cnt} "
            "busy_hold={rx_busy_hold_cnt}".format(**cnt)
        )
        return cnt


def load_controller(
    bitfile="spi_link_rx_pynq.bit",
    ip_name=None,
    base_addr=None,
    addr_range=0x10000,
    download=True,
):
    return SpiLinkRxController(
        bitfile=bitfile,
        ip_name=ip_name,
        base_addr=base_addr,
        addr_range=addr_range,
        download=download,
    )


if __name__ == "__main__":
    ctrl = load_controller()
    ctrl.enable_cpu_managed()
    ctrl.print_status()
    ctrl.print_counters()
