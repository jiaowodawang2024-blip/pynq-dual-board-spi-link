#!/usr/bin/env python3
"""PYNQ control helper for dual-SPI RX capture through AXI DMA S2MM."""

import argparse
import sys
import time

try:
    import numpy as np
    from pynq import MMIO, Overlay, allocate
except ImportError:  # Allows syntax checks on a PC.
    np = None
    MMIO = None
    Overlay = None
    allocate = None


CTRL_OFFSET = 0x00
STATUS_OFFSET = 0x04
EXPECTED_RECORDS_OFFSET = 0x08
CAPTURED_RECORDS_OFFSET = 0x0C
AXIS_WORDS_OFFSET = 0x10
SELECTED_LANE_OFFSET = 0x14
LANE0_STATUS_OFFSET = 0x20
LANE1_STATUS_OFFSET = 0x24
LANE0_RX_PKT_OFFSET = 0x30
LANE1_RX_PKT_OFFSET = 0x34
LANE0_ACCEPTED_OFFSET = 0x38
LANE1_ACCEPTED_OFFSET = 0x3C
LANE0_ACK_OFFSET = 0x40
LANE1_ACK_OFFSET = 0x44
LANE0_NACK_OFFSET = 0x48
LANE1_NACK_OFFSET = 0x4C
LANE0_BUSY_OFFSET = 0x50
LANE1_BUSY_OFFSET = 0x54
LANE0_CRC_ERR_OFFSET = 0x58
LANE1_CRC_ERR_OFFSET = 0x5C
LANE0_HDR_ERR_OFFSET = 0x60
LANE1_HDR_ERR_OFFSET = 0x64
LANE0_PAY_ERR_OFFSET = 0x68
LANE1_PAY_ERR_OFFSET = 0x6C
LANE0_FIFO_LEVEL_OFFSET = 0x70
LANE1_FIFO_LEVEL_OFFSET = 0x74
LANE0_LAST_ID_OFFSET = 0x78
LANE1_LAST_ID_OFFSET = 0x7C

CTRL_CLEAR = 1 << 0
CTRL_SW_RESET = 1 << 1
CTRL_CAPTURE_START = 1 << 2
CTRL_CAPTURE_ABORT = 1 << 3

STATUS_CAPTURE_ACTIVE = 1 << 0
STATUS_CAPTURE_DONE = 1 << 1

RECORD_MAGIC = 0x5258504B

DEFAULT_RX_IP_CANDIDATES = (
    "pynq_spi_link_rx_dual_dma_top_0",
    "spi_link_rx_dual_top_0",
    "pynq_spi_link_rx_dual_dma_top",
)

DEFAULT_DMA_CANDIDATES = (
    "axi_dma_0",
    "axi_dma",
)


def _parse_int(value):
    return int(value, 0)


def record_words_for_payload(payload_len):
    return 4 + ((int(payload_len) + 3) // 4)


def expected_payload_byte(packet_id, payload_len, byte_index):
    return ((int(packet_id) * int(payload_len)) + int(byte_index)) & 0xFF


class DualRxRecord:
    def __init__(self, index, lane_id, flags, packet_id, payload_len,
                 record_words, pattern_type, received_crc, payload):
        self.index = index
        self.lane_id = lane_id
        self.flags = flags
        self.packet_id = packet_id
        self.payload_len = payload_len
        self.record_words = record_words
        self.pattern_type = pattern_type
        self.received_crc = received_crc
        self.payload = payload


class SpiLinkDualRxDmaController:
    """MMIO + AXI DMA driver for the dual RX capture overlay."""

    def __init__(
        self,
        bitfile="spi_link_rx_dual_dma_pynq.bit",
        ip_name=None,
        dma_name=None,
        base_addr=None,
        addr_range=0x10000,
        download=True,
    ):
        if Overlay is None or MMIO is None or allocate is None or np is None:
            raise RuntimeError("This script must run on PYNQ with pynq and numpy installed")

        self.overlay = Overlay(bitfile, download=download)
        self.ip_name = ip_name
        self.dma_name = dma_name
        self.base_addr = base_addr
        self.addr_range = addr_range

        print("Available overlay IP:")
        for name, info in self.overlay.ip_dict.items():
            print("  {}: phys_addr={}, addr_range={}".format(
                name, info.get("phys_addr"), info.get("addr_range")
            ))

        if self.base_addr is None:
            self.ip_name, self.base_addr, self.addr_range = self._find_rx_ip(ip_name)
        else:
            print("Using manual RX BASE_ADDR=0x{:08X}, RANGE=0x{:X}".format(
                self.base_addr, self.addr_range
            ))
        self.mmio = MMIO(self.base_addr, self.addr_range)
        self.dma_name, self.dma = self._find_dma(dma_name)
        print("RX MMIO ready: base=0x{:08X}, range=0x{:X}, ip={}".format(
            self.base_addr, self.addr_range, self.ip_name or "manual"
        ))
        print("Using DMA: {}".format(self.dma_name))

    def _find_rx_ip(self, ip_name):
        ip_dict = self.overlay.ip_dict
        candidates = (ip_name,) if ip_name else DEFAULT_RX_IP_CANDIDATES
        for candidate in candidates:
            if candidate and candidate in ip_dict:
                info = ip_dict[candidate]
                return candidate, info["phys_addr"], info.get("addr_range", 0x10000)
        for name, info in ip_dict.items():
            lname = name.lower()
            if "rx" in lname and ("dual" in lname or "dma" in lname):
                return name, info["phys_addr"], info.get("addr_range", 0x10000)
        raise RuntimeError("Could not find dual RX AXI-Lite IP")

    def _find_dma(self, dma_name):
        candidates = (dma_name,) if dma_name else DEFAULT_DMA_CANDIDATES
        for candidate in candidates:
            if candidate and hasattr(self.overlay, candidate):
                dma = getattr(self.overlay, candidate)
                if hasattr(dma, "recvchannel"):
                    return candidate, dma
        for name in self.overlay.ip_dict:
            if "dma" in name.lower() and hasattr(self.overlay, name):
                dma = getattr(self.overlay, name)
                if hasattr(dma, "recvchannel"):
                    return name, dma
        raise RuntimeError("Could not find AXI DMA with recvchannel in overlay")

    def read_reg(self, offset):
        return int(self.mmio.read(offset)) & 0xFFFFFFFF

    def write_reg(self, offset, value):
        self.mmio.write(offset, int(value) & 0xFFFFFFFF)

    def pulse_ctrl(self, mask):
        self.write_reg(CTRL_OFFSET, mask)

    def clear(self):
        self.pulse_ctrl(CTRL_CLEAR)

    def sw_reset(self):
        self.pulse_ctrl(CTRL_SW_RESET)

    def start_capture(self):
        self.pulse_ctrl(CTRL_CAPTURE_START)

    def abort_capture(self):
        self.pulse_ctrl(CTRL_CAPTURE_ABORT)

    def set_expected_records(self, expected_records):
        self.write_reg(EXPECTED_RECORDS_OFFSET, int(expected_records) & 0xFFFFFFFF)

    def status(self):
        raw = self.read_reg(STATUS_OFFSET)
        return {
            "raw": raw,
            "capture_active": bool(raw & STATUS_CAPTURE_ACTIVE),
            "capture_done": bool(raw & STATUS_CAPTURE_DONE),
            "axis_tvalid": bool(raw & (1 << 2)),
            "axis_tready": bool(raw & (1 << 3)),
            "axis_tlast": bool(raw & (1 << 4)),
            "lane0_packet_valid": bool(raw & (1 << 8)),
            "lane1_packet_valid": bool(raw & (1 << 9)),
        }

    def counters(self):
        return {
            "status_raw": self.read_reg(STATUS_OFFSET),
            "expected_records": self.read_reg(EXPECTED_RECORDS_OFFSET),
            "captured_records": self.read_reg(CAPTURED_RECORDS_OFFSET),
            "axis_words": self.read_reg(AXIS_WORDS_OFFSET),
            "selected_lane": self.read_reg(SELECTED_LANE_OFFSET) & 0x3,
            "lane0_status": self.read_reg(LANE0_STATUS_OFFSET),
            "lane1_status": self.read_reg(LANE1_STATUS_OFFSET),
            "lane0_rx_packets": self.read_reg(LANE0_RX_PKT_OFFSET),
            "lane1_rx_packets": self.read_reg(LANE1_RX_PKT_OFFSET),
            "lane0_accepted": self.read_reg(LANE0_ACCEPTED_OFFSET),
            "lane1_accepted": self.read_reg(LANE1_ACCEPTED_OFFSET),
            "lane0_ack": self.read_reg(LANE0_ACK_OFFSET),
            "lane1_ack": self.read_reg(LANE1_ACK_OFFSET),
            "lane0_nack": self.read_reg(LANE0_NACK_OFFSET),
            "lane1_nack": self.read_reg(LANE1_NACK_OFFSET),
            "lane0_busy": self.read_reg(LANE0_BUSY_OFFSET),
            "lane1_busy": self.read_reg(LANE1_BUSY_OFFSET),
            "lane0_crc_err": self.read_reg(LANE0_CRC_ERR_OFFSET),
            "lane1_crc_err": self.read_reg(LANE1_CRC_ERR_OFFSET),
            "lane0_hdr_err": self.read_reg(LANE0_HDR_ERR_OFFSET),
            "lane1_hdr_err": self.read_reg(LANE1_HDR_ERR_OFFSET),
            "lane0_payload_err": self.read_reg(LANE0_PAY_ERR_OFFSET),
            "lane1_payload_err": self.read_reg(LANE1_PAY_ERR_OFFSET),
            "lane0_fifo_level": self.read_reg(LANE0_FIFO_LEVEL_OFFSET),
            "lane1_fifo_level": self.read_reg(LANE1_FIFO_LEVEL_OFFSET),
            "lane0_last_packet_id": self.read_reg(LANE0_LAST_ID_OFFSET) & 0xFFFF,
            "lane1_last_packet_id": self.read_reg(LANE1_LAST_ID_OFFSET) & 0xFFFF,
        }

    def print_counters(self):
        cnt = self.counters()
        print(
            "RX dual counters: expected={expected_records} captured={captured_records} "
            "axis_words={axis_words} lane0_rx={lane0_rx_packets} lane1_rx={lane1_rx_packets} "
            "lane0_acc={lane0_accepted} lane1_acc={lane1_accepted} "
            "lane0_ack={lane0_ack} lane1_ack={lane1_ack} lane0_nack={lane0_nack} "
            "lane1_nack={lane1_nack} lane0_busy={lane0_busy} lane1_busy={lane1_busy} "
            "lane0_crc={lane0_crc_err} lane1_crc={lane1_crc_err} "
            "lane0_hdr={lane0_hdr_err} lane1_hdr={lane1_hdr_err} "
            "lane0_fifo={lane0_fifo_level} lane1_fifo={lane1_fifo_level}".format(**cnt)
        )
        return cnt

    def wait_done(self, timeout_s=30.0, poll_interval_s=0.001):
        t0 = time.monotonic()
        while True:
            status = self.status()
            if status["capture_done"]:
                return status
            if time.monotonic() - t0 > float(timeout_s):
                raise TimeoutError(
                    "Timed out waiting for capture_done, status=0x{:08X}".format(status["raw"])
                )
            if poll_interval_s > 0:
                time.sleep(poll_interval_s)

    def parse_records(self, word_array, expected_count=None):
        words = [int(x) & 0xFFFFFFFF for x in word_array]
        records = []
        idx = 0
        while idx < len(words):
            if words[idx] == 0 and idx + 4 > len(words):
                break
            if idx + 4 > len(words):
                raise RuntimeError("Truncated record header at word {}".format(idx))
            magic = words[idx]
            if magic != RECORD_MAGIC:
                raise RuntimeError(
                    "Bad record magic at word {}: 0x{:08X}".format(idx, magic)
                )
            word1 = words[idx + 1]
            word2 = words[idx + 2]
            word3 = words[idx + 3]
            lane_id = (word1 >> 24) & 0xFF
            flags = (word1 >> 16) & 0xFF
            packet_id = word1 & 0xFFFF
            payload_len = (word2 >> 16) & 0xFFFF
            record_words = word2 & 0xFFFF
            pattern_type = (word3 >> 24) & 0xFF
            received_crc = word3 & 0xFFFF
            if record_words < 4:
                raise RuntimeError("Invalid record_words={} at record {}".format(
                    record_words, len(records)
                ))
            if idx + record_words > len(words):
                raise RuntimeError("Record {} extends past DMA buffer".format(len(records)))
            payload = bytearray()
            for word in words[idx + 4:idx + record_words]:
                payload.extend((
                    (word >> 24) & 0xFF,
                    (word >> 16) & 0xFF,
                    (word >> 8) & 0xFF,
                    word & 0xFF,
                ))
            payload = bytes(payload[:payload_len])
            records.append(DualRxRecord(
                len(records), lane_id, flags, packet_id, payload_len,
                record_words, pattern_type, received_crc, payload,
            ))
            idx += record_words
            if expected_count is not None and len(records) >= int(expected_count):
                break
        return records

    def verify_records(self, records, expected_per_lane, payload_len,
                       check_payload=True):
        errors = []
        by_lane = {0: [], 1: []}
        for record in records:
            by_lane.setdefault(record.lane_id, []).append(record)
            if record.lane_id not in (0, 1):
                errors.append("record {} invalid lane_id {}".format(
                    record.index, record.lane_id
                ))
            if record.payload_len != int(payload_len):
                errors.append("record {} lane{} packet{} payload_len {} expected {}".format(
                    record.index, record.lane_id, record.packet_id,
                    record.payload_len, payload_len
                ))
            if record.record_words != record_words_for_payload(record.payload_len):
                errors.append("record {} record_words {} mismatch payload_len {}".format(
                    record.index, record.record_words, record.payload_len
                ))
            if check_payload:
                for byte_index, byte_value in enumerate(record.payload):
                    exp = expected_payload_byte(record.packet_id, payload_len, byte_index)
                    if byte_value != exp:
                        errors.append(
                            "record {} lane{} packet{} payload[{}] got 0x{:02X} expected 0x{:02X}".format(
                                record.index, record.lane_id, record.packet_id,
                                byte_index, byte_value, exp
                            )
                        )
                        break

        for lane_id in (0, 1):
            lane_records = sorted(by_lane.get(lane_id, []), key=lambda item: item.packet_id)
            if len(lane_records) != int(expected_per_lane):
                errors.append("lane{} count {} expected {}".format(
                    lane_id, len(lane_records), expected_per_lane
                ))
                continue
            for expected_id, record in enumerate(lane_records):
                if record.packet_id != expected_id:
                    errors.append("lane{} packet_id gap at index {} got {}".format(
                        lane_id, expected_id, record.packet_id
                    ))
                    break
        return errors

    def run_dual_capture(
        self,
        rounds=720,
        frames_per_round=4,
        payload_len=90,
        timeout_s=60.0,
        poll_interval_s=0.001,
        check_payload=True,
        progress=True,
    ):
        rounds = int(rounds)
        frames_per_round = int(frames_per_round)
        payload_len = int(payload_len)
        expected_per_lane = rounds * frames_per_round
        expected_records = 2 * expected_per_lane
        words_per_record = record_words_for_payload(payload_len)
        total_words = expected_records * words_per_record

        if expected_records <= 0:
            raise ValueError("expected record count must be positive")
        if payload_len < 0 or payload_len > 0xFFFF:
            raise ValueError("payload_len must fit in 16 bits")

        print(
            "RX dual DMA capture: rounds={} frames_per_round={} payload_len={} "
            "expected_records={} words_per_record={} total_words={}".format(
                rounds, frames_per_round, payload_len, expected_records,
                words_per_record, total_words
            )
        )

        buf = allocate(shape=(total_words,), dtype=np.uint32)
        try:
            buf[:] = 0
            if hasattr(buf, "flush"):
                buf.flush()

            self.abort_capture()
            self.clear()
            self.set_expected_records(expected_records)
            self.dma.recvchannel.transfer(buf)
            t0 = time.monotonic()
            self.start_capture()
            status = self.wait_done(timeout_s=timeout_s, poll_interval_s=poll_interval_s)
            self.dma.recvchannel.wait()
            elapsed_s = time.monotonic() - t0
            if hasattr(buf, "invalidate"):
                buf.invalidate()

            counters = self.print_counters()
            records = self.parse_records(buf, expected_count=expected_records)
            errors = self.verify_records(
                records,
                expected_per_lane=expected_per_lane,
                payload_len=payload_len,
                check_payload=check_payload,
            )
            final_pass = (
                len(errors) == 0 and
                len(records) == expected_records and
                counters["captured_records"] == expected_records and
                counters["lane0_accepted"] == expected_per_lane and
                counters["lane1_accepted"] == expected_per_lane and
                counters["lane0_nack"] == 0 and
                counters["lane1_nack"] == 0 and
                counters["lane0_crc_err"] == 0 and
                counters["lane1_crc_err"] == 0 and
                counters["lane0_hdr_err"] == 0 and
                counters["lane1_hdr_err"] == 0
            )
            if progress:
                print("RX dual parsed records={} elapsed_s={:.6f}".format(
                    len(records), elapsed_s
                ))
                if errors:
                    print("RX dual verification errors:")
                    for error in errors[:20]:
                        print("  {}".format(error))
                    if len(errors) > 20:
                        print("  ... {} more".format(len(errors) - 20))
            summary = {
                "rounds": rounds,
                "frames_per_round": frames_per_round,
                "payload_len": payload_len,
                "expected_per_lane": expected_per_lane,
                "expected_records": expected_records,
                "words_per_record": words_per_record,
                "total_words": total_words,
                "records": len(records),
                "elapsed_s": elapsed_s,
                "errors": errors,
                "final_pass": final_pass,
                "status": status,
                "counters": counters,
            }
            print(
                "RX dual summary: records={} expected={} lane0={} lane1={} "
                "axis_words={} busy0={} busy1={} final_pass={}".format(
                    len(records), expected_records,
                    counters["lane0_accepted"], counters["lane1_accepted"],
                    counters["axis_words"], counters["lane0_busy"],
                    counters["lane1_busy"], final_pass,
                )
            )
            return records, summary
        finally:
            try:
                buf.freebuffer()
            except AttributeError:
                pass


def load_controller(
    bitfile="spi_link_rx_dual_dma_pynq.bit",
    ip_name=None,
    dma_name=None,
    base_addr=None,
    addr_range=0x10000,
    download=True,
):
    return SpiLinkDualRxDmaController(
        bitfile=bitfile,
        ip_name=ip_name,
        dma_name=dma_name,
        base_addr=base_addr,
        addr_range=addr_range,
        download=download,
    )


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="PYNQ dual SPI RX DMA control")
    parser.add_argument("--bitfile", default="spi_link_rx_dual_dma_pynq.bit")
    parser.add_argument("--ip-name", default=None)
    parser.add_argument("--dma-name", default=None)
    parser.add_argument("--base-addr", type=_parse_int, default=None)
    parser.add_argument("--addr-range", type=_parse_int, default=0x10000)
    parser.add_argument("--no-download", action="store_true")
    parser.add_argument("--run-dual-720x4", action="store_true")
    parser.add_argument("--rounds", type=int, default=720)
    parser.add_argument("--frames-per-round", type=int, default=4)
    parser.add_argument("--payload-len", type=int, default=90)
    parser.add_argument("--timeout-s", type=float, default=60.0)
    parser.add_argument("--poll-interval-s", type=float, default=0.001)
    parser.add_argument("--no-payload-check", action="store_true")
    args = parser.parse_args()

    ctrl = load_controller(
        bitfile=args.bitfile,
        ip_name=args.ip_name,
        dma_name=args.dma_name,
        base_addr=args.base_addr,
        addr_range=args.addr_range,
        download=not args.no_download,
    )
    if args.run_dual_720x4:
        _, summary = ctrl.run_dual_capture(
            rounds=args.rounds,
            frames_per_round=args.frames_per_round,
            payload_len=args.payload_len,
            timeout_s=args.timeout_s,
            poll_interval_s=args.poll_interval_s,
            check_payload=not args.no_payload_check,
        )
        if not summary["final_pass"]:
            sys.exit(1)
    else:
        print(ctrl.status())
        ctrl.print_counters()
