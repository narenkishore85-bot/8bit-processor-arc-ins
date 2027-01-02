#!/usr/bin/env python3
"""
MNX-8 SKY130 HD — Phase 6.30.1 KLayout GDSII Stream-Out for Repaired Layout.
Run inside KLayout batch mode:
  klayout -zz -r asic/gdsii_pv_repair_sky130.py
"""

import json
import os
import sys
import pya

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
IN_DEF = os.path.join(REPO_ROOT, "asic", "output", "pv_repair", "mnx8_pv_repair.def")
TECH_FILE = os.path.join(REPO_ROOT, "asic", "pdk", "sky130hd.lyt")
TLEF_FILE = os.path.join(REPO_ROOT, "asic", "pdk", "sky130_fd_sc_hd.tlef")
LEF_FILE = os.path.join(REPO_ROOT, "asic", "pdk", "sky130_fd_sc_hd_merged.lef")
STDCELL_GDS = os.path.join(REPO_ROOT, "asic", "pdk", "sky130_fd_sc_hd.gds")

OUT_GDS = os.path.join(REPO_ROOT, "asic", "output", "pv_repair", "mnx8_pv_repair.gds")
RPT_JSON = os.path.join(REPO_ROOT, "asic", "reports", "pv_repair", "pv_gdsii_validation.json")
TOP_CELL = "processor_top"


def main():
    os.makedirs(os.path.dirname(OUT_GDS), exist_ok=True)
    os.makedirs(os.path.dirname(RPT_JSON), exist_ok=True)

    tech = pya.Technology()
    tech.load(TECH_FILE)
    load_opts = tech.load_layout_options
    load_opts.lefdef_config.read_lef_with_def = True
    load_opts.lefdef_config.lef_files = [TLEF_FILE, LEF_FILE]

    main_layout = pya.Layout()
    main_layout.read(IN_DEF, load_opts)

    top_cell = main_layout.cell(TOP_CELL)
    if top_cell is None:
        print(f"[ERROR] Top cell '{TOP_CELL}' not found.", file=sys.stderr)
        sys.exit(1)
    top_idx = top_cell.cell_index()

    for c in main_layout.each_cell():
        if c.cell_index() != top_idx and not c.name.startswith("VIA_"):
            c.clear()

    main_layout.read(STDCELL_GDS)

    out_layout = pya.Layout()
    out_layout.dbu = main_layout.dbu
    out_top = out_layout.create_cell(TOP_CELL)
    out_top.copy_tree(main_layout.cell(TOP_CELL))

    missing = [c.name for c in out_layout.each_cell() if c.is_empty()]
    orphans = [c.name for c in out_layout.each_cell() if c.name != TOP_CELL and c.parent_cells() == 0]
    if missing or orphans:
        print(f"[ERROR] Missing={missing}, Orphans={orphans}", file=sys.stderr)
        sys.exit(1)

    out_layout.write(OUT_GDS)

    v_layout = pya.Layout()
    v_layout.read(OUT_GDS)
    v_top = v_layout.cell(TOP_CELL)
    bbox = v_top.bbox()
    dbu = v_layout.dbu
    inst_cnt = sum(1 for i in v_top.each_inst() if not i.cell.name.startswith("VIA_"))

    res = {
        "gds_file": "asic/output/pv_repair/mnx8_pv_repair.gds",
        "gds_size_bytes": os.path.getsize(OUT_GDS),
        "top_cell": TOP_CELL,
        "non_via_instances": inst_cnt,
        "width_um": round(bbox.width() * dbu, 4),
        "height_um": round(bbox.height() * dbu, 4),
        "missing_cells": missing,
        "orphan_cells": orphans,
    }
    with open(RPT_JSON, "w", encoding="utf-8") as fh:
        json.dump(res, fh, indent=2)
    print(f"[INFO] Wrote {OUT_GDS} ({res['gds_size_bytes']} bytes, insts={inst_cnt})")


if __name__ == "__main__":
    main()
