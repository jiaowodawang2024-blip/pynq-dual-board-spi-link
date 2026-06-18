#!/usr/bin/env python3
"""Timing/stress test helpers for the PYNQ SPI TX notebook."""

import time


DEFAULT_CONFIG = {
    "core_clk_hz": 100_000_000,
    "limit_ms": 13.0,
    "payload_len": 15,
    "packet_num": 360,
    "rx_auto_run_packet_num": 360,
    "stress_runs": 720,
    "pattern_type": 0x00,
    "retry_enable": True,
    "max_retry": 3,
    "spi_clock_div": 1,
    "timeout_cfg": 100000,
    "wait_timeout_s": 5.0,
    "poll_interval_s": 0.0001,
    "tx_reset_sleep_s": 0.001,
}


def make_config(**overrides):
    cfg = dict(DEFAULT_CONFIG)
    cfg.update(overrides)
    cfg["total_frame_bytes"] = 7 + int(cfg["payload_len"]) + 2
    cfg["limit_cycles"] = int(float(cfg["core_clk_hz"]) * float(cfg["limit_ms"]) / 1000.0)
    return cfg


def print_config(cfg):
    print(
        "frame_bytes={} payload_len={} packet_num={} stress_runs={}".format(
            cfg["total_frame_bytes"], cfg["payload_len"], cfg["packet_num"], cfg["stress_runs"]
        )
    )
    print("rx_auto_run_packet_num={}".format(cfg["rx_auto_run_packet_num"]))
    print(
        "limit_cycles={} limit_ms={:.3f} core_clk_hz={}".format(
            cfg["limit_cycles"], cfg["limit_ms"], cfg["core_clk_hz"]
        )
    )
    print(
        "retry_enable={} max_retry={} spi_clock_div={} timeout_cfg={}".format(
            cfg["retry_enable"], cfg["max_retry"], cfg["spi_clock_div"], cfg["timeout_cfg"]
        )
    )


def cycles_to_ms(cycles, cfg):
    return (float(cycles) / float(cfg["core_clk_hz"])) * 1000.0


def reset_tx(ctrl, cfg, verbose=False):
    ctrl.sw_reset()
    time.sleep(float(cfg["tx_reset_sleep_s"]))
    ctrl.clear_stats()
    if verbose:
        print("TX reset OK: sw_reset + clear_stats")


def reset_link(ctrl, cfg, verbose=True):
    reset_tx(ctrl, cfg, verbose=verbose)
    return {"target": "tx", "ok": True}


def summarize_run(run_id, status, counters, metrics, cfg):
    last_cycles = int(counters.get("last_test_cycles", 0))
    max_cycles = int(counters.get("max_test_cycles", 0))
    over_limit = int(counters.get("over_time_limit_cnt", 0))
    timing_available = last_cycles > 0
    pass_13ms = timing_available and (last_cycles <= cfg["limit_cycles"]) and (over_limit == 0)
    functional_pass = (
        bool(status.get("test_done", False))
        and not bool(status.get("busy", False))
        and int(counters.get("tx_packet_cnt", 0)) == int(cfg["packet_num"])
        and int(counters.get("max_retry_fail_cnt", 0)) == 0
    )
    return {
        "run_id": run_id,
        "pass": bool(pass_13ms and functional_pass),
        "pass_13ms": bool(pass_13ms),
        "timing_available": bool(timing_available),
        "functional_pass": bool(functional_pass),
        "last_test_cycles": last_cycles,
        "last_test_ms": cycles_to_ms(last_cycles, cfg),
        "max_test_cycles": max_cycles,
        "max_test_ms": cycles_to_ms(max_cycles, cfg),
        "over_time_limit_cnt": over_limit,
        "tx_packet_cnt": int(counters.get("tx_packet_cnt", 0)),
        "tx_attempt_cnt": int(counters.get("tx_attempt_cnt", 0)),
        "ack_cnt": int(counters.get("ack_cnt", 0)),
        "nack_cnt": int(counters.get("nack_cnt", 0)),
        "timeout_cnt": int(counters.get("timeout_cnt", 0)),
        "retry_cnt": int(counters.get("retry_cnt", 0)),
        "max_retry_fail_cnt": int(counters.get("max_retry_fail_cnt", 0)),
        "last_rx_status": int(counters.get("last_rx_status", 0)),
        "raw_attempt_error_rate": float(metrics.get("raw_attempt_error_rate", 0.0)),
        "final_packet_fail_rate": float(metrics.get("final_packet_fail_rate", 0.0)),
        "estimated_ber": float(metrics.get("estimated_ber", 0.0)),
    }


def print_run_row(row):
    print(
        "run={run_id:03d} pass={pass} functional={functional_pass} "
        "timing_available={timing_available} pass_13ms={pass_13ms} "
        "cycles={last_test_cycles} ms={last_test_ms:.6f} "
        "ack={ack_cnt} nack={nack_cnt} timeout={timeout_cnt} retry={retry_cnt} "
        "max_fail={max_retry_fail_cnt} last_rx=0x{last_rx_status:08X} "
        "ber={estimated_ber:.6e}".format(**row)
    )


def run_test_once(
    ctrl,
    cfg,
    run_id=0,
    packet_num=None,
    retry_enable=None,
    max_retry=None,
    post_reset=True,
    verbose=True,
):
    local_cfg = dict(cfg)
    if packet_num is not None:
        local_cfg["packet_num"] = packet_num
    if retry_enable is not None:
        local_cfg["retry_enable"] = retry_enable
    if max_retry is not None:
        local_cfg["max_retry"] = max_retry
    if (
        int(local_cfg.get("rx_auto_run_packet_num", 0)) > 0
        and int(local_cfg["packet_num"]) != int(local_cfg["rx_auto_run_packet_num"])
    ):
        raise ValueError(
            "RX auto-run reset is fixed at {} successful packets; "
            "packet_num={} would leave RX sequence state misaligned. "
            "Use packet_num={} or rebuild the RX bitstream with a matching RUN_PACKET_NUM.".format(
                local_cfg["rx_auto_run_packet_num"],
                local_cfg["packet_num"],
                local_cfg["rx_auto_run_packet_num"],
            )
        )

    reset_link(ctrl, local_cfg, verbose=verbose)
    ctrl.configure_test(
        payload_len=local_cfg["payload_len"],
        packet_num=local_cfg["packet_num"],
        pattern_type=local_cfg["pattern_type"],
        retry_enable=local_cfg["retry_enable"],
        max_retry=local_cfg["max_retry"],
        spi_clock_div=local_cfg["spi_clock_div"],
        timeout_cfg=local_cfg["timeout_cfg"],
    )
    ctrl.start_test()
    try:
        status = ctrl.wait_done(
            timeout_s=local_cfg["wait_timeout_s"],
            poll_interval_s=local_cfg["poll_interval_s"],
        )
    except TimeoutError:
        status = ctrl.decode_status()

    counters = ctrl.counters()
    metrics = ctrl.compute_link_metrics(
        counters,
        local_cfg["payload_len"],
        local_cfg["retry_enable"],
    )
    row = summarize_run(run_id, status, counters, metrics, local_cfg)
    if verbose:
        print_run_row(row)

    if post_reset:
        reset_link(ctrl, local_cfg, verbose=False)
    return row, status, counters, metrics


def aggregate_results(rows, cfg):
    total_packets = sum(r["tx_packet_cnt"] for r in rows)
    total_attempts = sum(r["tx_attempt_cnt"] for r in rows)
    total_nack = sum(r["nack_cnt"] for r in rows)
    total_timeout = sum(r["timeout_cnt"] for r in rows)
    total_retry = sum(r["retry_cnt"] for r in rows)
    total_final_fail = sum(r["max_retry_fail_cnt"] for r in rows)
    packet_bits = int(cfg["total_frame_bytes"]) * 8
    raw_attempt_errors = total_nack + total_timeout
    elapsed = [r["last_test_ms"] for r in rows if r["last_test_cycles"] > 0]
    return {
        "runs": len(rows),
        "pass_count": sum(1 for r in rows if r["pass"]),
        "fail_count": sum(1 for r in rows if not r["pass"]),
        "over_13ms_count": sum(1 for r in rows if r["timing_available"] and not r["pass_13ms"]),
        "timing_unavailable_count": sum(1 for r in rows if not r["timing_available"]),
        "functional_fail_count": sum(1 for r in rows if not r["functional_pass"]),
        "min_elapsed_ms": min(elapsed) if elapsed else None,
        "max_elapsed_ms": max(elapsed) if elapsed else None,
        "avg_elapsed_ms": (sum(elapsed) / len(elapsed)) if elapsed else None,
        "total_packets": total_packets,
        "total_attempts": total_attempts,
        "total_ack": sum(r["ack_cnt"] for r in rows),
        "total_nack": total_nack,
        "total_timeout": total_timeout,
        "total_retry": total_retry,
        "total_final_fail": total_final_fail,
        "packet_bits": packet_bits,
        "aggregate_raw_attempt_error_rate": raw_attempt_errors / float(max(total_attempts, 1)),
        "aggregate_final_packet_fail_rate": total_final_fail / float(max(total_packets, 1)),
        "aggregate_estimated_ber": (total_final_fail / float(max(total_packets, 1))) / float(max(packet_bits, 1)),
    }


def print_summary(summary):
    print("== summary ==")
    for key in [
        "runs",
        "pass_count",
        "fail_count",
        "over_13ms_count",
        "timing_unavailable_count",
        "functional_fail_count",
        "min_elapsed_ms",
        "max_elapsed_ms",
        "avg_elapsed_ms",
        "total_packets",
        "total_attempts",
        "total_ack",
        "total_nack",
        "total_timeout",
        "total_retry",
        "total_final_fail",
        "packet_bits",
        "aggregate_raw_attempt_error_rate",
        "aggregate_final_packet_fail_rate",
        "aggregate_estimated_ber",
    ]:
        print("{}={}".format(key, summary[key]))


def run_720x_360(
    ctrl,
    cfg,
    progress_interval=10,
):
    rows = []
    t0 = time.monotonic()
    for run_id in range(int(cfg["stress_runs"])):
        row, _, _, _ = run_test_once(
            ctrl,
            cfg,
            run_id=run_id,
            post_reset=True,
            verbose=False,
        )
        rows.append(row)
        if (run_id % int(progress_interval)) == 0 or (not row["pass"]):
            print_run_row(row)
    summary = aggregate_results(rows, cfg)
    print_summary(summary)
    print("python_wall_time_s={:.6f}".format(time.monotonic() - t0))
    return rows, summary
