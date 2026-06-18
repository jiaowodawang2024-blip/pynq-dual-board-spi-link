#!/usr/bin/env python3
"""PYNQ MMIO control helper for the CPU-managed SPI link RX side."""

import argparse
import sys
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


def _parse_int(value):
    return int(value, 0)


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

    def ack_commit_fast(self):
        self.pulse_ctrl(CTRL_ACK_COMMIT)

    def ack_only(self, timeout_s=1.0, poll_interval_s=0.0):
        self.pulse_ctrl(CTRL_ACK_ONLY)
        return self.wait_response_valid(timeout_s, poll_interval_s)

    def nack_drop(self, timeout_s=1.0, poll_interval_s=0.0):
        self.pulse_ctrl(CTRL_NACK_DROP)
        return self.wait_response_valid(timeout_s, poll_interval_s)

    def nack_drop_fast(self):
        self.pulse_ctrl(CTRL_NACK_DROP)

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

    def read_payload_exact(self, expected_len, timeout_s=1.0, poll_interval_s=0.0):
        expected_len = int(expected_len)
        data = bytearray()
        last_seen = False
        t0 = time.monotonic()
        while len(data) < expected_len:
            valid, _ = self.payload_available()
            if valid:
                byte, last = self.read_payload_byte()
                data.append(byte)
                last_seen = bool(last)
                if last and len(data) != expected_len:
                    raise RuntimeError(
                        "RX payload ended early: got {} expected {}".format(
                            len(data), expected_len
                        )
                    )
                continue
            if time.monotonic() - t0 > timeout_s:
                raise TimeoutError(
                    "Timed out reading RX payload: got {} expected {}".format(
                        len(data), expected_len
                    )
                )
            if poll_interval_s > 0:
                time.sleep(poll_interval_s)

        if expected_len > 0 and not last_seen:
            raise RuntimeError(
                "RX payload did not assert last on byte {}".format(expected_len - 1)
            )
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

    def debug_snapshot(self):
        busy_drop = self.read_reg(RX_BUSY_DROP_CNT_OFFSET)
        raw_status = self.read_reg(STATUS_OFFSET)
        pending_meta = self.read_reg(PENDING_META_OFFSET)
        pending_len_raw = self.read_reg(PENDING_LEN_OFFSET)
        return {
            "status_raw": raw_status,
            "status": self.decode_status(raw_status),
            "pending_meta": pending_meta,
            "pending_len_raw": pending_len_raw,
            "pending_packet_id": pending_meta & 0xFFFF,
            "response_code": (pending_meta >> 16) & 0xFF,
            "response_no_space_meta": bool(pending_meta & (1 << 24)),
            "pending_valid_meta": bool(pending_meta & (1 << 25)),
            "pending_crc_error_meta": bool(pending_meta & (1 << 26)),
            "pending_length_error_meta": bool(pending_meta & (1 << 27)),
            "pending_header_error_meta": bool(pending_meta & (1 << 28)),
            "pending_len": pending_len_raw & 0xFFFF,
            "response_valid_len": bool(pending_len_raw & (1 << 17)),
            "packet_pending_len": bool(pending_len_raw & (1 << 18)),
            "rx_fifo_level": self.read_reg(RX_FIFO_LEVEL_OFFSET) & 0x1FFF,
            "rx_fifo_space": self.read_reg(RX_FIFO_SPACE_OFFSET) & 0x1FFF,
            "rx_ack_commit_cnt": self.read_reg(RX_ACK_COMMIT_CNT_OFFSET),
            "rx_nack_drop_cnt": busy_drop & 0xFFFF,
            "rx_busy_hold_cnt": (busy_drop >> 16) & 0xFFFF,
        }

    def print_debug_snapshot(self, label, packet_idx=None):
        snap = self.debug_snapshot()
        status = snap["status"]
        packet_text = "" if packet_idx is None else " packet={}".format(packet_idx)
        print(
            "RX_DEBUG {}{} STATUS=0x{:08X} pending={} pending_ok={} "
            "resp_valid={} resp_ack={} resp_nack={} resp_busy={} no_space={} "
            "PENDING_META=0x{:08X} pending_id={} response_code=0x{:02X} "
            "pending_valid_meta={} hdr_err_meta={} len_err_meta={} crc_err_meta={} "
            "PENDING_LEN=0x{:08X} pending_len={} packet_pending_len={} "
            "response_valid_len={} fifo_level={} fifo_space={} "
            "ack_commit_cnt={} nack_drop_cnt={} busy_hold_cnt={}".format(
                label,
                packet_text,
                snap["status_raw"],
                status["packet_pending"],
                status["pending_ok"],
                status["response_valid"],
                status["response_ack"],
                status["response_nack"],
                status["response_busy"],
                status["response_no_space"],
                snap["pending_meta"],
                snap["pending_packet_id"],
                snap["response_code"],
                snap["pending_valid_meta"],
                snap["pending_header_error_meta"],
                snap["pending_length_error_meta"],
                snap["pending_crc_error_meta"],
                snap["pending_len_raw"],
                snap["pending_len"],
                snap["packet_pending_len"],
                snap["response_valid_len"],
                snap["rx_fifo_level"],
                snap["rx_fifo_space"],
                snap["rx_ack_commit_cnt"],
                snap["rx_nack_drop_cnt"],
                snap["rx_busy_hold_cnt"],
            )
        )
        return snap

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

    def run_720x8_receiver(
        self,
        rounds=720,
        frames_per_round=8,
        payload_len=90,
        pattern_type=0x00,
        start_timeout_s=120.0,
        packet_timeout_s=1.0,
        payload_timeout_s=1.0,
        poll_interval_s=0.0,
        deadline_ms=7.0,
        clear=True,
        progress_every=10,
        verbose=False,
        strict_per_packet_checks=False,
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

        if clear:
            self.clear_stats()
        self.enable_cpu_managed(pattern_type=pattern_type)

        print(
            "RX 720x8 CPU-managed: rounds={} frames_per_round={} "
            "payload_len={} total_packets={} start_timeout_s={:.3f} "
            "deadline_ms={:.3f} strict_per_packet_checks={}".format(
                rounds,
                frames_per_round,
                payload_len,
                total_packets,
                float(start_timeout_s),
                float(deadline_ms),
                strict_per_packet_checks,
            )
        )

        ack_commit_cnt = 0
        nack_drop_cnt = 0
        bad_pending_cnt = 0
        payload_read_disabled = True
        payload_bytes_read = 0
        deadline_fail_rounds = 0
        slow_rounds = 0
        max_wait_pending_ms = 0.0
        max_ack_commit_ms = 0.0
        round_times_s = []
        t_start = time.monotonic()

        for round_idx in range(rounds):
            t_round = None
            t_trace_round = time.monotonic()
            round_trace = [] if trace_timing else None
            for frame_idx in range(frames_per_round):
                packet_idx = round_idx * frames_per_round + frame_idx
                t_packet_start = time.monotonic()
                wait_timeout_s = (
                    start_timeout_s if packet_idx == 0 else packet_timeout_s
                )
                t_op = time.monotonic()
                raw_status = self.wait_packet_pending(
                    timeout_s=wait_timeout_s,
                    poll_interval_s=poll_interval_s,
                )
                wait_pending_ms = (time.monotonic() - t_op) * 1000.0
                max_wait_pending_ms = max(max_wait_pending_ms, wait_pending_ms)
                if t_round is None:
                    t_round = time.monotonic()

                status = self.decode_status(raw_status)
                pending_len = None
                pending_packet_id = None
                pending_ok = status["pending_ok"]
                ack_commit_ms = 0.0
                debug_snapshot = False
                final_raw_status = raw_status

                if strict_per_packet_checks or verbose:
                    counters_before = self.counters()
                    pending_len = counters_before["pending_len"]
                    pending_packet_id = counters_before["pending_meta"] & 0xFFFF
                    pending_ok = pending_ok and pending_len == payload_len

                if verbose:
                    print(
                        "round={} frame={} packet={} pending_id={} "
                        "pending_len={} status={}".format(
                            round_idx,
                            frame_idx,
                            packet_idx,
                            pending_packet_id,
                            pending_len,
                            status,
                        )
                    )

                if pending_ok:
                    if packet_idx == 0:
                        debug_snapshot = True
                        t_op = time.monotonic()
                        self.print_debug_snapshot("before_ack_commit", packet_idx)
                        raw_response = self.ack_commit(
                            timeout_s=packet_timeout_s,
                            poll_interval_s=poll_interval_s,
                        )
                        response = self.decode_status(raw_response)
                        self.print_debug_snapshot("after_ack_commit", packet_idx)
                        ack_commit_ms = (time.monotonic() - t_op) * 1000.0
                        final_raw_status = raw_response
                        if not response["response_ack"]:
                            raise RuntimeError(
                                "ACK_COMMIT did not produce ACK for packet {}: status=0x{:08X}".format(
                                    packet_idx, raw_response
                                )
                            )
                    elif strict_per_packet_checks:
                        t_op = time.monotonic()
                        raw_response = self.ack_commit(
                            timeout_s=packet_timeout_s,
                            poll_interval_s=poll_interval_s,
                        )
                        response = self.decode_status(raw_response)
                        ack_commit_ms = (time.monotonic() - t_op) * 1000.0
                        final_raw_status = raw_response
                        if not response["response_ack"]:
                            raise RuntimeError(
                                "ACK_COMMIT did not produce ACK for packet {}: status=0x{:08X}".format(
                                    packet_idx, raw_response
                                )
                            )
                    else:
                        t_op = time.monotonic()
                        self.ack_commit_fast()
                        ack_commit_ms = (time.monotonic() - t_op) * 1000.0
                    ack_commit_cnt += 1
                else:
                    bad_pending_cnt += 1
                    nack_drop_cnt += 1
                    if strict_per_packet_checks:
                        self.nack_drop(
                            timeout_s=packet_timeout_s,
                            poll_interval_s=poll_interval_s,
                        )
                    else:
                        self.nack_drop_fast()
                max_ack_commit_ms = max(max_ack_commit_ms, ack_commit_ms)

                if round_trace is not None:
                    round_trace.append({
                        "round_idx": round_idx,
                        "frame_idx": frame_idx,
                        "packet_idx": packet_idx,
                        "wait_pending_ms": wait_pending_ms,
                        "ack_commit_ms": ack_commit_ms,
                        "packet_ms": (time.monotonic() - t_packet_start) * 1000.0,
                        "pending_ok": pending_ok,
                        "status_raw": final_raw_status,
                        "debug_snapshot": debug_snapshot,
                    })

            elapsed_s = time.monotonic() - (t_round or time.monotonic())
            round_times_s.append(elapsed_s)
            if elapsed_s > deadline_s:
                deadline_fail_rounds += 1
            elapsed_ms = elapsed_s * 1000.0
            trace_elapsed_ms = (time.monotonic() - t_trace_round) * 1000.0
            if trace_elapsed_ms > float(trace_slow_ms):
                slow_rounds += 1

            if trace_timing:
                round_wait_ms = sum(item["wait_pending_ms"] for item in round_trace)
                round_ack_ms = sum(item["ack_commit_ms"] for item in round_trace)
                print(
                    "RX timing round={} round_ms={:.3f} trace_round_ms={:.3f} "
                    "wait_pending_ms={:.3f} ack_commit_ms={:.3f} "
                    "pending_ok_count={}/{}".format(
                        round_idx,
                        elapsed_ms,
                        trace_elapsed_ms,
                        round_wait_ms,
                        round_ack_ms,
                        sum(1 for item in round_trace if item["pending_ok"]),
                        len(round_trace),
                    )
                )
                if trace_elapsed_ms > float(trace_slow_ms):
                    for item in round_trace:
                        print(
                            "RX timing detail round={round_idx} frame={frame_idx} "
                            "packet={packet_idx} wait_pending_ms={wait_pending_ms:.3f} "
                            "ack_commit_ms={ack_commit_ms:.3f} packet_ms={packet_ms:.3f} "
                            "pending_ok={pending_ok} debug_snapshot={debug_snapshot} "
                            "status_raw=0x{status_raw:08X}".format(**item)
                        )

            if progress_every and (
                ((round_idx + 1) % int(progress_every) == 0) or
                (round_idx + 1 == rounds)
            ):
                print(
                    "RX progress round={}/{} last_round_ms={:.3f} "
                    "deadline_fail_rounds={} payload_read_disabled={}".format(
                        round_idx + 1,
                        rounds,
                        elapsed_s * 1000.0,
                        deadline_fail_rounds,
                        payload_read_disabled,
                    )
                )

        counters = self.print_counters()
        total_elapsed_s = time.monotonic() - t_start
        max_round_s = max(round_times_s) if round_times_s else 0.0
        avg_round_s = sum(round_times_s) / float(len(round_times_s) or 1)
        summary = {
            "rounds": rounds,
            "frames_per_round": frames_per_round,
            "packet_num": total_packets,
            "payload_len": payload_len,
            "deadline_ms": float(deadline_ms),
            "deadline_fail_rounds": deadline_fail_rounds,
            "max_round_ms": max_round_s * 1000.0,
            "avg_round_ms": avg_round_s * 1000.0,
            "elapsed_s": total_elapsed_s,
            "ack_commit_cnt": ack_commit_cnt,
            "nack_drop_cnt": nack_drop_cnt,
            "bad_pending_cnt": bad_pending_cnt,
            "payload_read_disabled": payload_read_disabled,
            "payload_bytes_read": payload_bytes_read,
            "strict_per_packet_checks": strict_per_packet_checks,
            "max_wait_pending_ms": max_wait_pending_ms,
            "max_ack_commit_ms": max_ack_commit_ms,
            "slow_rounds": slow_rounds,
        }
        final_pass = (
            ack_commit_cnt == total_packets and
            bad_pending_cnt == 0 and
            deadline_fail_rounds == 0 and
            payload_read_disabled and
            counters["rx_ack_commit_cnt"] == total_packets and
            counters["rx_nack_drop_cnt"] == 0 and
            counters["crc_error_cnt"] == 0 and
            counters["header_error_cnt"] == 0
        )
        summary["final_pass"] = final_pass
        print(
            "RX 720x8 summary: packets={} rounds={} deadline_fail_rounds={} "
            "max_round_ms={:.3f} avg_round_ms={:.3f} elapsed_s={:.6f} "
            "ack_commit_cnt={} nack_drop_cnt={} bad_pending_cnt={} "
            "payload_read_disabled={} payload_bytes_read={} crc_err={} header_err={} "
            "hw_ack_commit_cnt={} hw_nack_drop_cnt={} strict_per_packet_checks={} "
            "max_wait_pending_ms={:.3f} max_ack_commit_ms={:.3f} slow_rounds={} "
            "final_pass={}".format(
                total_packets,
                rounds,
                deadline_fail_rounds,
                summary["max_round_ms"],
                summary["avg_round_ms"],
                total_elapsed_s,
                ack_commit_cnt,
                nack_drop_cnt,
                bad_pending_cnt,
                payload_read_disabled,
                payload_bytes_read,
                counters["crc_error_cnt"],
                counters["header_error_cnt"],
                counters["rx_ack_commit_cnt"],
                counters["rx_nack_drop_cnt"],
                strict_per_packet_checks,
                max_wait_pending_ms,
                max_ack_commit_ms,
                slow_rounds,
                final_pass,
            )
        )
        return self.decode_status(), counters, summary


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
    parser = argparse.ArgumentParser(description="PYNQ SPI link RX control")
    parser.add_argument("--bitfile", default="spi_link_rx_pynq.bit")
    parser.add_argument("--ip-name", default=None)
    parser.add_argument("--base-addr", type=_parse_int, default=None)
    parser.add_argument("--addr-range", type=_parse_int, default=0x10000)
    parser.add_argument("--no-download", action="store_true")
    parser.add_argument("--run-720x8", action="store_true")
    parser.add_argument("--rounds", type=int, default=720)
    parser.add_argument("--frames-per-round", type=int, default=8)
    parser.add_argument("--payload-len", type=int, default=90)
    parser.add_argument("--pattern-type", type=_parse_int, default=0x00)
    parser.add_argument("--start-timeout-s", type=float, default=120.0)
    parser.add_argument("--packet-timeout-s", type=float, default=1.0)
    parser.add_argument("--payload-timeout-s", type=float, default=1.0)
    parser.add_argument("--poll-interval-s", type=float, default=0.0)
    parser.add_argument("--deadline-ms", type=float, default=7.0)
    parser.add_argument("--progress-every", type=int, default=10)
    parser.add_argument("--trace-timing", action="store_true")
    parser.add_argument("--trace-slow-ms", type=float, default=7.0)
    parser.add_argument(
        "--strict-per-packet-checks",
        action="store_true",
        help="Restore the slower per-frame counters/readback validation path.",
    )
    parser.add_argument("--verbose", action="store_true")
    args = parser.parse_args()

    ctrl = load_controller(
        bitfile=args.bitfile,
        ip_name=args.ip_name,
        base_addr=args.base_addr,
        addr_range=args.addr_range,
        download=not args.no_download,
    )
    if args.run_720x8:
        _, _, summary = ctrl.run_720x8_receiver(
            rounds=args.rounds,
            frames_per_round=args.frames_per_round,
            payload_len=args.payload_len,
            pattern_type=args.pattern_type,
            start_timeout_s=args.start_timeout_s,
            packet_timeout_s=args.packet_timeout_s,
            payload_timeout_s=args.payload_timeout_s,
            poll_interval_s=args.poll_interval_s,
            deadline_ms=args.deadline_ms,
            progress_every=args.progress_every,
            verbose=args.verbose,
            strict_per_packet_checks=args.strict_per_packet_checks,
            trace_timing=args.trace_timing,
            trace_slow_ms=args.trace_slow_ms,
        )
        if not summary["final_pass"]:
            sys.exit(1)
    else:
        ctrl.enable_cpu_managed()
        ctrl.print_status()
        ctrl.print_counters()
