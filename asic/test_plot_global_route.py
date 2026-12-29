#!/usr/bin/env python3
"""Unit tests for OpenROAD global-routing log parser in asic/plot_global_route.py."""

import os
import sys

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
if SCRIPT_DIR not in sys.path:
    sys.path.insert(0, SCRIPT_DIR)

from plot_global_route import parse_gr_log_text


def validate_stats(stats):
    if not stats["layers"]:
        return False, "missing layers"
    if stats["unrecognized_rows"]:
        return False, f"unrecognized rows: {stats['unrecognized_rows']}"
    if not stats["aggregate_consistent"]:
        return False, "aggregate mismatch"
    if stats["total_capacity"] is None or stats["total_capacity"] <= 0:
        return False, "invalid total_capacity"
    if stats["total_overflow"] is None:
        return False, "missing total_overflow"
    return True, "ok"


def test_valid_multilayer_zero_overflow():
    log = """
[INFO GRT-0096] Final congestion report:
Layer         Resource        Demand        Usage (%)    Max H / Max V / Total Overflow
---------------------------------------------------------------------------------------
li1                  0             0            0.00%             0 /  0 /  0
met1             24500         10200           41.63%             0 /  0 /  0
met2             24500         12340           50.37%             0 /  0 /  0
met3             24500          6400           26.12%             0 /  0 /  0
met4             15429          3000           19.44%             0 /  0 /  0
met5             10000          1000           10.00%             0 /  0 /  0
---------------------------------------------------------------------------------------
Total            98929         32940           33.30%             0 /  0 /  0
[INFO GRT-0018] Total wirelength: 334153 um
"""
    st = parse_gr_log_text(log)
    ok, msg = validate_stats(st)
    assert ok, msg
    assert len(st["layers"]) == 6
    assert st["total_capacity"] == 98929
    assert st["total_demand"] == 32940
    assert st["total_overflow"] == 0
    assert st["total_wirelength_um"] == 334153.0
    assert st["horiz_capacity"] is None and st["vert_capacity"] is None


def test_nonzero_overflow():
    log = """
Layer     Resource    Demand    Usage (%)    H overflow    V overflow    Total Overflow
---------------------------------------------------------------------------------------
met1          5120      4877       95.25%             4             1                 5
met2          5120      5390      105.27%             0             6                 6
---------------------------------------------------------------------------------------
Total        10240     10267      100.26%             4             7                11
Total wirelength: 12000 um
"""
    st = parse_gr_log_text(log)
    ok, msg = validate_stats(st)
    assert ok, msg
    assert st["total_overflow"] == 11
    assert st["layers"][1]["overflow"] == 6


def test_missing_layer_table():
    log = """
[INFO GRT-0018] Total wirelength: 334153 um
Total 98929 32940 33.30% 0
"""
    st = parse_gr_log_text(log)
    ok, _ = validate_stats(st)
    assert not ok, "Expected failure when layer table is missing"


def test_malformed_or_inconsistent_table():
    log_bad_row = """
Layer     Resource    Demand    Usage (%)    Max H / Max V / Total Overflow
met1          5000      2000       40.00%             0 /  0 /  0
corrupted_row_here
Total         5000      2000       40.00%             0 /  0 /  0
"""
    st1 = parse_gr_log_text(log_bad_row)
    ok1, _ = validate_stats(st1)
    assert not ok1, "Expected failure on unrecognized row"

    log_mismatch = """
Layer     Resource    Demand    Usage (%)    Max H / Max V / Total Overflow
met1          5000      2000       40.00%             0 /  0 /  0
Total         9999      2000       20.00%             0 /  0 /  0
"""
    st2 = parse_gr_log_text(log_mismatch)
    ok2, _ = validate_stats(st2)
    assert not ok2, "Expected failure on aggregate mismatch"


def main():
    test_valid_multilayer_zero_overflow()
    test_nonzero_overflow()
    test_missing_layer_table()
    test_malformed_or_inconsistent_table()
    print("test_plot_global_route: 4/4 test suites passed (PASS)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
