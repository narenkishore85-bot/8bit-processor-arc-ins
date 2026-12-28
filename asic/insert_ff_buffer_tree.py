#!/usr/bin/env python3
"""Insert balanced sky130_fd_sc_hd__buf_4 trees on violating FF output nets."""

import os
import re
import sys

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC_NETLIST = os.path.join(REPO_ROOT, "asic", "output", "exp_ff_buffered", "mnx8_sky130_ff_buffered.v")
DST_NETLIST = os.path.join(REPO_ROOT, "asic", "output", "exp_ff_tree", "mnx8_sky130_ff_tree.v")

TARGET_NETS = [f"\\CPU.ALU.A [{i}]" for i in range(8)]
BUF_FANOUT = 8  # 8 x buf_4 per violating FF (~34 sinks/buffer)


def main():
    os.makedirs(os.path.dirname(DST_NETLIST), exist_ok=True)
    txt = open(SRC_NETLIST, "r", encoding="utf-8").read()

    # Replace sink pin connections on each target net across chunks of BUF_FANOUT
    # Keep driver (.Q(\CPU.ALU.A [i])) intact; rewrite sink connections (.PIN(\CPU.ALU.A [i]))
    new_wires = []
    new_bufs = []

    for bit_idx, net in enumerate(TARGET_NETS):
        esc_net = re.escape(net)
        # Match sink pin connections like .D(\CPU.ALU.A [7] ) or .A(\CPU.ALU.A [7])
        # Exclude output driver .Q(
        sink_pat = re.compile(rf"(\.(?!Q\b|X\b|Y\b)\w+\(\s*){esc_net}(\s*\))")

        matches = list(sink_pat.finditer(txt))
        if not matches:
            print(f"[WARN] No sinks found for {net}", file=sys.stderr)
            continue

        leaf_names = [f"_ff_buf_A{bit_idx}_{k}_" for k in range(BUF_FANOUT)]
        for ln in leaf_names:
            new_wires.append(f"  wire {ln};")
            new_bufs.append(
                f"  sky130_fd_sc_hd__buf_4 _buf_tree_A{bit_idx}_{ln} (\n"
                f"    .A({net}),\n"
                f"    .X({ln})\n"
                f"  );"
            )

        # Rebuild txt replacing each sink occurrence round-robin across leaf_names
        out_parts = []
        last_pos = 0
        for idx, m in enumerate(matches):
            out_parts.append(txt[last_pos:m.start()])
            leaf = leaf_names[idx % BUF_FANOUT]
            out_parts.append(f"{m.group(1)}{leaf}{m.group(2)}")
            last_pos = m.end()
        out_parts.append(txt[last_pos:])
        txt = "".join(out_parts)

    # Inject new wires after module port declarations and buffers before endmodule
    wire_block = "\n".join(new_wires) + "\n"
    buf_block = "\n".join(new_bufs) + "\n"

    txt = re.sub(r"(output \[2:0\] dbg_state;\s*\n)", r"\1" + wire_block, txt, count=1)
    txt = txt.replace("endmodule", buf_block + "endmodule", 1)

    with open(DST_NETLIST, "w", encoding="utf-8") as fh:
        fh.write(txt)

    print(f"Inserted {len(new_bufs)} sky130_fd_sc_hd__buf_4 buffers -> {DST_NETLIST}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
