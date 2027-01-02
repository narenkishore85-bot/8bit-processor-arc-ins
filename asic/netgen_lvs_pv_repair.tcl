# ==============================================================================
# MNX-8 SKY130 HD — Phase 6.30.1 Netgen LVS Comparison
# ==============================================================================

set layout_spice "asic/output/pv_repair/mnx8_pv_repair_extracted.spice"
set ref_verilog  "asic/output/pv_repair/mnx8_pv_repair_lvs.v"
set rpt_dir      "asic/reports/pv_repair"
set lvs_rpt      "$rpt_dir/netgen_lvs.rpt"
set lvs_json     "$rpt_dir/netgen_lvs.json"

file mkdir $rpt_dir

set pdk_root $::env(PDK_ROOT)
set setup_tcl "$pdk_root/sky130A/libs.tech/netgen/sky130A_setup.tcl"
set stdcell_spice "$pdk_root/sky130A/libs.ref/sky130_fd_sc_hd/spice/sky130_fd_sc_hd.spice"

foreach {lbl fpath} [list \
    "Extracted SPICE" $layout_spice \
    "Reference LVS Verilog" $ref_verilog \
    "Netgen Setup" $setup_tcl \
    "StdCell SPICE" $stdcell_spice] {
    if {![file exists $fpath] || [file size $fpath] == 0} {
        puts stderr "ERROR: Missing $lbl: $fpath"
        quit
    }
}

puts "=== Netgen LVS (Phase 6.30.1): $layout_spice vs. $ref_verilog ==="
set c1 [readnet spice $layout_spice]
set c2 [readnet spice $stdcell_spice]
readnet verilog $ref_verilog $c2

lvs "$c1 processor_top" "$c2 processor_top" $setup_tcl $lvs_rpt -json
if {[file exists "comp.json"]} {
    file rename -force "comp.json" $lvs_json
}
quit
