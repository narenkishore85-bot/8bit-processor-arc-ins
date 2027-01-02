#!/usr/bin/env python3
"""
MNX-8 SKY130 HD — Phase 6.29 KLayout GDSII Stream-Out & Layout Validation.
Run inside KLayout batch mode:
  klayout -zz -r asic/gdsii_streamout_sky130.py
"""

import json
import os
import re
import sys
import pya

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
IN_DEF = os.path.join(REPO_ROOT, "asic", "output", "signoff", "mnx8_signoff.def")
IN_V = os.path.join(REPO_ROOT, "asic", "output", "signoff", "mnx8_signoff.v")
SIGNOFF_METRICS = os.path.join(REPO_ROOT, "asic", "reports", "signoff", "signoff_metrics.json")
TECH_FILE = os.path.join(REPO_ROOT, "asic", "pdk", "sky130hd.lyt")
TLEF_FILE = os.path.join(REPO_ROOT, "asic", "pdk", "sky130_fd_sc_hd.tlef")
LEF_FILE = os.path.join(REPO_ROOT, "asic", "pdk", "sky130_fd_sc_hd_merged.lef")
STDCELL_GDS = os.path.join(REPO_ROOT, "asic", "pdk", "sky130_fd_sc_hd.gds")

OUT_DIR = os.path.join(REPO_ROOT, "asic", "output", "gdsii")
RPT_DIR = os.path.join(REPO_ROOT, "asic", "reports", "gdsii")
OUT_GDS = os.path.join(OUT_DIR, "mnx8_processor_top.gds")
OUT_DEF = os.path.join(OUT_DIR, "mnx8_processor_top.def")
OUT_V = os.path.join(OUT_DIR, "mnx8_processor_top.v")
TOP_CELL = "processor_top"

ROUTING_LAYERS = {
    "li1": (67, 20),
    "mcon": (67, 44),
    "met1": (68, 20),
    "via": (68, 44),
    "met2": (69, 20),
    "via2": (69, 44),
    "met3": (70, 20),
    "via3": (70, 44),
    "met4": (71, 20),
    "via4": (71, 44),
    "met5": (72, 20),
}


def parse_def_diearea_um(def_path):
    txt = open(def_path, "r", encoding="utf-8", errors="replace").read()
    m_units = re.search(r"UNITS\s+DISTANCE\s+MICRONS\s+(\d+)\s*;", txt)
    dbu = float(m_units.group(1)) if m_units else 1000.0
    m_die = re.search(
        r"DIEAREA\s*\(\s*(-?\d+)\s+(-?\d+)\s*\)\s*\(\s*(-?\d+)\s+(-?\d+)\s*\)\s*;",
        txt,
    )
    if not m_die:
        return None
    x0, y0, x1, y1 = (int(m_die.group(i)) / dbu for i in range(1, 5))
    return {"xmin_um": x0, "ymin_um": y0, "xmax_um": x1, "ymax_um": y1, "width_um": x1 - x0, "height_um": y1 - y0}


def main():
    os.makedirs(OUT_DIR, exist_ok=True)
    os.makedirs(RPT_DIR, exist_ok=True)

    for label, p in (
        ("Phase 6.28 DEF", IN_DEF),
        ("Phase 6.28 Verilog", IN_V),
        ("KLayout Tech LYT", TECH_FILE),
        ("Tech LEF", TLEF_FILE),
        ("StdCell LEF", LEF_FILE),
        ("StdCell GDS", STDCELL_GDS),
    ):
        if not os.path.isfile(p) or os.path.getsize(p) == 0:
            print(f"[ERROR] Missing or empty {label}: {p}", file=sys.stderr)
            sys.exit(1)

    # Copy matching final DEF and gate-level netlist into asic/output/gdsii/
    with open(IN_DEF, "rb") as src, open(OUT_DEF, "wb") as dst:
        dst.write(src.read())
    with open(IN_V, "rb") as src, open(OUT_V, "wb") as dst:
        dst.write(src.read())

    tech = pya.Technology()
    tech.load(TECH_FILE)
    load_opts = tech.load_layout_options
    load_opts.lefdef_config.read_lef_with_def = True
    load_opts.lefdef_config.lef_files = [TLEF_FILE, LEF_FILE]

    main_layout = pya.Layout()
    print(f"[INFO] Reading Phase 6.28 DEF: {IN_DEF}")
    main_layout.read(IN_DEF, load_opts)

    top_cell = main_layout.cell(TOP_CELL)
    if top_cell is None:
        print(f"[ERROR] Top cell '{TOP_CELL}' not found after reading DEF.", file=sys.stderr)
        sys.exit(1)
    top_idx = top_cell.cell_index()

    print("[INFO] Clearing LEF abstract cells (preserving VIA_* cells)...")
    for c in main_layout.each_cell():
        if c.cell_index() != top_idx and not c.name.startswith("VIA_"):
            c.clear()

    print(f"[INFO] Merging SKY130 HD standard-cell GDS: {STDCELL_GDS}")
    main_layout.read(STDCELL_GDS)

    print(f"[INFO] Extracting '{TOP_CELL}' hierarchy...")
    out_layout = pya.Layout()
    out_layout.dbu = main_layout.dbu
    out_top = out_layout.create_cell(TOP_CELL)
    out_top.copy_tree(main_layout.cell(TOP_CELL))

    missing_cells = []
    orphan_cells = []
    for c in out_layout.each_cell():
        if c.is_empty():
            missing_cells.append(c.name)
        if c.name != TOP_CELL and c.parent_cells() == 0:
            orphan_cells.append(c.name)

    if missing_cells:
        print(f"[ERROR] Missing/empty GDS cells: {missing_cells}", file=sys.stderr)
        sys.exit(1)
    if orphan_cells:
        print(f"[ERROR] Orphan GDS cells: {orphan_cells}", file=sys.stderr)
        sys.exit(1)

    print(f"[INFO] Writing final GDSII: {OUT_GDS}")
    out_layout.write(OUT_GDS)

    # Re-open GDSII in a clean Layout to independently validate
    verify_layout = pya.Layout()
    verify_layout.read(OUT_GDS)
    reopened_top_cells = [c.name for c in verify_layout.top_cells()]
    v_top = verify_layout.cell(TOP_CELL)
    if v_top is None or TOP_CELL not in reopened_top_cells:
        print(f"[ERROR] Reopened GDSII missing top cell '{TOP_CELL}' (found: {reopened_top_cells})", file=sys.stderr)
        sys.exit(1)

    dbu_um = verify_layout.dbu
    bbox = v_top.bbox()
    gds_bbox_um = {
        "xmin_um": round(bbox.left * dbu_um, 4),
        "ymin_um": round(bbox.bottom * dbu_um, 4),
        "xmax_um": round(bbox.right * dbu_um, 4),
        "ymax_um": round(bbox.top * dbu_um, 4),
        "width_um": round(bbox.width() * dbu_um, 4),
        "height_um": round(bbox.height() * dbu_um, 4),
    }

    std_insts = 0
    via_insts = 0
    unique_std_cells = set()
    for inst in v_top.each_inst():
        cname = inst.cell.name
        if cname.startswith("VIA_"):
            via_insts += 1
        else:
            std_insts += 1
            unique_std_cells.add(cname)

    routing_shapes = {}
    for lname, (layer, datatype) in ROUTING_LAYERS.items():
        lidx = verify_layout.find_layer(layer, datatype)
        if lidx is not None and lidx >= 0:
            routing_shapes[lname] = int(v_top.shapes(lidx).size())
        else:
            routing_shapes[lname] = 0

    def_die = parse_def_diearea_um(IN_DEF)
    signoff_insts = None
    if os.path.isfile(SIGNOFF_METRICS):
        signoff_insts = json.load(open(SIGNOFF_METRICS, "r", encoding="utf-8")).get("total_instances")

    dims_match = (
        def_die is not None
        and abs(gds_bbox_um["width_um"] - def_die["width_um"]) <= 1.0
        and abs(gds_bbox_um["height_um"] - def_die["height_um"]) <= 1.0
    )
    insts_match = (signoff_insts is None) or (std_insts == signoff_insts)
    routing_present = (
        routing_shapes.get("met1", 0) > 0
        and routing_shapes.get("met2", 0) > 0
        and routing_shapes.get("met3", 0) > 0
    )
    gds_size_bytes = os.path.getsize(OUT_GDS)

    report = {
        "gds_file": "asic/output/gdsii/mnx8_processor_top.gds",
        "gds_size_bytes": gds_size_bytes,
        "def_file": "asic/output/gdsii/mnx8_processor_top.def",
        "verilog_file": "asic/output/gdsii/mnx8_processor_top.v",
        "top_cell": TOP_CELL,
        "reopened_top_cells": reopened_top_cells,
        "total_cells_in_gds": verify_layout.cells(),
        "unique_std_cell_masters": len(unique_std_cells),
        "std_cell_instances": std_insts,
        "expected_signoff_instances": signoff_insts,
        "via_instances": via_insts,
        "missing_cell_references": missing_cells,
        "orphan_cells": orphan_cells,
        "gds_bbox_um": gds_bbox_um,
        "def_diearea_um": def_die,
        "dimensions_match_def": dims_match,
        "instances_match_signoff": insts_match,
        "routing_top_level_shapes": routing_shapes,
        "routing_geometry_present": routing_present,
        "validation_pass": bool(
            gds_size_bytes > 0
            and not missing_cells
            and not orphan_cells
            and dims_match
            and insts_match
            and routing_present
        ),
    }

    with open(os.path.join(RPT_DIR, "gdsii_validation.json"), "w", encoding="utf-8") as fh:
        json.dump(report, fh, indent=2)

    md = f"""# MNX-8 SKY130 HD — GDSII Layout Generation Report (Phase 6.29)

> **Scope:** KLayout DEF-to-GDSII stream-out from the Phase 6.28 repaired/routed database (`mnx8_signoff.def`) merged with `sky130_fd_sc_hd.gds`. Foundry-qualified Magic/KLayout DRC, Netgen LVS, and tapeout signoff are NOT claimed.

## Summary

| Metric | Value |
|---|---|
| GDSII File | `asic/output/gdsii/mnx8_processor_top.gds` ({gds_size_bytes:,} bytes) |
| Matching DEF / Verilog | `mnx8_processor_top.def` / `mnx8_processor_top.v` |
| Top-Level Cell | `{TOP_CELL}` (reopened top cells: `{reopened_top_cells}`) |
| Die Bounding Box (GDSII) | `{gds_bbox_um['width_um']} µm x {gds_bbox_um['height_um']} µm` (`({gds_bbox_um['xmin_um']}, {gds_bbox_um['ymin_um']})` to `({gds_bbox_um['xmax_um']}, {gds_bbox_um['ymax_um']})`) |
| Die Area (DEF `DIEAREA`) | `{def_die['width_um']} µm x {def_die['height_um']} µm` (match: `{dims_match}`) |
| Standard-Cell Instances | **{std_insts}** (Phase 6.28 expected: {signoff_insts}, match: `{insts_match}`) |
| Unique Standard-Cell Masters | {len(unique_std_cells)} |
| Via Instances (`VIA_*`) | {via_insts} |
| Missing / Orphan Cell References | **{len(missing_cells)}** / **{len(orphan_cells)}** |
| Routing Geometry Present | **`{routing_present}`** (`met1`={routing_shapes['met1']}, `met2`={routing_shapes['met2']}, `met3`={routing_shapes['met3']}, `met4`={routing_shapes['met4']}, `met5`={routing_shapes['met5']}) |
| Validation Status | **{"PASS" if report['validation_pass'] else "FAIL"}** |
"""
    with open(os.path.join(RPT_DIR, "gdsii_report.md"), "w", encoding="utf-8") as fh:
        fh.write(md)

    print(f"[INFO] Phase 6.29 GDSII Validation: PASS={report['validation_pass']} (size={gds_size_bytes} B, insts={std_insts})")
    if not report["validation_pass"]:
        sys.exit(1)


if __name__ == "__main__":
    main()
