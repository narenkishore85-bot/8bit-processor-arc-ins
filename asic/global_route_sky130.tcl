# ==============================================================================
# MNX-8 SKY130 HD — Phase 6.23 OpenROAD Global Routing & Congestion Analysis
#
# Input Baseline : Phase 6.22 Repaired ODB
#                  (asic/output/repair_timing/mnx8_post_cts_repaired.odb)
# Scope          : Global routing, routing guide generation, congestion analysis,
#                  global-route parasitic estimation, and post-GR timing/DRV
#                  reporting (preserving 50 ns SDC untouched).
#                  Does NOT run detailed routing, DRC/LVS, or final signoff.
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
    set std_area 0.0
    foreach inst $insts {
        set master [$inst getMaster]
        set mw [expr {[$master getWidth]  / $dbu}]
        set mh [expr {[$master getHeight] / $dbu}]
        set std_area [expr {$std_area + ($mw * $mh)}]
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

    set nets [$block getNets]
    set net_cnt [llength $nets]
    set routed_guides 0
    foreach net $nets {
        if {[llength [$net getGuides]] > 0} {
            incr routed_guides
        }
    }

    return [list $total $placed $unplaced $std_area $util $total_pins $placed_pins $unplaced_pins $net_cnt $routed_guides]
}

proc safe_worst_slack {delay_type} {
    set val "NA"
    if {[catch {set val [format "%.4f" [sta::worst_slack -$delay_type]]}]} {
        set val "NA"
    }
    return $val
}

proc safe_total_neg_slack {delay_type} {
    set val "NA"
    if {[catch {set val [format "%.4f" [sta::total_negative_slack -$delay_type]]}]} {
        set val "NA"
    }
    return $val
}

set repaired_odb  [env_or_default MNX8_REPAIRED_ODB  "asic/output/repair_timing/mnx8_post_cts_repaired.odb"]
set tlef_path     [env_or_default MNX8_TLEF          "asic/pdk/sky130_fd_sc_hd.tlef"]
set lef_path      [env_or_default MNX8_LEF           "asic/pdk/sky130_fd_sc_hd_merged.lef"]
set lib_path      [env_or_default MNX8_LIB           "asic/pdk/sky130_fd_sc_hd__tt_025C_1v80.lib"]
set sdc_path      [env_or_default MNX8_SDC           "asic/constraints/mnx8_sky130.sdc"]
set clk_period    [env_or_default MNX8_CLK_PERIOD    "50.0"]
set clk_port      [env_or_default MNX8_CLK_PORT      "clk"]
set expected_pins [env_or_default MNX8_EXPECTED_PINS "45"]
set out_dir       [env_or_default MNX8_GR_OUT_DIR    "asic/output/global_route"]
set rpt_dir       [env_or_default MNX8_GR_RPT_DIR    "asic/reports/global_route"]
set top_module    [env_or_default MNX8_TOP           "processor_top"]

file mkdir $out_dir
file mkdir $rpt_dir

set warnings {}

foreach {label fpath} [list \
    "Repaired ODB" $repaired_odb \
    "Tech LEF"     $tlef_path \
    "StdCell LEF"  $lef_path \
    "Liberty"      $lib_path \
    "SDC"          $sdc_path] {
    if {![file exists $fpath]} {
        puts "ERROR: Required $label file not found: $fpath"
        exit 1
    }
}

puts "=== MNX-8 SKY130 Global Routing & Congestion Analysis (Phase 6.23) ==="
puts "Input Repaired ODB : $repaired_odb"
puts "Tech LEF           : $tlef_path (verified; embedded in ODB)"
puts "StdCell LEF        : $lef_path (verified; embedded in ODB)"
puts "Liberty            : $lib_path"
puts "SDC                : $sdc_path (unmodified)"
puts "Clock Port         : $clk_port ($clk_period ns)"
puts "Expected I/O Pins  : $expected_pins"

# 1. Load Liberty, Phase 6.22 Repaired ODB, and unmodified SDC
read_liberty $lib_path
read_db $repaired_odb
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

# 2. Configure SKY130 HD routing layers and adjustments
if {[catch {set_routing_layers -signal met1-met5 -clock met3-met5} err]} {
    lappend warnings "set_routing_layers: $err"
}
foreach {layer adj} {met1 0.50 met2 0.30 met3 0.25 met4 0.20 met5 0.20} {
    if {[catch {set_global_routing_layer_adjustment $layer $adj} err]} {
        lappend warnings "set_global_routing_layer_adjustment ($layer): $err"
    }
}

# 3. Execute OpenROAD Global Routing with guide & congestion report export
set guide_file [file join $out_dir "mnx8_route.guide"]
set cong_rpt   [file join $rpt_dir "gr_congestion.rpt"]

if {[catch {global_route -guide_file $guide_file -congestion_report_file $cong_rpt -verbose} gr_err]} {
    puts "ERROR: global_route failed: $gr_err"
    exit 1
}

# 4. Estimate parasitics from global-route topology
if {[catch {estimate_parasitics -global_routing} ep_err]} {
    puts "ERROR: estimate_parasitics -global_routing failed: $ep_err"
    exit 1
}

# 5. Post-global-route timing, DRV, and clock skew reports
set post_setup_slack [safe_worst_slack max]
set post_hold_slack  [safe_worst_slack min]
set post_setup_tns   [safe_total_neg_slack max]
set post_hold_tns    [safe_total_neg_slack min]

report_wns > [file join $rpt_dir "gr_post_wns_tns.rpt"]
report_tns >> [file join $rpt_dir "gr_post_wns_tns.rpt"]
report_checks -path_delay max -fields {slew cap input_pins fanout} -format full_clock_expanded -digits 4 > [file join $rpt_dir "gr_post_setup.rpt"]
report_checks -path_delay min -fields {slew cap input_pins fanout} -format full_clock_expanded -digits 4 > [file join $rpt_dir "gr_post_hold.rpt"]
report_check_types -max_slew -max_capacitance -max_fanout -violators > [file join $rpt_dir "gr_post_drv.rpt"]
report_design_area > [file join $rpt_dir "gr_area.rpt"]

set fp_sk [open [file join $rpt_dir "gr_skew_latency.rpt"] w]
puts $fp_sk "=== MNX-8 Post-Global-Route Clock Skew & Latency ($clk_port) ==="
close $fp_sk
report_clock_properties >> [file join $rpt_dir "gr_skew_latency.rpt"]
if {[catch {report_clock_skew -clock $clk_port -setup >> [file join $rpt_dir "gr_skew_latency.rpt"]} err]} {
    lappend warnings "report_clock_skew (setup): $err"
}
if {[catch {report_clock_skew -clock $clk_port -hold >> [file join $rpt_dir "gr_skew_latency.rpt"]} err]} {
    lappend warnings "report_clock_skew (hold): $err"
}

# 6. Export post-global-route ODB and DEF
set odb_file [file join $out_dir "mnx8_global_route.odb"]
set def_file [file join $out_dir "mnx8_global_route.def"]
write_db  $odb_file
write_def $def_file

# 7. Validation checks
lassign [collect_stats $block $dbu] post_total post_placed post_unplaced post_area post_util post_pins post_placed_pins post_unplaced_pins net_cnt routed_guides
set cells_ok  [expr {$post_total > 0 && $post_unplaced == 0}]
set pins_ok   [expr {$post_pins == $expected_pins && $post_placed_pins == $expected_pins}]
set guides_ok [expr {[file exists $guide_file] && [file size $guide_file] > 0 && $routed_guides > 0}]

set setup_closed 0
set hold_closed  0
if {$post_setup_slack ne "NA" && $post_setup_slack >= 0.0} { set setup_closed 1 }
if {$post_hold_slack  ne "NA" && $post_hold_slack  >= 0.0} { set hold_closed  1 }
set timing_closed [expr {$setup_closed && $hold_closed}]

if {!$cells_ok}  { lappend warnings "Unplaced cells post-GR: $post_unplaced / $post_total" }
if {!$pins_ok}   { lappend warnings "I/O pin mismatch post-GR: placed=$post_placed_pins total=$post_pins expected=$expected_pins" }
if {!$guides_ok} { lappend warnings "Routing guide missing or empty: $guide_file" }
if {!$timing_closed} { lappend warnings "Post-GR timing NOT closed: setup=$post_setup_slack ns, hold=$post_hold_slack ns" }

# 8. Summary report
set fp_sum [open [file join $rpt_dir "gr_summary.rpt"] w]
puts $fp_sum "======================================================================"
puts $fp_sum "MNX-8 SKY130 HD — Global Routing Summary (Phase 6.23)"
puts $fp_sum "======================================================================"
puts $fp_sum "Input ODB              : $repaired_odb"
puts $fp_sum [format "Die Dimensions         : %.2f um x %.2f um" $die_w $die_h]
puts $fp_sum [format "Core Dimensions        : %.2f um x %.2f um" $core_w $core_h]
puts $fp_sum [format "Clock Port / Period    : %s / %.2f ns (%.2f MHz)" $clk_port $clk_period [expr {1000.0 / $clk_period}]]
puts $fp_sum ""
puts $fp_sum "Post-GR Setup Slack    : $post_setup_slack ns (TNS: $post_setup_tns ns)"
puts $fp_sum "Post-GR Hold Slack     : $post_hold_slack ns (TNS: $post_hold_tns ns)"
puts $fp_sum "Post-GR Timing Closure : [expr {$timing_closed ? "PASS" : "FAIL"}]"
puts $fp_sum ""
puts $fp_sum [format "Total Cells            : %d (placed: %d, unplaced: %d)" $post_total $post_placed $post_unplaced]
puts $fp_sum [format "Std-Cell Area          : %.4f um^2 (Util: %.2f %%)" $post_area $post_util]
puts $fp_sum [format "I/O Pins Placed        : %d / %d (expected: %d)" $post_placed_pins $post_pins $expected_pins]
puts $fp_sum [format "Nets / Routed Guides   : %d / %d" $net_cnt $routed_guides]
puts $fp_sum "Guide File             : $guide_file"
puts $fp_sum "Congestion Report      : $cong_rpt"
puts $fp_sum "OpenDB Export          : $odb_file"
puts $fp_sum "DEF Export             : $def_file"
puts $fp_sum "Warnings Count         : [llength $warnings]"
puts $fp_sum "Scope                  : Global Routing ONLY (no detailed routing or DRC/LVS)"
puts $fp_sum "======================================================================"
close $fp_sum

# 9. Metrics JSON
set fp_j [open [file join $rpt_dir "gr_metrics.json"] w]
puts $fp_j "{"
puts $fp_j "  \"top_module\": \"$top_module\","
puts $fp_j "  \"input_odb\": \"$repaired_odb\","
puts $fp_j "  \"clock_port\": \"$clk_port\","
puts $fp_j "  \"clock_period_ns\": $clk_period,"
puts $fp_j [format "  \"clock_mhz\": %.4f," [expr {1000.0 / $clk_period}]]
puts $fp_j "  \"post_gr_setup_slack_ns\": \"$post_setup_slack\","
puts $fp_j "  \"post_gr_hold_slack_ns\": \"$post_hold_slack\","
puts $fp_j "  \"post_gr_setup_tns_ns\": \"$post_setup_tns\","
puts $fp_j "  \"post_gr_hold_tns_ns\": \"$post_hold_tns\","
puts $fp_j "  \"setup_closed\": [expr {$setup_closed ? "true" : "false"}],"
puts $fp_j "  \"hold_closed\": [expr {$hold_closed ? "true" : "false"}],"
puts $fp_j "  \"timing_closed\": [expr {$timing_closed ? "true" : "false"}],"
puts $fp_j "  \"total_instances\": $post_total,"
puts $fp_j "  \"placed_instances\": $post_placed,"
puts $fp_j "  \"unplaced_instances\": $post_unplaced,"
puts $fp_j [format "  \"std_cell_area_um2\": %.4f," $post_area]
puts $fp_j [format "  \"utilization_pct\": %.4f," $post_util]
puts $fp_j "  \"total_io_pins\": $post_pins,"
puts $fp_j "  \"placed_io_pins\": $post_placed_pins,"
puts $fp_j "  \"expected_io_pins\": $expected_pins,"
puts $fp_j "  \"total_nets\": $net_cnt,"
puts $fp_j "  \"routed_guide_nets\": $routed_guides,"
puts $fp_j "  \"guides_check_pass\": [expr {$guides_ok ? "true" : "false"}],"
puts $fp_j "  \"cells_check_pass\": [expr {$cells_ok ? "true" : "false"}],"
puts $fp_j "  \"pins_check_pass\": [expr {$pins_ok ? "true" : "false"}],"
puts $fp_j "  \"warning_count\": [llength $warnings]"
puts $fp_j "}"
close $fp_j

puts "Global routing complete. Reports written to $rpt_dir"

if {!$cells_ok || !$pins_ok || !$guides_ok} {
    puts "ERROR: Global routing physical validation failed."
    exit 2
}
exit 0
