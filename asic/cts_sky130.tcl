# ==============================================================================
# MNX-8 SKY130 HD — Phase 6.21 OpenROAD Clock Tree Synthesis (CTS)
#
# Input Baseline : Phase 6.20 Detailed Placement (asic/output/detailed_placement/mnx8_detailed_placed.odb)
# Scope          : CTS for `clk`, legalization of inserted clock buffers,
#                  and pre/post-CTS placement-estimated timing & electrical checks.
#                  Does NOT run global routing, detailed routing, or post-route STA.
# ==============================================================================

proc env_or_default {name default_val} {
    if {[info exists ::env($name)] && $::env($name) ne ""} {
        return $::env($name)
    }
    return $default_val
}

proc collect_cell_stats {block dbu} {
    set insts [$block getInsts]
    set total [llength $insts]
    set placed 0
    set unplaced 0
    set clkbuf_cnt 0
    set std_area 0.0
    foreach inst $insts {
        set master [$inst getMaster]
        set mname  [$master getName]
        set mw [expr {[$master getWidth]  / $dbu}]
        set mh [expr {[$master getHeight] / $dbu}]
        set std_area [expr {$std_area + ($mw * $mh)}]
        if {[string match "*clkbuf*" $mname] || [string match "*clkinv*" $mname]} {
            incr clkbuf_cnt
        }
        set pstat [$inst getPlacementStatus]
        if {$pstat eq "PLACED" || $pstat eq "FIRM" || $pstat eq "LOCKED" || $pstat eq "COVER"} {
            incr placed
        } else {
            incr unplaced
        }
    }
    set core_box [$block getCoreArea]
    set core_area [expr {(([$core_box xMax] - [$core_box xMin]) / $dbu) * (([$core_box yMax] - [$core_box yMin]) / $dbu)}]
    set util [expr {$core_area > 0.0 ? ($std_area / $core_area) * 100.0 : 0.0}]

    set bterms [$block getBTerms]
    set total_pins [llength $bterms]
    set placed_pins 0
    set unplaced_pins {}
    foreach bt $bterms {
        if {[llength [$bt getBPins]] > 0} {
            incr placed_pins
        } else {
            lappend unplaced_pins [$bt getName]
        }
    }
    return [list $total $placed $unplaced $clkbuf_cnt $std_area $util $total_pins $placed_pins $unplaced_pins]
}

set dp_odb        [env_or_default MNX8_DP_ODB        "asic/output/detailed_placement/mnx8_detailed_placed.odb"]
set lib_path      [env_or_default MNX8_LIB           "asic/pdk/sky130_fd_sc_hd__tt_025C_1v80.lib"]
set sdc_path      [env_or_default MNX8_SDC           "asic/constraints/mnx8_sky130.sdc"]
set clk_period    [env_or_default MNX8_CLK_PERIOD    "50.0"]
set clk_port      [env_or_default MNX8_CLK_PORT      "clk"]
set expected_pins [env_or_default MNX8_EXPECTED_PINS "45"]
set out_dir       [env_or_default MNX8_CTS_OUT_DIR   "asic/output/cts"]
set rpt_dir       [env_or_default MNX8_CTS_RPT_DIR   "asic/reports/cts"]
set top_module    [env_or_default MNX8_TOP           "processor_top"]

file mkdir $out_dir
file mkdir $rpt_dir

set warnings {}

foreach {label fpath} [list \
    "Detailed Placement ODB" $dp_odb \
    "Liberty"                $lib_path \
    "SDC"                    $sdc_path] {
    if {![file exists $fpath]} {
        puts "ERROR: Required $label file not found: $fpath"
        exit 1
    }
}

puts "=== MNX-8 SKY130 Clock Tree Synthesis (Phase 6.21) ==="
puts "Input DP ODB      : $dp_odb"
puts "Liberty           : $lib_path"
puts "SDC               : $sdc_path"
puts "Clock Port        : $clk_port ($clk_period ns)"
puts "Expected I/O Pins : $expected_pins"

# 1. Load Liberty, Phase 6.20 detailed-placed ODB, and SDC
read_liberty $lib_path
read_db $dp_odb
set ::env(MNX8_CLK_PERIOD) $clk_period
read_sdc $sdc_path

if {[catch {set_wire_rc -signal -layer met2} err]} { lappend warnings "set_wire_rc (signal met2): $err" }
if {[catch {set_wire_rc -clock -layer met3} err]}  { lappend warnings "set_wire_rc (clock met3): $err" }

set db    [ord::get_db]
set block [[$db getChip] getBlock]
set dbu   [expr {double([$block getDbUnitsPerMicron])}]

set die_box  [$block getDieArea]
set core_box [$block getCoreArea]
set die_w    [expr {([$die_box xMax]  - [$die_box xMin])  / $dbu}]
set die_h    [expr {([$die_box yMax]  - [$die_box yMin])  / $dbu}]
set core_w   [expr {([$core_box xMax] - [$core_box xMin]) / $dbu}]
set core_h   [expr {([$core_box yMax] - [$core_box yMin]) / $dbu}]

# Count clock sinks (register clock pins)
set clk_sinks [llength [all_registers -clock_pins]]

# 2. Pre-CTS timing & electrical checks (placement-based parasitics)
lassign [collect_cell_stats $block $dbu] pre_total pre_placed pre_unplaced pre_clkbuf pre_area pre_util pre_pins pre_placed_pins _pre_up
if {[catch {estimate_parasitics -placement} err]} { lappend warnings "pre-CTS estimate_parasitics: $err" }

report_wns > [file join $rpt_dir "cts_pre_wns_tns.rpt"]
report_tns >> [file join $rpt_dir "cts_pre_wns_tns.rpt"]
report_checks -path_delay max -fields {slew cap input_pins fanout} -format full_clock_expanded -digits 4 > [file join $rpt_dir "cts_pre_setup.rpt"]
report_checks -path_delay min -fields {slew cap input_pins fanout} -format full_clock_expanded -digits 4 > [file join $rpt_dir "cts_pre_hold.rpt"]
report_check_types -max_slew -max_capacitance -max_fanout -violators > [file join $rpt_dir "cts_pre_drv.rpt"]

# 3. Run Clock Tree Synthesis for `clk`
set buf_list [list \
    sky130_fd_sc_hd__clkbuf_1 \
    sky130_fd_sc_hd__clkbuf_2 \
    sky130_fd_sc_hd__clkbuf_4 \
    sky130_fd_sc_hd__clkbuf_8 \
    sky130_fd_sc_hd__clkbuf_16]

if {[catch {clock_tree_synthesis -root_buf sky130_fd_sc_hd__clkbuf_8 -buf_list $buf_list -sink_clustering_enable} cts_err]} {
    puts "WARN: CTS with clustering failed ($cts_err); retrying standard CTS..."
    lappend warnings "CTS clustering fallback: $cts_err"
    if {[catch {clock_tree_synthesis -root_buf sky130_fd_sc_hd__clkbuf_8 -buf_list $buf_list} cts_err2]} {
        puts "ERROR: clock_tree_synthesis failed: $cts_err2"
        exit 1
    }
}

# Switch clock to propagated mode post-CTS
set_propagated_clock [all_clocks]

# 4. Legalize inserted clock buffers
if {[catch {detailed_placement} dp_err]} {
    lappend warnings "Post-CTS detailed_placement warning: $dp_err"
    puts "WARN: Post-CTS detailed_placement: $dp_err"
}

set legality_status "PASS"
set legality_detail ""
if {[catch {check_placement -verbose} chk_err]} {
    set legality_status "FAIL"
    set legality_detail $chk_err
    lappend warnings "Post-CTS check_placement -verbose failed: $chk_err"
}

# 5. Post-CTS timing, skew/latency, and electrical checks (placement-based parasitics)
if {[catch {estimate_parasitics -placement} err]} { lappend warnings "post-CTS estimate_parasitics: $err" }

report_wns > [file join $rpt_dir "cts_post_wns_tns.rpt"]
report_tns >> [file join $rpt_dir "cts_post_wns_tns.rpt"]
report_checks -path_delay max -fields {slew cap input_pins fanout} -format full_clock_expanded -digits 4 > [file join $rpt_dir "cts_post_setup.rpt"]
report_checks -path_delay min -fields {slew cap input_pins fanout} -format full_clock_expanded -digits 4 > [file join $rpt_dir "cts_post_hold.rpt"]
report_check_types -max_slew -max_capacitance -max_fanout -violators > [file join $rpt_dir "cts_post_drv.rpt"]
report_design_area > [file join $rpt_dir "cts_area.rpt"]

set fp_sk [open [file join $rpt_dir "cts_skew_latency.rpt"] w]
puts $fp_sk "=== MNX-8 Post-CTS Clock Skew & Latency Report ($clk_port) ==="
close $fp_sk
report_clock_properties >> [file join $rpt_dir "cts_skew_latency.rpt"]
if {[catch {report_clock_skew -clock $clk_port -setup >> [file join $rpt_dir "cts_skew_latency.rpt"]} err]} {
    lappend warnings "report_clock_skew (setup): $err"
}
if {[catch {report_clock_skew -clock $clk_port -hold >> [file join $rpt_dir "cts_skew_latency.rpt"]} err]} {
    lappend warnings "report_clock_skew (hold): $err"
}

# 6. Export post-CTS ODB and DEF
set odb_file [file join $out_dir "mnx8_cts.odb"]
set def_file [file join $out_dir "mnx8_cts.def"]
write_db  $odb_file
write_def $def_file

# 7. Post-CTS physical & pin statistics
lassign [collect_cell_stats $block $dbu] post_total post_placed post_unplaced post_clkbuf post_area post_util post_pins post_placed_pins post_unplaced_pins
set added_cells  [expr {$post_total - $pre_total}]
set added_clkbuf [expr {$post_clkbuf - $pre_clkbuf}]
set cells_ok [expr {$post_total > 0 && $post_unplaced == 0}]
set pins_ok  [expr {$post_pins == $expected_pins && $post_placed_pins == $expected_pins}]
if {!$cells_ok} { lappend warnings "Unplaced cells post-CTS: $post_unplaced / $post_total" }
if {!$pins_ok}  { lappend warnings "I/O pin check mismatch post-CTS: placed=$post_placed_pins total=$post_pins expected=$expected_pins" }

# 8. Legality report
set fp_leg [open [file join $rpt_dir "cts_legality.rpt"] w]
puts $fp_leg "=== MNX-8 Post-CTS Placement Legality Report (Phase 6.21) ==="
puts $fp_leg "check_placement -verbose : $legality_status"
puts $fp_leg "All cells placed         : [expr {$cells_ok ? "PASS" : "FAIL"}] ($post_placed / $post_total, unplaced: $post_unplaced)"
puts $fp_leg "All $expected_pins I/O pins placed  : [expr {$pins_ok ? "PASS" : "FAIL"}] ($post_placed_pins / $post_pins)"
if {[llength $post_unplaced_pins] > 0} { puts $fp_leg "Unplaced pins: $post_unplaced_pins" }
if {$legality_detail ne ""} { puts $fp_leg "\nDetail:\n$legality_detail" }
if {[llength $warnings] > 0} {
    puts $fp_leg "\nWarnings:"
    foreach w $warnings { puts $fp_leg "  - $w" }
} else {
    puts $fp_leg "\nWarnings: None"
}
close $fp_leg

# 9. Summary report
set fp_sum [open [file join $rpt_dir "cts_summary.rpt"] w]
puts $fp_sum "======================================================================"
puts $fp_sum "MNX-8 SKY130 HD — Clock Tree Synthesis Summary (Phase 6.21)"
puts $fp_sum "======================================================================"
puts $fp_sum [format "Die Dimensions         : %.2f um x %.2f um" $die_w $die_h]
puts $fp_sum [format "Core Dimensions        : %.2f um x %.2f um" $core_w $core_h]
puts $fp_sum [format "Clock Port / Period    : %s / %.2f ns (%.2f MHz)" $clk_port $clk_period [expr {1000.0 / $clk_period}]]
puts $fp_sum [format "Clock Sinks (FF pins)  : %d" $clk_sinks]
puts $fp_sum ""
puts $fp_sum [format "Total Cells (Pre->Post): %d -> %d (added: %+d)" $pre_total $post_total $added_cells]
puts $fp_sum [format "Clock Buffers/Invs     : %d -> %d (added: %+d)" $pre_clkbuf $post_clkbuf $added_clkbuf]
puts $fp_sum [format "Std-Cell Area          : %.4f -> %.4f um^2" $pre_area $post_area]
puts $fp_sum [format "Core Utilization       : %.2f %% -> %.2f %%" $pre_util $post_util]
puts $fp_sum [format "I/O Pins Placed        : %d / %d (expected: %d)" $post_placed_pins $post_pins $expected_pins]
puts $fp_sum "Legality Check         : $legality_status"
puts $fp_sum "OpenDB Export          : $odb_file"
puts $fp_sum "DEF Export             : $def_file"
puts $fp_sum "Warnings Count         : [llength $warnings]"
puts $fp_sum "Scope                  : CTS + Legalization ONLY (no global/detailed routing)"
puts $fp_sum "======================================================================"
close $fp_sum

# 10. Metrics JSON
set fp_j [open [file join $rpt_dir "cts_metrics.json"] w]
puts $fp_j "{"
puts $fp_j "  \"top_module\": \"$top_module\","
puts $fp_j "  \"clock_port\": \"$clk_port\","
puts $fp_j "  \"clock_period_ns\": $clk_period,"
puts $fp_j [format "  \"clock_mhz\": %.4f," [expr {1000.0 / $clk_period}]]
puts $fp_j "  \"clock_sinks\": $clk_sinks,"
puts $fp_j [format "  \"die_width_um\": %.4f," $die_w]
puts $fp_j [format "  \"die_height_um\": %.4f," $die_h]
puts $fp_j [format "  \"core_width_um\": %.4f," $core_w]
puts $fp_j [format "  \"core_height_um\": %.4f," $core_h]
puts $fp_j "  \"pre_total_instances\": $pre_total,"
puts $fp_j "  \"post_total_instances\": $post_total,"
puts $fp_j "  \"added_instances\": $added_cells,"
puts $fp_j "  \"pre_clkbuf_count\": $pre_clkbuf,"
puts $fp_j "  \"post_clkbuf_count\": $post_clkbuf,"
puts $fp_j "  \"added_clkbuf_count\": $added_clkbuf,"
puts $fp_j [format "  \"pre_std_cell_area_um2\": %.4f," $pre_area]
puts $fp_j [format "  \"post_std_cell_area_um2\": %.4f," $post_area]
puts $fp_j [format "  \"pre_utilization_pct\": %.4f," $pre_util]
puts $fp_j [format "  \"post_utilization_pct\": %.4f," $post_util]
puts $fp_j "  \"post_placed_instances\": $post_placed,"
puts $fp_j "  \"post_unplaced_instances\": $post_unplaced,"
puts $fp_j "  \"total_io_pins\": $post_pins,"
puts $fp_j "  \"placed_io_pins\": $post_placed_pins,"
puts $fp_j "  \"expected_io_pins\": $expected_pins,"
puts $fp_j "  \"legality_status\": \"$legality_status\","
puts $fp_j "  \"cells_check_pass\": [expr {$cells_ok ? "true" : "false"}],"
puts $fp_j "  \"pins_check_pass\": [expr {$pins_ok ? "true" : "false"}],"
puts $fp_j "  \"warning_count\": [llength $warnings]"
puts $fp_j "}"
close $fp_j

puts "CTS complete. Reports written to $rpt_dir"
exit 0
