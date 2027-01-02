#!/usr/bin/env python3
"""Download official SKY130 HD functional Verilog cell & UDP models for mapped cells."""

import argparse
import concurrent.futures
import json
import os
import re
import sys
import urllib.request

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEFAULT_STATS_PATH = os.path.join(REPO_ROOT, "asic", "output", "sky130_stats.json")
VERILOG_DIR = os.path.join(REPO_ROOT, "asic", "pdk", "verilog")
BASE_URL = "https://raw.githubusercontent.com/google/skywater-pdk-libs-sky130_fd_sc_hd/main"


def download_if_missing(url, dst):
    if os.path.isfile(dst):
        return dst, "cached"
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    data = urllib.request.urlopen(url, timeout=15).read()
    with open(dst, "wb") as fh:
        fh.write(data)
    return dst, "downloaded"


def main(argv=None):
    parser = argparse.ArgumentParser(description="Fetch official SKY130 HD functional Verilog models.")
    parser.add_argument("--stats", default=DEFAULT_STATS_PATH, help="Path to Yosys stat -json file")
    parser.add_argument("--verilog", default=None, help="Optional gate-level Verilog netlist to scan for sky130_fd_sc_hd__* cells")
    args = parser.parse_args(argv)
    stats_path = args.stats if os.path.isabs(args.stats) else os.path.join(REPO_ROOT, args.stats)

    cell_set = set()
    if os.path.isfile(stats_path):
        stats = json.load(open(stats_path, "r", encoding="utf-8"))
        top = stats["modules"].get("\\processor_top") or stats["modules"].get("processor_top")
        cell_set.update(top["num_cells_by_type"].keys())
        for extra_json in (
            os.path.join(REPO_ROOT, "asic", "output", "exp_buffered", "stats.json"),
            os.path.join(REPO_ROOT, "asic", "output", "exp_ff_buffered", "stats.json"),
        ):
            if os.path.isfile(extra_json):
                exp_stats = json.load(open(extra_json, "r", encoding="utf-8"))
                cell_set.update(exp_stats["modules"]["\\processor_top"]["num_cells_by_type"].keys())
    elif not args.verilog:
        print(f"[ERROR] Missing {stats_path}. Run asic/run_sky130_synth.py or pass --stats <json> / --verilog <v>.", file=sys.stderr)
        return 1

    if args.verilog:
        v_path = args.verilog if os.path.isabs(args.verilog) else os.path.join(REPO_ROOT, args.verilog)
        if not os.path.isfile(v_path):
            print(f"[ERROR] Missing Verilog netlist: {v_path}", file=sys.stderr)
            return 1
        v_txt = open(v_path, "r", encoding="utf-8", errors="replace").read()
        cell_set.update(re.findall(r"\b(sky130_fd_sc_hd__[A-Za-z0-9_]+)\b", v_txt))
    cells = sorted(cell_set)
    base_cells = sorted({c.replace("sky130_fd_sc_hd__", "").rsplit("_", 1)[0] for c in cells})
    print(f"Mapped cell types: {len(cells)} ({len(base_cells)} base cells)")

    tasks = []
    for bc in base_cells:
        for suffix in (f"sky130_fd_sc_hd__{bc}.v", f"sky130_fd_sc_hd__{bc}.functional.v", f"sky130_fd_sc_hd__{bc}.behavioral.v"):
            url = f"{BASE_URL}/cells/{bc}/{suffix}"
            dst = os.path.join(VERILOG_DIR, "cells", bc, suffix)
            tasks.append((url, dst))

    with concurrent.futures.ThreadPoolExecutor(max_workers=8) as ex:
        futs = [ex.submit(download_if_missing, u, d) for u, d in tasks]
        for f in concurrent.futures.as_completed(futs):
            try:
                f.result()
            except Exception as e:
                print(f"[WARN] {e}")

    # Discover all `include`d UDPs / files referenced by downloaded .v files
    includes = set()
    inc_re = re.compile(r'`include\s+"([^"]+)"')
    for root, _, files in os.walk(os.path.join(VERILOG_DIR, "cells")):
        for fn in files:
            if fn.endswith(".v"):
                txt = open(os.path.join(root, fn), "r", encoding="utf-8", errors="ignore").read()
                for m in inc_re.findall(txt):
                    if m.startswith("../../models/"):
                        includes.add(m.replace("../../", ""))

    udp_tasks = []
    for rel in sorted(includes):
        url = f"{BASE_URL}/{rel}"
        dst = os.path.join(VERILOG_DIR, rel.replace("/", os.sep))
        udp_tasks.append((url, dst))

    with concurrent.futures.ThreadPoolExecutor(max_workers=8) as ex:
        futs = [ex.submit(download_if_missing, u, d) for u, d in udp_tasks]
        for f in concurrent.futures.as_completed(futs):
            try:
                f.result()
            except Exception as e:
                print(f"[WARN] UDP {e}")

    # Consolidate into asic/pdk/sky130_fd_sc_hd_functional.v for clean iverilog compilation
    out_bundle = os.path.join(REPO_ROOT, "asic", "pdk", "sky130_fd_sc_hd_functional.v")
    mod_ports_re = re.compile(r'module\s+(sky130_fd_sc_hd__\w+)\s*\(([^;]+?)\)\s*;', re.S)
    base_ports = {}

    with open(out_bundle, "w", encoding="utf-8") as out:
        out.write("// Consolidated SKY130 HD functional Verilog models\n")
        out.write("// Source: google/skywater-pdk-libs-sky130_fd_sc_hd (main)\n\n")
        for rel in sorted(includes):
            p = os.path.join(VERILOG_DIR, rel.replace("/", os.sep))
            if os.path.isfile(p):
                out.write(open(p, "r", encoding="utf-8").read() + "\n")
                out.write("`default_nettype wire\n\n")
        for bc in base_cells:
            fn = os.path.join(VERILOG_DIR, "cells", bc, f"sky130_fd_sc_hd__{bc}.functional.v")
            if not os.path.isfile(fn):
                fn = os.path.join(VERILOG_DIR, "cells", bc, f"sky130_fd_sc_hd__{bc}.behavioral.v")
            if os.path.isfile(fn):
                txt = open(fn, "r", encoding="utf-8").read()
                txt = inc_re.sub("// (included above)", txt)
                out.write(txt + "\n")
                out.write("`default_nettype wire\n\n")
                m = mod_ports_re.search(txt)
                if m:
                    ports = [p.strip() for p in m.group(2).split(",") if p.strip()]
                    base_ports[m.group(1)] = ports

        # Emit drive-strength wrappers (e.g. sky130_fd_sc_hd__a2111oi_0 -> sky130_fd_sc_hd__a2111oi)
        for full_name in cells:
            bc = full_name.replace("sky130_fd_sc_hd__", "").rsplit("_", 1)[0]
            base_mod = f"sky130_fd_sc_hd__{bc}"
            ports = base_ports.get(base_mod, [])
            if ports:
                plist = ", ".join(ports)
                out.write(f"module {full_name} ({plist});\n")
                for p in ports:
                    if p in ("Y", "X", "Q", "Q_N", "LO", "HI", "COUT", "SUM"):
                        out.write(f"    output {p};\n")
                    else:
                        out.write(f"    input {p};\n")
                conns = ", ".join(f".{p}({p})" for p in ports)
                out.write(f"    {base_mod} base ({conns});\n")
                out.write("endmodule\n\n")

    print(f"Consolidated models written to: {out_bundle} ({os.path.getsize(out_bundle)} bytes)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
