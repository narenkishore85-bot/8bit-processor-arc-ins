#!/usr/bin/env python3
"""
MNX-8 SKY130 HD — Phase 6.29 KLayout GDSII Visual Renderer.
Run inside KLayout (under xvfb-run on headless Linux):
  xvfb-run -a klayout -z -r asic/render_gdsii_views.py
"""

import os
import sys
import pya

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
GDS_PATH = os.path.join(REPO_ROOT, "asic", "output", "gdsii", "mnx8_processor_top.gds")
LYP_PATH = os.path.join(REPO_ROOT, "asic", "pdk", "sky130hd.lyp")
RPT_DIR = os.path.join(REPO_ROOT, "asic", "reports", "gdsii")

PLACEMENT_LAYERS = {(64, 20), (65, 20), (66, 20), (67, 20), (235, 4)}
ROUTING_LAYERS = {(68, 20), (68, 44), (69, 20), (69, 44), (70, 20), (70, 44), (71, 20), (71, 44), (72, 20)}


def set_visible_layers(view, allowed_pairs):
    it = view.begin_layers()
    while not it.at_end():
        lp = it.current()
        pair = (lp.source_layer, lp.source_datatype)
        lp.visible = (allowed_pairs is None) or (pair in allowed_pairs)
        it.next()


def main():
    if not os.path.isfile(GDS_PATH):
        print(f"[ERROR] Missing GDSII file: {GDS_PATH}", file=sys.stderr)
        sys.exit(1)

    os.makedirs(RPT_DIR, exist_ok=True)
    view = pya.LayoutView()
    view.load_layout(GDS_PATH, True)
    if os.path.isfile(LYP_PATH):
        view.load_layer_props(LYP_PATH)
    view.max_hier()
    view.zoom_fit()

    # 1. Full-chip layout PNG
    set_visible_layers(view, None)
    view.save_image(os.path.join(RPT_DIR, "mnx8_gds_full_chip.png"), 1400, 1400)

    # 2. High-resolution layout preview
    view.save_image(os.path.join(RPT_DIR, "mnx8_gds_hires.png"), 2400, 2400)

    # 3. Standard-cell placement visualization
    set_visible_layers(view, PLACEMENT_LAYERS)
    view.save_image(os.path.join(RPT_DIR, "mnx8_gds_placement.png"), 1400, 1400)

    # 4. Routing visualization
    set_visible_layers(view, ROUTING_LAYERS)
    view.save_image(os.path.join(RPT_DIR, "mnx8_gds_routing.png"), 1400, 1400)

    print("[INFO] Rendered 4 GDSII layout PNGs in asic/reports/gdsii/.")


if __name__ == "__main__":
    main()
