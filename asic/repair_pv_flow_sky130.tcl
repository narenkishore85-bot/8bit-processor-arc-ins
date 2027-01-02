# ==============================================================================
# MNX-8 SKY130 HD — Phase 6.30.1 Physical Verification Repair Flow
#
# Preserves Phase 6.18-6.29 baseline scripts, RTL, and SDC untouched.
# Adds:
#   - Tapcell insertion (sky130_fd_sc_hd__tapvpwrvgnd_1, distance 14 um)
#   - Connected PDN (VDD/VSS on met1 followpins, met4, met5)
#   - Standard-cell filler placement (fill_1, fill_2, fill_4, fill_8)
#   - Multi-corner STA (tt, ff, ss), DRV audit, OpenRCX extraction,
#     and both functional Verilog + PG-connected LVS Verilog export.
# ==============================================================================

proc env_or_default {name default_val} {
    if {[info exists ::env($name)] && $::env($name) ne ""} {
        return $::env($name)
    }
    return $default_val
}

proc clear_signal_routes {block} {
    set cleared 0
    foreach net [$block getNets] {
        if {[$net isSpecial]} { continue }
        set w [$net getWire]
        if {$w ne "NULL" && $w ne ""} {
            odb::dbWire_destroy $w
            incr cleared
        }
        catch {$net clearGuides}
    }
    return $cleared
}

set netlist_path [env_or_default MNX8_NETLIST    "asic/output/exp_ff_tree/mnx8_sky130_ff_tree.v"]
set tech_lef     [env_or_default MNX8_TECH_LEF   "asic/pdk/sky130_fd_sc_hd.tlef"]
set cell_lef     [env_or_default MNX8_CELL_LEF   "asic/pdk/sky130_fd_sc_hd_merged.lef"]
set lib_tt       [env_or_default MNX8_LIB_TT     "asic/pdk/sky130_fd_sc_hd__tt_025C_1v80.lib"]
set lib_ff       [env_or_default MNX8_LIB_FF     "asic/pdk/sky130_fd_sc_hd__ff_n40C_1v95.lib"]
set lib_ss       [env_or_default MNX8_LIB_SS     "asic/pdk/sky130_fd_sc_hd__ss_n40C_1v40.lib"]
set rcx_rules    [env_or_default MNX8_RCX_RULES  "asic/pdk/rcx_patterns.rules"]
set sdc_path     [env_or_default MNX8_SDC        "asic/constraints/mnx8_sky130.sdc"]
set clk_period   [env_or_default MNX8_CLK_PERIOD "50.0"]
set util_pct     [env_or_default MNX8_UTILIZATION "60"]
set gp_density   [env_or_default MNX8_GP_DENSITY "0.60"]
set aspect_ratio [env_or_default MNX8_ASPECT_RATIO "1.0"]
set core_margin  [env_or_default MNX8_CORE_MARGIN "10.0"]
set out_dir      [env_or_default MNX8_PV_OUT_DIR "asic/output/pv_repair"]
set rpt_dir      [env_or_default MNX8_PV_RPT_DIR "asic/reports/pv_repair"]
set top_module   [env_or_default MNX8_TOP        "processor_top"]

file mkdir $out_dir
file mkdir $rpt_dir

puts "=== MNX-8 SKY130 Physical Verification Repair Flow (Phase 6.30.1) ==="

# 1. Load LEFs, Multi-Corner Liberties, Netlist, and Unmodified SDC
read_lef $tech_lef
read_lef $cell_lef
read_liberty $lib_tt
read_liberty $lib_ff
read_liberty $lib_ss

read_verilog $netlist_path
link_design $top_module

set ::env(MNX8_CLK_PERIOD) $clk_period
read_sdc $sdc_path

# 2. Floorplan + Tracks + Pins
initialize_floorplan \
    -utilization $util_pct \
    -aspect_ratio $aspect_ratio \
    -core_space $core_margin \
    -site unithd
make_tracks
place_pins -hor_layers met3 -ver_layers met2

# 3. Tapcell Insertion (fixes nwell/substrate tap spacing)
tapcell -distance 14 -tapcell_master "sky130_fd_sc_hd__tapvpwrvgnd_1"

# 4. Power Distribution Network (VDD / VSS)
add_global_connection -defer_connection -net {VDD} -inst_pattern {.*} -pin_pattern {^VDD$} -power
add_global_connection -defer_connection -net {VDD} -inst_pattern {.*} -pin_pattern {^VDDPE$}
add_global_connection -defer_connection -net {VDD} -inst_pattern {.*} -pin_pattern {^VDDCE$}
add_global_connection -defer_connection -net {VDD} -inst_pattern {.*} -pin_pattern {VPWR}
add_global_connection -defer_connection -net {VDD} -inst_pattern {.*} -pin_pattern {VPB}
add_global_connection -defer_connection -net {VSS} -inst_pattern {.*} -pin_pattern {^VSS$} -ground
add_global_connection -defer_connection -net {VSS} -inst_pattern {.*} -pin_pattern {^VSSE$}
add_global_connection -defer_connection -net {VSS} -inst_pattern {.*} -pin_pattern {VGND}
add_global_connection -defer_connection -net {VSS} -inst_pattern {.*} -pin_pattern {VNB}
global_connect

set_voltage_domain -name {CORE} -power {VDD} -ground {VSS}
define_pdn_grid -name {grid} -voltage_domains {CORE}
add_pdn_stripe -grid {grid} -layer {met1} -width {0.48} -pitch {5.44} -offset {0} -followpins
add_pdn_stripe -grid {grid} -layer {met4} -width {1.600} -pitch {27.140} -offset {13.570}
add_pdn_stripe -grid {grid} -layer {met5} -width {1.600} -pitch {27.200} -offset {13.600}
add_pdn_connect -grid {grid} -layers {met1 met4}
add_pdn_connect -grid {grid} -layers {met4 met5}
pdngen

# 5. Global & Detailed Placement
set_wire_rc -signal -layer met2
set_wire_rc -clock -layer met3
global_placement -density $gp_density -timing_driven
detailed_placement
check_placement -verbose

# 6. Clock Tree Synthesis
clock_tree_synthesis \
    -root_buf sky130_fd_sc_hd__clkbuf_8 \
    -buf_list "sky130_fd_sc_hd__clkbuf_16 sky130_fd_sc_hd__clkbuf_8 sky130_fd_sc_hd__clkbuf_4 sky130_fd_sc_hd__clkbuf_1"
repair_clock_inverters
detailed_placement
set_propagated_clock [all_clocks]

# 7. Pre-Route Timing & DRV Repair (Setup, Hold, Slew/Cap)
global_connect
repair_design -slew_margin 30 -cap_margin 30
repair_timing -setup
repair_timing -hold -hold_margin 0.05
detailed_placement
check_placement -verbose

# 8. Routing (Pass 1: Global Route + GR-parasitic repair)
set_routing_layers -signal met1-met5 -clock met3-met5
foreach {layer adj} {met1 0.50 met2 0.30 met3 0.25 met4 0.20 met5 0.20} {
    catch {set_global_routing_layer_adjustment $layer $adj}
}
global_route -guide_file [file join $out_dir "mnx8_pv_repair.guide"] \
             -congestion_report_file [file join $rpt_dir "pv_gr_congestion.rpt"] -verbose
estimate_parasitics -global_routing
repair_design -slew_margin 25 -cap_margin 25
repair_timing -hold -hold_margin 0.05
detailed_placement
check_placement -verbose

# 9. Filler Cell Insertion (bridges nwell/hvtp across cell gaps)
set fill_cells {sky130_fd_sc_hd__fill_1 sky130_fd_sc_hd__fill_2 sky130_fd_sc_hd__fill_4 sky130_fd_sc_hd__fill_8}
filler_placement $fill_cells
global_connect
check_placement -verbose

# 10. Detailed Route + OpenRCX Parasitic Extraction + Post-Route DRV/Hold Closure Loop
set block [[ [ord::get_db] getChip ] getBlock]
clear_signal_routes $block
global_route -guide_file [file join $out_dir "mnx8_pv_repair.guide"] \
             -congestion_report_file [file join $rpt_dir "pv_gr_congestion.rpt"] -verbose
pin_access
detailed_route -output_drc [file join $rpt_dir "pv_dr_drc.rpt"] \
               -output_maze [file join $out_dir "pv_dr_maze.log"] -verbose 1

define_process_corner -ext_model_index 0 X
extract_parasitics -ext_model_file $rcx_rules
set spef_file [file join $out_dir "mnx8_pv_repair.spef"]
write_spef $spef_file

if {[info commands define_scene] ne ""} {
    set corner_opt "-scene"
    read_spef -name pv_spef $spef_file
    define_scene tt -liberty sky130_fd_sc_hd__tt_025C_1v80 -spef pv_spef
    define_scene ff -liberty sky130_fd_sc_hd__ff_n40C_1v95 -spef pv_spef
    define_scene ss -liberty sky130_fd_sc_hd__ss_n40C_1v40 -spef pv_spef
} else {
    set corner_opt "-corner"
    foreach c {tt ff ss} {
        read_spef -corner $c $spef_file
    }
}

# Check post-route DRV and hold; if any DRV or hold < 50 ps, remove fillers, repair, re-fill, re-route, re-extract
set drv_rpt [file join $rpt_dir "pv_drv.rpt"]
report_check_types -max_slew -max_capacitance -max_fanout -violators -digits 6 > $drv_rpt
set post_hold_wns [sta::worst_slack -min]
if {[file size $drv_rpt] > 0 || $post_hold_wns < 0.050} {
    puts "Post-route DRV/Hold repair triggered (drv_size=[file size $drv_rpt], hold=$post_hold_wns ns)..."
    catch {remove_fillers}
    repair_design -slew_margin 35 -cap_margin 35
    repair_timing -hold -hold_margin 0.05
    global_connect
    detailed_placement
    filler_placement $fill_cells
    global_connect
    check_placement -verbose
    clear_signal_routes $block
    global_route -guide_file [file join $out_dir "mnx8_pv_repair.guide"] \
                 -congestion_report_file [file join $rpt_dir "pv_gr_congestion.rpt"] -verbose
    pin_access
    detailed_route -output_drc [file join $rpt_dir "pv_dr_drc.rpt"] \
                   -output_maze [file join $out_dir "pv_dr_maze.log"] -verbose 1
    extract_parasitics -ext_model_file $rcx_rules
    write_spef $spef_file
    if {[info commands define_scene] ne ""} {
        read_spef -name pv_spef $spef_file
    } else {
        foreach c {tt ff ss} {
            read_spef -corner $c $spef_file
        }
    }
}

foreach c {tt ff ss} {
    report_checks $corner_opt $c -path_delay max -fields {slew cap input_pins fanout} -format full_clock_expanded -digits 4 > [file join $rpt_dir "pv_setup_${c}.rpt"]
    report_checks $corner_opt $c -path_delay min -fields {slew cap input_pins fanout} -format full_clock_expanded -digits 4 > [file join $rpt_dir "pv_hold_${c}.rpt"]
}
report_wns >  [file join $rpt_dir "pv_wns_tns.rpt"]
report_tns >> [file join $rpt_dir "pv_wns_tns.rpt"]
report_check_types -max_slew -max_capacitance -max_fanout -violators -digits 6 > $drv_rpt

# 12. Export ODB, DEF, Functional Verilog (without physical-only cells), and PG-connected LVS Verilog
set phys_only_cells {sky130_fd_sc_hd__fill_1 sky130_fd_sc_hd__fill_2 sky130_fd_sc_hd__fill_4 sky130_fd_sc_hd__fill_8 sky130_fd_sc_hd__tapvpwrvgnd_1}
write_db  [file join $out_dir "mnx8_pv_repair.odb"]
write_def [file join $out_dir "mnx8_pv_repair.def"]
write_verilog -remove_cells $phys_only_cells [file join $out_dir "mnx8_pv_repair.v"]
set lvs_v_path [file join $out_dir "mnx8_pv_repair_lvs.v"]
write_verilog -include_pwr_gnd -remove_cells $phys_only_cells $lvs_v_path

# 13. Metrics JSON
set dbu [expr {double([$block getDbUnitsPerMicron])}]
set total_insts [llength [$block getInsts]]
set fill_cnt 0
set tap_cnt 0
set std_area 0.0
foreach inst [$block getInsts] {
    set master [$inst getMaster]
    set mname  [$master getName]
    set mw [expr {[$master getWidth]  / $dbu}]
    set mh [expr {[$master getHeight] / $dbu}]
    set std_area [expr {$std_area + ($mw * $mh)}]
    if {[string match "*__fill_*" $mname]} {
        incr fill_cnt
    } elseif {[string match "*__tap*" $mname]} {
        incr tap_cnt
    }
}
set unrouted_nets 0
set routed_nets 0
foreach net [$block getNets] {
    if {[$net isSpecial]} { continue }
    if {[expr {[llength [$net getITerms]] + [llength [$net getBTerms]]}] < 2} { continue }
    if {[$net getWire] ne "NULL" && [$net getWire] ne ""} { incr routed_nets } else { incr unrouted_nets }
}
set setup_wns [format "%.4f" [sta::worst_slack -max]]
set hold_wns  [format "%.4f" [sta::worst_slack -min]]
set setup_ep  [expr {int([sta::endpoint_violation_count max])}]
set hold_ep   [expr {int([sta::endpoint_violation_count min])}]

set fp_j [open [file join $rpt_dir "pv_repair_metrics.json"] w]
puts $fp_j "{"
puts $fp_j "  \"total_instances\": $total_insts,"
puts $fp_j "  \"tap_cells\": $tap_cnt,"
puts $fp_j "  \"filler_cells\": $fill_cnt,"
puts $fp_j [format "  \"std_and_phys_area_um2\": %.4f," $std_area]
puts $fp_j "  \"routed_nets\": $routed_nets,"
puts $fp_j "  \"unrouted_nets\": $unrouted_nets,"
puts $fp_j "  \"setup_worst_slack_ns\": $setup_wns,"
puts $fp_j "  \"hold_worst_slack_ns\": $hold_wns,"
puts $fp_j "  \"setup_violating_endpoints\": $setup_ep,"
puts $fp_j "  \"hold_violating_endpoints\": $hold_ep"
puts $fp_j "}"
close $fp_j

puts "Phase 6.30.1 OpenROAD flow complete: Setup=$setup_wns ns, Hold=$hold_wns ns, Tap=$tap_cnt, Fill=$fill_cnt, Unrouted=$unrouted_nets"
exit 0
