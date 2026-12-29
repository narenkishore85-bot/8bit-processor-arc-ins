# ==============================================================================
# MNX-8 SKY130 HD — Phase 6.22 OpenROAD Post-CTS Timing Repair
#
# Input Baseline : Phase 6.21 CTS (asic/output/cts/mnx8_cts.odb)
# Scope          : Post-CTS setup/hold repair (preserving 50 ns SDC untouched),
#                  legalization of inserted cells, and pre/post timing & DRV checks.
#                  Does NOT run global routing, detailed routing, or post-route STA.
# ==============================================================================

proc env_or_default {name default_val} {
    if {[info exists ::env($name)] && $::env($name) ne ""} {
        return $::env($name)
    }
    return $default_val
}

proc collect_stats {block dbu} {
    set insts [$block getInsts]
    set total [llength $insts]
    set placed 0
    set unplaced 0
    set clkbuf_cnt 0
    set dlybuf_cnt 0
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
        if {[string match "*dlygate*" $mname] || [string match "*dlymetal*" $mname] || [string match "*__buf_*" $mname]} {
            incr dlybuf_cnt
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
    return [list $total $placed $unplaced $clkbuf_cnt $dlybuf_cnt $std_area $util $total_pins $placed_pins $unplaced_pins]
}

proc safe_worst_slack {delay_type} {
    set val "NA"
    if {[catch {set val [format "%.4f" [sta::worst_slack -$delay_type]]}]} {
        set val "NA"
    }
    return $val
}

set cts_odb       [env_or_default MNX8_CTS_ODB       "asic/output/cts/mnx8_cts.odb"]
set lib_path      [env_or_default MNX8_LIB           "asic/pdk/sky130_fd_sc_hd__tt_025C_1v80.lib"]
set sdc_path      [env_or_default MNX8_SDC           "asic/constraints/mnx8_sky130.sdc"]
set clk_period    [env_or_default MNX8_CLK_PERIOD    "50.0"]
set clk_port      [env_or_default MNX8_CLK_PORT      "clk"]
set expected_pins [env_or_default MNX8_EXPECTED_PINS "45"]
set out_dir       [env_or_default MNX8_RT_OUT_DIR    "asic/output/repair_timing"]
set rpt_dir       [env_or_default MNX8_RT_RPT_DIR    "asic/reports/repair_timing"]
set top_module    [env_or_default MNX8_TOP           "processor_top"]

file mkdir $out_dir
file mkdir $rpt_dir

set warnings {}

foreach {label fpath} [list \
    "CTS ODB"  $cts_odb \
    "Liberty"  $lib_path \
    "SDC"      $sdc_path] {
    if {![file exists $fpath]} {
        puts "ERROR: Required $label file not found: $fpath"
        exit 1
    }
}

puts "=== MNX-8 SKY130 Post-CTS Timing Repair (Phase 6.22) ==="
puts "Input CTS ODB     : $cts_odb"
puts "Liberty           : $lib_path"
puts "SDC               : $sdc_path (unmodified)"
puts "Clock Port        : $clk_port ($clk_period ns)"
puts "Expected I/O Pins : $expected_pins"

# 1. Load Liberty, Phase 6.21 CTS ODB, and unmodified SDC
read_liberty $lib_path
read_db $cts_odb
set ::env(MNX8_CLK_PERIOD) $clk_period
read_sdc $sdc_path
set_propagated_clock [all_clocks]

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

# 2. Pre-repair baseline analysis
if {[catch {estimate_parasitics -placement} err]} { lappend warnings "pre-repair estimate_parasitics: $err" }
lassign [collect_stats $block $dbu] pre_total pre_placed pre_unplaced pre_clkbuf pre_dlybuf pre_area pre_util pre_pins pre_placed_pins _pre_up
set pre_setup_slack [safe_worst_slack max]
set pre_hold_slack  [safe_worst_slack min]

report_wns > [file join $rpt_dir "rt_pre_wns_tns.rpt"]
report_tns >> [file join $rpt_dir "rt_pre_wns_tns.rpt"]
report_checks -path_delay max -fields {slew cap input_pins fanout} -format full_clock_expanded -digits 4 > [file join $rpt_dir "rt_pre_setup.rpt"]
report_checks -path_delay min -fields {slew cap input_pins fanout} -format full_clock_expanded -digits 4 > [file join $rpt_dir "rt_pre_hold.rpt"]
report_check_types -max_slew -max_capacitance -max_fanout -violators > [file join $rpt_dir "rt_pre_drv.rpt"]

# Dedicated reset-to-FF hold path audit
if {[catch {report_checks -from [get_ports reset] -to [all_registers] -path_delay min -fields {slew cap input_pins fanout} -format full_clock_expanded -digits 4 > [file join $rpt_dir "rt_pre_reset_hold.rpt"]} err]} {
    lappend warnings "pre reset-to-FF hold audit: $err"
}

# 3. Post-CTS Timing Repair (setup + hold, preserving SDC untouched)
set repair_mode "setup+hold"
if {[catch {repair_timing -setup -hold} rep_err]} {
    lappend warnings "repair_timing -setup -hold fallback: $rep_err"
    puts "WARN: repair_timing -setup -hold failed ($rep_err); attempting hold-only repair..."
    set repair_mode "hold"
    if {[catch {repair_timing -hold} rep_err2]} {
        puts "ERROR: repair_timing -hold failed: $rep_err2"
        exit 1
    }
}

# 4. Legalize inserted timing-repair cells
if {[catch {detailed_placement} dp_err]} {
    lappend warnings "Post-repair detailed_placement warning: $dp_err"
    puts "WARN: Post-repair detailed_placement: $dp_err"
}

set legality_status "PASS"
set legality_detail ""
if {[catch {check_placement -verbose} chk_err]} {
    set legality_status "FAIL"
    set legality_detail $chk_err
    lappend warnings "Post-repair check_placement -verbose failed: $chk_err"
}

# 5. Post-repair timing, DRV, skew, and latency analysis
if {[catch {estimate_parasitics -placement} err]} { lappend warnings "post-repair estimate_parasitics: $err" }
set post_setup_slack [safe_worst_slack max]
set post_hold_slack  [safe_worst_slack min]

report_wns > [file join $rpt_dir "rt_post_wns_tns.rpt"]
report_tns >> [file join $rpt_dir "rt_post_wns_tns.rpt"]
report_checks -path_delay max -fields {slew cap input_pins fanout} -format full_clock_expanded -digits 4 > [file join $rpt_dir "rt_post_setup.rpt"]
report_checks -path_delay min -fields {slew cap input_pins fanout} -format full_clock_expanded -digits 4 > [file join $rpt_dir "rt_post_hold.rpt"]
report_check_types -max_slew -max_capacitance -max_fanout -violators > [file join $rpt_dir "rt_post_drv.rpt"]
report_design_area > [file join $rpt_dir "rt_area.rpt"]

if {[catch {report_checks -from [get_ports reset] -to [all_registers] -path_delay min -fields {slew cap input_pins fanout} -format full_clock_expanded -digits 4 > [file join $rpt_dir "rt_post_reset_hold.rpt"]} err]} {
    lappend warnings "post reset-to-FF hold audit: $err"
}

set fp_sk [open [file join $rpt_dir "rt_skew_latency.rpt"] w]
puts $fp_sk "=== MNX-8 Post-Repair Clock Skew & Latency Report ($clk_port) ==="
close $fp_sk
report_clock_properties >> [file join $rpt_dir "rt_skew_latency.rpt"]
if {[catch {report_clock_skew -clock $clk_port -setup >> [file join $rpt_dir "rt_skew_latency.rpt"]} err]} {
    lappend warnings "report_clock_skew (setup): $err"
}
if {[catch {report_clock_skew -clock $clk_port -hold >> [file join $rpt_dir "rt_skew_latency.rpt"]} err]} {
    lappend warnings "report_clock_skew (hold): $err"
}

# 6. Export repaired ODB and DEF
set odb_file [file join $out_dir "mnx8_post_cts_repaired.odb"]
set def_file [file join $out_dir "mnx8_post_cts_repaired.def"]
write_db  $odb_file
write_def $def_file

# 7. Physical, pin, and timing-closure validation
lassign [collect_stats $block $dbu] post_total post_placed post_unplaced post_clkbuf post_dlybuf post_area post_util post_pins post_placed_pins post_unplaced_pins
set added_cells  [expr {$post_total - $pre_total}]
set added_dlybuf [expr {$post_dlybuf - $pre_dlybuf}]
set cells_ok [expr {$post_total > 0 && $post_unplaced == 0}]
set pins_ok  [expr {$post_pins == $expected_pins && $post_placed_pins == $expected_pins}]

set setup_closed 0
set hold_closed  0
if {$post_setup_slack ne "NA" && $post_setup_slack >= 0.0} { set setup_closed 1 }
if {$post_hold_slack  ne "NA" && $post_hold_slack  >= 0.0} { set hold_closed  1 }
set timing_closed [expr {$setup_closed && $hold_closed}]

if {!$cells_ok}      { lappend warnings "Unplaced cells post-repair: $post_unplaced / $post_total" }
if {!$pins_ok}       { lappend warnings "I/O pin check mismatch post-repair: placed=$post_placed_pins total=$post_pins expected=$expected_pins" }
if {!$timing_closed} { lappend warnings "Timing NOT closed: setup=$post_setup_slack ns, hold=$post_hold_slack ns" }

# 8. Legality report
set fp_leg [open [file join $rpt_dir "rt_legality.rpt"] w]
puts $fp_leg "=== MNX-8 Post-Repair Placement Legality Report (Phase 6.22) ==="
puts $fp_leg "check_placement -verbose : $legality_status"
puts $fp_leg "All cells placed         : [expr {$cells_ok ? "PASS" : "FAIL"}] ($post_placed / $post_total, unplaced: $post_unplaced)"
puts $fp_leg "All $expected_pins I/O pins placed  : [expr {$pins_ok ? "PASS" : "FAIL"}] ($post_placed_pins / $post_pins)"
puts $fp_leg "Timing Closure (pre-rte) : [expr {$timing_closed ? "PASS" : "FAIL"}] (setup: $post_setup_slack ns, hold: $post_hold_slack ns)"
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
set fp_sum [open [file join $rpt_dir "rt_summary.rpt"] w]
puts $fp_sum "======================================================================"
puts $fp_sum "MNX-8 SKY130 HD — Post-CTS Timing Repair Summary (Phase 6.22)"
puts $fp_sum "======================================================================"
puts $fp_sum "Repair Mode            : $repair_mode"
puts $fp_sum [format "Die Dimensions         : %.2f um x %.2f um" $die_w $die_h]
puts $fp_sum [format "Core Dimensions        : %.2f um x %.2f um" $core_w $core_h]
puts $fp_sum [format "Clock Port / Period    : %s / %.2f ns (%.2f MHz)" $clk_port $clk_period [expr {1000.0 / $clk_period}]]
puts $fp_sum ""
puts $fp_sum "Setup Slack (Pre->Post): $pre_setup_slack ns -> $post_setup_slack ns"
puts $fp_sum "Hold Slack  (Pre->Post): $pre_hold_slack ns -> $post_hold_slack ns"
puts $fp_sum "Pre-Route Closure      : [expr {$timing_closed ? "PASS" : "FAIL"}]"
puts $fp_sum ""
puts $fp_sum [format "Total Cells (Pre->Post): %d -> %d (added: %+d)" $pre_total $post_total $added_cells]
puts $fp_sum [format "Delay/Buf Cells        : %d -> %d (added: %+d)" $pre_dlybuf $post_dlybuf $added_dlybuf]
puts $fp_sum [format "Std-Cell Area          : %.4f -> %.4f um^2" $pre_area $post_area]
puts $fp_sum [format "Core Utilization       : %.2f %% -> %.2f %%" $pre_util $post_util]
puts $fp_sum [format "I/O Pins Placed        : %d / %d (expected: %d)" $post_placed_pins $post_pins $expected_pins]
puts $fp_sum "Legality Check         : $legality_status"
puts $fp_sum "OpenDB Export          : $odb_file"
puts $fp_sum "DEF Export             : $def_file"
puts $fp_sum "Warnings Count         : [llength $warnings]"
puts $fp_sum "Scope                  : Post-CTS Repair ONLY (no global/detailed routing)"
puts $fp_sum "======================================================================"
close $fp_sum

# 10. Metrics JSON
set fp_j [open [file join $rpt_dir "rt_metrics.json"] w]
puts $fp_j "{"
puts $fp_j "  \"top_module\": \"$top_module\","
puts $fp_j "  \"repair_mode\": \"$repair_mode\","
puts $fp_j "  \"clock_port\": \"$clk_port\","
puts $fp_j "  \"clock_period_ns\": $clk_period,"
puts $fp_j [format "  \"clock_mhz\": %.4f," [expr {1000.0 / $clk_period}]]
puts $fp_j "  \"pre_setup_slack_ns\": \"$pre_setup_slack\","
puts $fp_j "  \"post_setup_slack_ns\": \"$post_setup_slack\","
puts $fp_j "  \"pre_hold_slack_ns\": \"$pre_hold_slack\","
puts $fp_j "  \"post_hold_slack_ns\": \"$post_hold_slack\","
puts $fp_j "  \"setup_closed\": [expr {$setup_closed ? "true" : "false"}],"
puts $fp_j "  \"hold_closed\": [expr {$hold_closed ? "true" : "false"}],"
puts $fp_j "  \"timing_closed\": [expr {$timing_closed ? "true" : "false"}],"
puts $fp_j "  \"pre_total_instances\": $pre_total,"
puts $fp_j "  \"post_total_instances\": $post_total,"
puts $fp_j "  \"added_instances\": $added_cells,"
puts $fp_j "  \"pre_delay_buf_count\": $pre_dlybuf,"
puts $fp_j "  \"post_delay_buf_count\": $post_dlybuf,"
puts $fp_j "  \"added_delay_buf_count\": $added_dlybuf,"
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

puts "Post-CTS timing repair complete. Reports written to $rpt_dir"

if {!$timing_closed} {
    puts "ERROR: Residual pre-route timing violations remain (setup=$post_setup_slack ns, hold=$post_hold_slack ns)."
    exit 2
}
exit 0
