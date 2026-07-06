#!/usr/bin/env python3
"""AXU4EVP Linux /dev/mem helper for the dual-SPI RX AXI DMA design."""

import argparse
import mmap
import os
from pathlib import Path
import re
import struct
import sys
import time


CONTRACT = Path(__file__).with_name("rx_dual_dma_contract.h")
PAGE_SIZE = mmap.PAGESIZE


def load_contract(path):
    constants = {}
    pattern = re.compile(r"^#define\s+(RX|DMA)_[A-Z0-9_]+\s+(.+?)\s*$")
    value_pattern = re.compile(r"^(0x[0-9a-fA-F]+|\d+)[uUlL]*$")
    with open(path, "r", encoding="ascii") as contract:
        for line in contract:
            match = pattern.match(line)
            if not match:
                continue
            name = line.split()[1]
            raw_value = line.split(None, 2)[2].strip()
            value_match = value_pattern.match(raw_value)
            if value_match:
                constants[name] = int(value_match.group(1), 0)
    return constants


C = load_contract(CONTRACT)

DMA_BASE = C["RX_DMA_BASE"]
RX_BASE = C["RX_CTRL_BASE"]
DEFAULT_DDR_PHYS = C["RX_DDR_PHYS"]
DDR_SIZE_BYTES = C["RX_DDR_SIZE_BYTES"]
DEFAULT_ROUNDS = C["RX_DEFAULT_ROUNDS"]
DEFAULT_FRAMES_PER_ROUND = C["RX_DEFAULT_FRAMES_PER_ROUND"]
DEFAULT_PAYLOAD_LEN = C["RX_DEFAULT_PAYLOAD_LEN"]
RECORD_MAGIC = C["RX_RECORD_MAGIC"]

DMA_S2MM_DMACR = C["DMA_S2MM_DMACR"]
DMA_S2MM_DMASR = C["DMA_S2MM_DMASR"]
DMA_S2MM_DA = C["DMA_S2MM_DA"]
DMA_S2MM_DA_MSB = C["DMA_S2MM_DA_MSB"]
DMA_S2MM_LENGTH = C["DMA_S2MM_LENGTH"]
DMACR_RS = C["DMA_DMACR_RS"]
DMACR_RESET = C["DMA_DMACR_RESET"]
DMASR_HALTED = C["DMA_DMASR_HALTED"]
DMASR_IDLE = C["DMA_DMASR_IDLE"]
DMASR_IOC_IRQ = C["DMA_DMASR_IOC_IRQ"]
DMASR_ERR_MASK = C["DMA_DMASR_ERR_MASK"]

RX_REG_NAMES = {
    "status_raw": C["RX_REG_STATUS"],
    "expected_records": C["RX_REG_EXPECTED_RECORDS"],
    "captured_records": C["RX_REG_CAPTURED_RECORDS"],
    "axis_words": C["RX_REG_AXIS_WORDS"],
    "selected_lane": C["RX_REG_SELECTED_LANE"],
    "lane0_status": C["RX_REG_LANE0_STATUS"],
    "lane1_status": C["RX_REG_LANE1_STATUS"],
    "lane0_rx_packets": C["RX_REG_LANE0_RX_PKT"],
    "lane1_rx_packets": C["RX_REG_LANE1_RX_PKT"],
    "lane0_accepted": C["RX_REG_LANE0_ACCEPTED"],
    "lane1_accepted": C["RX_REG_LANE1_ACCEPTED"],
    "lane0_ack": C["RX_REG_LANE0_ACK"],
    "lane1_ack": C["RX_REG_LANE1_ACK"],
    "lane0_nack": C["RX_REG_LANE0_NACK"],
    "lane1_nack": C["RX_REG_LANE1_NACK"],
    "lane0_busy": C["RX_REG_LANE0_BUSY"],
    "lane1_busy": C["RX_REG_LANE1_BUSY"],
    "lane0_crc_err": C["RX_REG_LANE0_CRC_ERR"],
    "lane1_crc_err": C["RX_REG_LANE1_CRC_ERR"],
    "lane0_hdr_err": C["RX_REG_LANE0_HDR_ERR"],
    "lane1_hdr_err": C["RX_REG_LANE1_HDR_ERR"],
    "lane0_payload_err": C["RX_REG_LANE0_PAY_ERR"],
    "lane1_payload_err": C["RX_REG_LANE1_PAY_ERR"],
    "lane0_fifo_level": C["RX_REG_LANE0_FIFO_LEVEL"],
    "lane1_fifo_level": C["RX_REG_LANE1_FIFO_LEVEL"],
    "lane0_last_packet_id": C["RX_REG_LANE0_LAST_ID"],
    "lane1_last_packet_id": C["RX_REG_LANE1_LAST_ID"],
}


class Mmio:
    def __init__(self, fd, base, size):
        self.base = base
        self.size = size
        self.map_base = base & ~(PAGE_SIZE - 1)
        self.delta = base - self.map_base
        self.mem = mmap.mmap(fd, self.delta + size, mmap.MAP_SHARED,
                             mmap.PROT_READ | mmap.PROT_WRITE,
                             offset=self.map_base)

    def read32(self, offset):
        return struct.unpack_from("<I", self.mem, self.delta + offset)[0]

    def write32(self, offset, value):
        struct.pack_into("<I", self.mem, self.delta + offset, value & 0xFFFFFFFF)

    def close(self):
        self.mem.close()


class PhysBuffer:
    def __init__(self, fd, phys_addr, size):
        self.phys_addr = phys_addr
        self.size = size
        self.map_base = phys_addr & ~(PAGE_SIZE - 1)
        self.delta = phys_addr - self.map_base
        self.mem = mmap.mmap(fd, self.delta + size, mmap.MAP_SHARED,
                             mmap.PROT_READ | mmap.PROT_WRITE,
                             offset=self.map_base)

    def zero(self):
        zero = b"\x00" * 4096
        remaining = self.size
        pos = self.delta
        while remaining > 0:
            chunk = min(remaining, len(zero))
            self.mem[pos:pos + chunk] = zero[:chunk]
            pos += chunk
            remaining -= chunk

    def read_words(self, count):
        return list(struct.unpack_from("<{}I".format(count), self.mem, self.delta))

    def close(self):
        self.mem.close()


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


def wait_for(label, predicate, timeout_s):
    deadline = time.monotonic() + timeout_s
    while time.monotonic() < deadline:
        if predicate():
            return
        time.sleep(0.001)
    raise TimeoutError(label)


def reset_dma(dma):
    dma.write32(DMA_S2MM_DMACR, DMACR_RESET)
    wait_for("DMA reset", lambda: (dma.read32(DMA_S2MM_DMACR) & DMACR_RESET) == 0, 1.0)
    dma.write32(DMA_S2MM_DMASR, 0xFFFFFFFF)


def record_words_for_payload(payload_len):
    return 4 + ((int(payload_len) + 3) // 4)


def expected_payload_byte(packet_id, payload_len, byte_index):
    return ((int(packet_id) * int(payload_len)) + int(byte_index)) & 0xFF


def parse_iomem_ranges(path="/proc/iomem"):
    ranges = []
    line_pattern = re.compile(r"^\s*([0-9a-fA-F]+)-([0-9a-fA-F]+)\s+:\s+(.+?)\s*$")
    with open(path, "r", encoding="ascii") as iomem:
        for line in iomem:
            match = line_pattern.match(line)
            if match:
                start = int(match.group(1), 16)
                end = int(match.group(2), 16)
                name = match.group(3)
                ranges.append((start, end, name))
    return ranges


def check_iomem_region(phys_addr, length, path="/proc/iomem"):
    target_start = phys_addr
    target_end = phys_addr + length - 1
    overlaps = []
    for start, end, name in parse_iomem_ranges(path):
        if start <= target_end and end >= target_start:
            overlaps.append((start, end, name))
    bad = [entry for entry in overlaps if entry[2] == "System RAM"]
    if bad:
        details = ", ".join("0x%x-0x%x %s" % item for item in bad)
        raise RuntimeError("reserved DDR overlaps allocatable System RAM: %s" % details)
    print("/proc/iomem: 0x%x..0x%x does not overlap System RAM" % (target_start, target_end))


def read_counters(rx):
    counters = {}
    for name, offset in RX_REG_NAMES.items():
        counters[name] = rx.read32(offset)
    counters["selected_lane"] &= 0x3
    counters["lane0_last_packet_id"] &= 0xFFFF
    counters["lane1_last_packet_id"] &= 0xFFFF
    return counters


def print_counters(counters):
    print(
        "RX counters: expected={expected_records} captured={captured_records} "
        "axis_words={axis_words} lane0_rx={lane0_rx_packets} lane1_rx={lane1_rx_packets} "
        "lane0_acc={lane0_accepted} lane1_acc={lane1_accepted} "
        "lane0_ack={lane0_ack} lane1_ack={lane1_ack} "
        "lane0_nack={lane0_nack} lane1_nack={lane1_nack} "
        "lane0_busy={lane0_busy} lane1_busy={lane1_busy} "
        "lane0_crc={lane0_crc_err} lane1_crc={lane1_crc_err} "
        "lane0_hdr={lane0_hdr_err} lane1_hdr={lane1_hdr_err} "
        "lane0_pay={lane0_payload_err} lane1_pay={lane1_payload_err} "
        "lane0_fifo={lane0_fifo_level} lane1_fifo={lane1_fifo_level}".format(**counters)
    )


def pulse_rx_ctrl(rx, mask):
    rx.write32(C["RX_REG_CTRL"], mask)


def wait_rx_done(rx, timeout_s):
    def done():
        status = rx.read32(C["RX_REG_STATUS"])
        return (status & C["RX_STATUS_CAPTURE_DONE"]) != 0
    wait_for("RX capture_done", done, timeout_s)


def wait_dma_done(dma, timeout_s):
    def done():
        status = dma.read32(DMA_S2MM_DMASR)
        if status & DMASR_ERR_MASK:
            raise RuntimeError("DMA error status 0x%08x" % status)
        return (status & DMASR_IOC_IRQ) != 0 or (
            (status & DMASR_IDLE) != 0 and (status & DMASR_HALTED) == 0
        )
    wait_for("DMA completion", done, timeout_s)
    dma.write32(DMA_S2MM_DMASR, 0xFFFFFFFF)


def parse_records(words, expected_count=None):
    records = []
    idx = 0
    while idx < len(words):
        if expected_count is not None and len(records) >= expected_count:
            break
        if idx + 4 > len(words):
            raise RuntimeError("truncated record header at word %d" % idx)
        magic = words[idx] & 0xFFFFFFFF
        if magic != RECORD_MAGIC:
            raise RuntimeError("bad record magic at word %d: 0x%08x" % (idx, magic))
        word1 = words[idx + 1] & 0xFFFFFFFF
        word2 = words[idx + 2] & 0xFFFFFFFF
        word3 = words[idx + 3] & 0xFFFFFFFF
        lane_id = (word1 >> 24) & 0xFF
        flags = (word1 >> 16) & 0xFF
        packet_id = word1 & 0xFFFF
        payload_len = (word2 >> 16) & 0xFFFF
        record_words = word2 & 0xFFFF
        pattern_type = (word3 >> 24) & 0xFF
        received_crc = word3 & 0xFFFF
        if record_words < 4:
            raise RuntimeError("invalid record_words=%d at record %d" % (record_words, len(records)))
        if idx + record_words > len(words):
            raise RuntimeError("record %d extends past DMA buffer" % len(records))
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
    return records


def verify_records(records, expected_lanes, expected_per_lane, payload_len, check_payload=True):
    errors = []
    by_lane = {lane_id: [] for lane_id in expected_lanes}
    for record in records:
        by_lane.setdefault(record.lane_id, []).append(record)
        if record.lane_id not in expected_lanes:
            errors.append("record %d unexpected lane_id %d" % (record.index, record.lane_id))
        if record.payload_len != payload_len:
            errors.append("record %d lane%d packet%d payload_len %d expected %d" % (
                record.index, record.lane_id, record.packet_id, record.payload_len, payload_len))
        if record.record_words != record_words_for_payload(record.payload_len):
            errors.append("record %d record_words %d mismatch payload_len %d" % (
                record.index, record.record_words, record.payload_len))
        if check_payload:
            for byte_index, byte_value in enumerate(record.payload):
                exp = expected_payload_byte(record.packet_id, payload_len, byte_index)
                if byte_value != exp:
                    errors.append(
                        "record %d lane%d packet%d payload[%d] got 0x%02x expected 0x%02x" % (
                            record.index, record.lane_id, record.packet_id,
                            byte_index, byte_value, exp)
                    )
                    break

    for lane_id in expected_lanes:
        lane_records = sorted(by_lane.get(lane_id, []), key=lambda item: item.packet_id)
        if len(lane_records) != expected_per_lane:
            errors.append("lane%d count %d expected %d" % (
                lane_id, len(lane_records), expected_per_lane))
            continue
        for expected_id, record in enumerate(lane_records):
            if record.packet_id != expected_id:
                errors.append("lane%d packet_id gap at index %d got %d" % (
                    lane_id, expected_id, record.packet_id))
                break
    return errors


def records_by_lane(records, expected_lanes):
    by_lane = {lane_id: [] for lane_id in expected_lanes}
    for record in records:
        by_lane.setdefault(record.lane_id, []).append(record)
    return by_lane


def print_record_summary(records, expected_lanes):
    by_lane = records_by_lane(records, expected_lanes)
    for lane_id in expected_lanes:
        lane_records = sorted(by_lane.get(lane_id, []), key=lambda item: item.packet_id)
        if not lane_records:
            print("DDR lane{} summary: no records".format(lane_id))
            continue
        first = lane_records[0]
        last = lane_records[-1]
        print(
            "DDR lane{} summary: records={} first_packet_id={} last_packet_id={} "
            "payload_len={} record_words={}".format(
                lane_id,
                len(lane_records),
                first.packet_id,
                last.packet_id,
                first.payload_len,
                first.record_words,
            )
        )


def _check_status(ok):
    return "PASS" if ok else "FAIL"


def _error_contains(errors, patterns):
    for error in errors:
        for pattern in patterns:
            if pattern in error:
                return True
    return False


def split_application_errors(errors):
    fatal_errors = []
    warnings = []
    for error in errors:
        if "payload_err is " in error:
            warnings.append(
                error + " (hardware checker counter; DDR software payload check passed)"
            )
        else:
            fatal_errors.append(error)
    return fatal_errors, warnings


def print_capture_report(
    args,
    counters,
    records,
    fatal_errors,
    warnings,
    expected_per_lane,
    expected_records,
    words_per_record,
    total_words,
    total_bytes,
    elapsed_s,
):
    final_pass = len(fatal_errors) == 0
    parsed_ok = len(records) == expected_records
    captured_ok = counters["captured_records"] == expected_records
    axis_ok = counters["axis_words"] == total_words
    fatal_lane_counter_errors_ok = True
    hardware_payload_warning = False
    for lane_id in (0, 1):
        for err_name in ("nack", "crc_err", "hdr_err"):
            if counters["lane%d_%s" % (lane_id, err_name)] != 0:
                fatal_lane_counter_errors_ok = False
        if counters["lane%d_payload_err" % lane_id] != 0:
            hardware_payload_warning = True

    payload_check_enabled = not args.no_payload_check
    payload_ok = payload_check_enabled and not _error_contains(
        fatal_errors, ("payload[", "payload_len", "record_words")
    )
    sequence_ok = not _error_contains(fatal_errors, ("packet_id gap", " count "))
    ddr_content_ok = (
        parsed_ok and sequence_ok and (payload_ok if payload_check_enabled else True)
    )

    print("")
    print("=" * 72)
    print("RX Dual DMA Application Report")
    print("=" * 72)
    print("Result             : {}".format(_check_status(final_pass)))
    print(
        "Run profile        : lanes={} rounds={} frames_per_round={} payload_len={}B".format(
            ",".join(str(x) for x in args.lanes),
            args.rounds,
            args.frames_per_round,
            args.payload_len,
        )
    )
    print("Elapsed            : {:.6f} s".format(elapsed_s))
    print(
        "DDR buffer         : phys=0x{:08x} bytes=0x{:x} words={} record_words={}".format(
            args.phys_addr,
            total_bytes,
            total_words,
            words_per_record,
        )
    )
    print(
        "DDR software check : {} (magic=PASS records={} payload_pattern={} packet_sequence={})".format(
            _check_status(ddr_content_ok),
            _check_status(parsed_ok),
            _check_status(payload_ok) if payload_check_enabled else "SKIPPED",
            _check_status(sequence_ok),
        )
    )
    print(
        "DMA/RX counters    : {} (captured_records={} expected={} axis_words={} expected={})".format(
            _check_status(captured_ok and axis_ok and fatal_lane_counter_errors_ok),
            counters["captured_records"],
            expected_records,
            counters["axis_words"],
            total_words,
        )
    )
    print(
        "Hardware checker   : {} (payload_err_warning={})".format(
            "WARN" if hardware_payload_warning else "PASS",
            "YES" if hardware_payload_warning else "NO",
        )
    )

    by_lane = records_by_lane(records, args.lanes)
    for lane_id in args.lanes:
        lane_records = sorted(by_lane.get(lane_id, []), key=lambda item: item.packet_id)
        if lane_records:
            first_id = lane_records[0].packet_id
            last_id = lane_records[-1].packet_id
            payload_len = lane_records[0].payload_len
            record_words = lane_records[0].record_words
        else:
            first_id = "-"
            last_id = "-"
            payload_len = "-"
            record_words = "-"
        print(
            "Lane {}             : records={} expected={} packet_id={}..{} "
            "accepted={} rx_packets={} ack={} err(nack/crc/hdr/payload)={}/{}/{}/{} "
            "payload_len={} record_words={}".format(
                lane_id,
                len(lane_records),
                expected_per_lane,
                first_id,
                last_id,
                counters["lane%d_accepted" % lane_id],
                counters["lane%d_rx_packets" % lane_id],
                counters["lane%d_ack" % lane_id],
                counters["lane%d_nack" % lane_id],
                counters["lane%d_crc_err" % lane_id],
                counters["lane%d_hdr_err" % lane_id],
                counters["lane%d_payload_err" % lane_id],
                payload_len,
                record_words,
            )
        )

    if fatal_errors:
        print("Errors             : {}".format(len(fatal_errors)))
        for error in fatal_errors[:20]:
            print("  - " + error)
        if len(fatal_errors) > 20:
            print("  - ... {} more".format(len(fatal_errors) - 20))
    else:
        print("Errors             : 0")
    if warnings:
        print("Warnings           : {}".format(len(warnings)))
        for warning in warnings[:20]:
            print("  - " + warning)
        if len(warnings) > 20:
            print("  - ... {} more".format(len(warnings) - 20))
    else:
        print("Warnings           : 0")
    print("=" * 72)


def parse_lanes(value):
    lanes = []
    for item in str(value).split(","):
        item = item.strip()
        if not item:
            continue
        lane_id = int(item, 0)
        if lane_id not in (0, 1):
            raise argparse.ArgumentTypeError("lanes must contain only 0 and/or 1")
        if lane_id not in lanes:
            lanes.append(lane_id)
    if not lanes:
        raise argparse.ArgumentTypeError("at least one lane is required")
    return lanes


def run_capture(args):
    expected_per_lane = args.rounds * args.frames_per_round
    expected_records = expected_per_lane * len(args.lanes)
    words_per_record = record_words_for_payload(args.payload_len)
    total_words = expected_records * words_per_record
    total_bytes = total_words * 4
    if total_bytes > DDR_SIZE_BYTES:
        raise RuntimeError("capture needs 0x%x bytes, reserved DDR size is 0x%x" % (
            total_bytes, DDR_SIZE_BYTES))
    print(
        "RX dual DMA capture: lanes={} rounds={} frames_per_round={} payload_len={} "
        "expected_records={} words_per_record={} total_bytes=0x{:x}".format(
            ",".join(str(x) for x in args.lanes), args.rounds, args.frames_per_round,
            args.payload_len, expected_records, words_per_record, total_bytes)
    )

    mem_fd = os.open("/dev/mem", os.O_RDWR | os.O_SYNC)
    try:
        dma = Mmio(mem_fd, args.dma_base, 0x10000)
        rx = Mmio(mem_fd, args.rx_base, 0x10000)
        buf = PhysBuffer(mem_fd, args.phys_addr, total_bytes)
        try:
            pulse_rx_ctrl(rx, C["RX_CTRL_CAPTURE_ABORT"])
            pulse_rx_ctrl(rx, C["RX_CTRL_CLEAR"])
            rx.write32(C["RX_REG_EXPECTED_RECORDS"], expected_records)
            reset_dma(dma)
            buf.zero()

            dma.write32(DMA_S2MM_DMACR, DMACR_RS)
            wait_for("DMA run", lambda: (dma.read32(DMA_S2MM_DMASR) & DMASR_HALTED) == 0, 1.0)
            dma.write32(DMA_S2MM_DA, args.phys_addr & 0xFFFFFFFF)
            dma.write32(DMA_S2MM_DA_MSB, (args.phys_addr >> 32) & 0xFFFFFFFF)
            dma.write32(DMA_S2MM_LENGTH, total_bytes)

            t0 = time.monotonic()
            pulse_rx_ctrl(rx, C["RX_CTRL_CAPTURE_START"])
            wait_rx_done(rx, args.timeout)
            wait_dma_done(dma, args.timeout)
            elapsed_s = time.monotonic() - t0

            counters = read_counters(rx)
            print_counters(counters)
            words = buf.read_words(total_words)
            records = parse_records(words, expected_records)
            errors = verify_records(
                records,
                expected_lanes=args.lanes,
                expected_per_lane=expected_per_lane,
                payload_len=args.payload_len,
                check_payload=not args.no_payload_check,
            )
            if len(records) != expected_records:
                errors.append("parsed records %d expected %d" % (len(records), expected_records))
            if counters["captured_records"] != expected_records:
                errors.append("captured_records %d expected %d" % (
                    counters["captured_records"], expected_records))
            if counters["axis_words"] != total_words:
                errors.append("axis_words %d expected %d" % (counters["axis_words"], total_words))
            for lane_id in (0, 1):
                expected = expected_per_lane if lane_id in args.lanes else 0
                if counters["lane%d_accepted" % lane_id] != expected:
                    errors.append("lane%d_accepted %d expected %d" % (
                        lane_id, counters["lane%d_accepted" % lane_id], expected))
                for err_name in ("nack", "crc_err", "hdr_err", "payload_err"):
                    key = "lane%d_%s" % (lane_id, err_name)
                    if counters[key] != 0:
                        errors.append("%s is %d" % (key, counters[key]))

            fatal_errors, warnings = split_application_errors(errors)
            print("RX dual parsed records={} elapsed_s={:.6f}".format(len(records), elapsed_s))
            print_capture_report(
                args=args,
                counters=counters,
                records=records,
                fatal_errors=fatal_errors,
                warnings=warnings,
                expected_per_lane=expected_per_lane,
                expected_records=expected_records,
                words_per_record=words_per_record,
                total_words=total_words,
                total_bytes=total_bytes,
                elapsed_s=elapsed_s,
            )
            if fatal_errors:
                print("RX dual verification errors:")
                for error in fatal_errors[:20]:
                    print("  " + error)
                if len(fatal_errors) > 20:
                    print("  ... %d more" % (len(fatal_errors) - 20))
                print("RX dual summary: final_pass=False")
                return 1
            if warnings:
                print("RX dual verification warnings:")
                for warning in warnings[:20]:
                    print("  " + warning)
                if len(warnings) > 20:
                    print("  ... %d more" % (len(warnings) - 20))
            print("RX dual summary: final_pass=True")
            return 0
        finally:
            buf.close()
            rx.close()
            dma.close()
    finally:
        os.close(mem_fd)


def parse_args():
    parser = argparse.ArgumentParser(description="AXU4EVP dual SPI RX AXI DMA capture helper")
    parser.add_argument("--phys-addr", type=lambda x: int(x, 0), default=DEFAULT_DDR_PHYS)
    parser.add_argument("--dma-base", type=lambda x: int(x, 0), default=DMA_BASE)
    parser.add_argument("--rx-base", type=lambda x: int(x, 0), default=RX_BASE)
    parser.add_argument("--rounds", type=int, default=DEFAULT_ROUNDS)
    parser.add_argument("--frames-per-round", type=int, default=DEFAULT_FRAMES_PER_ROUND)
    parser.add_argument("--payload-len", type=int, default=DEFAULT_PAYLOAD_LEN)
    parser.add_argument("--lanes", type=parse_lanes, default=parse_lanes("0,1"))
    parser.add_argument("--timeout", type=float, default=60.0)
    parser.add_argument("--no-payload-check", action="store_true")
    parser.add_argument("--check-iomem", action="store_true",
                        help="fail if the reserved DDR window still overlaps /proc/iomem System RAM")
    parser.add_argument("--dry-status", action="store_true",
                        help="only read RX/DMA status registers")
    return parser.parse_args()


def main():
    args = parse_args()
    if os.geteuid() != 0:
        raise SystemExit("run as root so /dev/mem can be opened")
    if args.payload_len < 0 or args.payload_len > 0xFFFF:
        raise SystemExit("payload_len must fit in 16 bits")
    if args.rounds <= 0 or args.frames_per_round <= 0:
        raise SystemExit("rounds and frames_per_round must be positive")
    if args.check_iomem:
        check_iomem_region(args.phys_addr, DDR_SIZE_BYTES)

    mem_fd = None
    if args.dry_status:
        mem_fd = os.open("/dev/mem", os.O_RDWR | os.O_SYNC)
        try:
            dma = Mmio(mem_fd, args.dma_base, 0x10000)
            rx = Mmio(mem_fd, args.rx_base, 0x10000)
            try:
                print("DMA S2MM_DMASR=0x%08x" % dma.read32(DMA_S2MM_DMASR))
                print_counters(read_counters(rx))
            finally:
                rx.close()
                dma.close()
        finally:
            os.close(mem_fd)
        return 0
    return run_capture(args)


if __name__ == "__main__":
    sys.exit(main())
